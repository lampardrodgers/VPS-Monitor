from __future__ import annotations

from typing import Any

from ..config import resolve_secret
from ..models import Observation
from ..util import as_number
from .base import Collector, ProviderError, response_json

GIB_BYTES = 1024**3


class QuotaBrokerCollector(Collector):
    """Read-only collector for self-hosted Quota Console status endpoints (e.g. AaITR)."""

    provider = "aaitr"
    default_status_path = "/internal/readonly-status"

    def collect(self) -> list[Observation]:
        base_url = str(self.config.get("base_url") or "").rstrip("/")
        if not base_url:
            raise ProviderError("aaitr.base_url 未配置")
        status_path = str(self.config.get("status_path") or self.default_status_path)
        token = resolve_secret(
            self.config.get("token") or self.config.get("api_key"),
            field="aaitr.token",
        )
        headers = {
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        }
        with self.client(headers=headers) as client:
            payload = response_json(client.get(f"{base_url}{status_path}"))
        if not isinstance(payload, dict) or payload.get("ok") is False:
            raise ProviderError("AaITR 流量面板返回异常")
        data = payload.get("data")
        if not isinstance(data, dict):
            raise ProviderError("AaITR 流量面板缺少 data 字段")
        return [self._observation(data)]

    def _observation(self, data: dict[str, Any]) -> Observation:
        instance_key = str(self.config.get("instance_id") or "verizon").strip() or "verizon"
        display_name = str(self.config.get("name") or "AaITR Verizon").strip() or "AaITR Verizon"

        used_gb = as_number(data.get("global_used_GB"))
        used_bytes = max(0, int(round(used_gb * GIB_BYTES))) if used_gb is not None else None

        total_gb = as_number(self.config.get("traffic_total_gb"))
        total_bytes = (
            max(0, int(round(total_gb * GIB_BYTES)))
            if total_gb is not None and total_gb > 0
            else None
        )
        remaining_bytes = (
            max(0, total_bytes - used_bytes)
            if total_bytes is not None and used_bytes is not None
            else None
        )

        next_reset = data.get("next_reset_UTC")
        quota = _without_none(
            {
                "traffic_used_bytes": used_bytes,
                "traffic_total_bytes": total_bytes,
                "traffic_remaining_bytes": remaining_bytes,
                "traffic_billing_mode": "both",
                "traffic_reset_at": (
                    next_reset if isinstance(next_reset, str) and next_reset else None
                ),
            }
        )

        accounts = data.get("accounts") if isinstance(data.get("accounts"), list) else []
        status = "running"
        if accounts and all(
            isinstance(item, dict) and item.get("status") == "fault" for item in accounts
        ):
            status = "fault"

        metadata = _without_none(
            {
                "location": _non_empty_str(self.config.get("location")),
                "cycle_start_at": _non_empty_str(data.get("cycle_start_UTC")),
                "traffic_updated_at": _non_empty_str(data.get("last_update_UTC")),
                "accounts_count": len(accounts) if accounts else None,
            }
        )

        return Observation(
            provider=self.provider,
            instance_key=instance_key,
            display_name=display_name,
            status=status,
            metrics={},
            quota=quota,
            metadata=metadata,
            raw={"data": data},
        )


def _non_empty_str(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    stripped = value.strip()
    return stripped or None


def _without_none(value: dict[str, Any]) -> dict[str, Any]:
    return {key: item for key, item in value.items() if item is not None}
