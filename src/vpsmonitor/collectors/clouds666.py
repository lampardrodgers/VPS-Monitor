from __future__ import annotations

from typing import Any

import httpx

from ..config import resolve_secret
from ..models import Observation
from .base import Collector, ProviderError


class Clouds666Collector(Collector):
    """666Clouds read-only traffic API v1 collector (/api/v1/services/traffic)."""

    provider = "666clouds"
    default_base_url = "https://666clouds.com"
    default_traffic_path = "/api/v1/services/traffic"

    def collect(self) -> list[Observation]:
        base_url = str(self.config.get("base_url") or self.default_base_url).rstrip("/")
        traffic_path = str(self.config.get("traffic_path") or self.default_traffic_path)
        token = resolve_secret(
            self.config.get("token") or self.config.get("api_key"),
            field="666clouds.token",
        )
        headers = {
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        }
        items: list[dict[str, Any]] = []
        seen_cursors: set[str] = set()
        cursor: str | None = None

        with self.client(headers=headers) as client:
            for _ in range(100):
                params: dict[str, Any] = {"limit": 50}
                if cursor:
                    params["cursor"] = cursor
                payload = self._get(client, f"{base_url}{traffic_path}", params=params)
                data = payload.get("data")
                if not isinstance(data, dict) or not isinstance(data.get("items"), list):
                    raise ProviderError("66云 API 返回格式异常")
                for entry in data["items"]:
                    if isinstance(entry, dict):
                        items.append(entry)
                next_cursor = data.get("nextCursor")
                if not isinstance(next_cursor, str) or not next_cursor or next_cursor in seen_cursors:
                    break
                seen_cursors.add(next_cursor)
                cursor = next_cursor

        if not items:
            raise ProviderError("66云 API 没有返回服务")

        observations: list[Observation] = []
        for item in items:
            service_id = item.get("serviceId")
            if service_id is None:
                continue
            observations.append(self._observation(str(service_id), item))
        return observations

    @staticmethod
    def _get(client: httpx.Client, url: str, *, params: dict[str, Any]) -> dict[str, Any]:
        response = client.get(url, params=params)
        if response.status_code >= 400:
            code = None
            try:
                body = response.json()
                if isinstance(body, dict) and isinstance(body.get("error"), dict):
                    raw_code = body["error"].get("code")
                    if isinstance(raw_code, str) and raw_code:
                        code = raw_code
            except ValueError:
                pass
            suffix = f" ({code})" if code else ""
            raise ProviderError(f"66云 API 返回 HTTP {response.status_code}{suffix}")
        try:
            payload = response.json()
        except ValueError as exc:
            raise ProviderError("66云返回的不是 JSON") from exc
        if not isinstance(payload, dict):
            raise ProviderError("66云返回格式异常")
        return payload

    def _observation(self, service_id: str, item: dict[str, Any]) -> Observation:
        traffic = item.get("traffic") if isinstance(item.get("traffic"), dict) else {}
        cycle = item.get("cycle") if isinstance(item.get("cycle"), dict) else {}
        policy = item.get("policy") if isinstance(item.get("policy"), dict) else {}

        unlimited = traffic.get("unlimited") is True
        used_bytes = _optional_non_negative_int(traffic.get("usedBytes"))
        quota_bytes = None if unlimited else _optional_non_negative_int(traffic.get("quotaBytes"))
        remaining_bytes = None if unlimited else _optional_non_negative_int(traffic.get("remainingBytes"))
        download_bytes = _optional_non_negative_int(traffic.get("downloadBytes"))
        upload_bytes = _optional_non_negative_int(traffic.get("uploadBytes"))
        metering_mode = traffic.get("meteringMode")
        next_reset_at = cycle.get("nextResetAt")

        quota = _without_none(
            {
                "traffic_used_bytes": used_bytes,
                "traffic_total_bytes": quota_bytes,
                "traffic_remaining_bytes": remaining_bytes,
                "traffic_in_bytes": download_bytes,
                "traffic_out_bytes": upload_bytes,
                "traffic_unlimited": True if unlimited else None,
                "traffic_billing_mode": (
                    metering_mode if metering_mode in {"both", "tx_only"} else None
                ),
                "traffic_reset_at": (
                    next_reset_at if isinstance(next_reset_at, str) and next_reset_at else None
                ),
            }
        )

        product_name = _non_empty_str(item.get("productName"))
        display_name = _non_empty_str(item.get("name")) or product_name or f"666Clouds-{service_id}"
        status = _normalize_status(item.get("serviceStatus"))

        metadata = _without_none(
            {
                "service_id": service_id,
                "plan": product_name,
                "location": product_name,
                "traffic_status": _non_empty_str(traffic.get("status")),
                "traffic_updated_at": _non_empty_str(traffic.get("fetchedAt")),
                "policy_state": _non_empty_str(policy.get("state")),
                "download_limit_bps": _optional_non_negative_int(policy.get("downloadLimitBps")),
                "upload_limit_bps": _optional_non_negative_int(policy.get("uploadLimitBps")),
            }
        )

        return Observation(
            provider=self.provider,
            instance_key=service_id,
            display_name=display_name,
            status=status,
            metrics={},
            quota=quota,
            metadata=metadata,
            raw={"item": item},
        )


def _optional_non_negative_int(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return max(0, value)
    if isinstance(value, str):
        stripped = value.strip()
        if not stripped:
            return None
        try:
            return max(0, int(stripped, 10))
        except ValueError:
            return None
    return None


def _non_empty_str(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    stripped = value.strip()
    return stripped or None


def _normalize_status(value: Any) -> str:
    raw = str(value or "").strip().casefold()
    if raw == "active":
        return "running"
    if not raw:
        return "unknown"
    return raw


def _without_none(value: dict[str, Any]) -> dict[str, Any]:
    return {key: item for key, item in value.items() if item is not None}
