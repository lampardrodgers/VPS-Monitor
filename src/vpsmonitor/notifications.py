from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta, timezone
from typing import Any

import httpx

from .config import AppConfig, ConfigError, resolve_secret
from .db import Database
from .models import CollectorResult, Observation, utc_now

TRAFFIC_RULE_KEY = "traffic_threshold"
DEFAULT_TRAFFIC_THRESHOLDS = (50.0, 90.0, 100.0)
SHANGHAI_TZ = timezone(timedelta(hours=8))


@dataclass(slots=True)
class BarkConfig:
    enabled: bool
    base_url: str
    device_key: str
    group: str
    ttl: int | None
    traffic_thresholds: tuple[float, ...]
    aliases: dict[str, str]
    timeout_seconds: float


SendCallable = Callable[[BarkConfig, str, str, str], None]


def load_bark_config(config: AppConfig) -> BarkConfig | None:
    notifications = config.notifications
    if not isinstance(notifications, dict):
        return None
    raw = notifications.get("bark")
    if not isinstance(raw, dict) or raw.get("enabled") is not True:
        return None
    device_key = resolve_secret(
        raw.get("device_key") or raw.get("key"),
        field="notifications.bark.device_key",
    )
    base_url = str(raw.get("base_url") or "https://api.day.app").rstrip("/")
    group = str(raw.get("group") or "VPS Monitor").strip() or "VPS Monitor"
    raw_ttl = raw.get("ttl")
    ttl: int | None = None
    if raw_ttl is not None and not isinstance(raw_ttl, bool):
        parsed_ttl = int(raw_ttl)
        if parsed_ttl > 0:
            ttl = parsed_ttl

    raw_thresholds = raw.get("traffic_thresholds")
    if isinstance(raw_thresholds, list) and raw_thresholds:
        thresholds = tuple(
            sorted({float(value) for value in raw_thresholds if float(value) > 0})
        )
    else:
        thresholds = DEFAULT_TRAFFIC_THRESHOLDS

    raw_aliases = raw.get("aliases")
    aliases = (
        {str(k): str(v) for k, v in raw_aliases.items() if str(v).strip()}
        if isinstance(raw_aliases, dict)
        else {}
    )
    timeout = min(max(3.0, float(raw.get("timeout_seconds", 10.0))), 30.0)
    return BarkConfig(
        enabled=True,
        base_url=base_url,
        device_key=device_key,
        group=group,
        ttl=ttl,
        traffic_thresholds=thresholds,
        aliases=aliases,
        timeout_seconds=timeout,
    )


def send_bark_message(
    bark: BarkConfig,
    title: str,
    body: str,
    level: str = "active",
) -> None:
    payload: dict[str, Any] = {
        "title": title,
        "body": body,
        "group": bark.group,
        "level": level,
    }
    if bark.ttl is not None:
        payload["ttl"] = bark.ttl
    url = f"{bark.base_url}/{bark.device_key}"
    with httpx.Client(timeout=bark.timeout_seconds, follow_redirects=True) as client:
        response = client.post(url, json=payload)
    if response.status_code >= 400:
        raise RuntimeError(f"Bark 返回 HTTP {response.status_code}")


def evaluate_traffic_alerts(
    config: AppConfig,
    database: Database,
    results: list[CollectorResult],
    *,
    sender: SendCallable | None = None,
) -> list[dict[str, Any]]:
    try:
        bark = load_bark_config(config)
    except ConfigError as exc:
        print(f"notifications.bark 配置错误：{exc}", flush=True)
        return []
    if bark is None or not bark.traffic_thresholds:
        return []

    send_fn = sender or send_bark_message
    sent_events: list[dict[str, Any]] = []
    min_threshold = min(bark.traffic_thresholds)

    for result in results:
        if not result.ok:
            continue
        for obs in result.observations:
            event = _evaluate_observation(bark, database, obs, min_threshold, send_fn)
            if event is not None:
                sent_events.append(event)
    return sent_events


def send_test_notification(
    config: AppConfig,
    *,
    sender: SendCallable | None = None,
) -> None:
    bark = load_bark_config(config)
    if bark is None:
        raise ConfigError("notifications.bark 未启用，请先在 providers.yaml 中配置")
    thresholds_text = " / ".join(f"{t:g}%" for t in bark.traffic_thresholds)
    send_fn = sender or send_bark_message
    send_fn(
        bark,
        "VPS Monitor · Bark 提醒已启用",
        f"流量预警阈值已配置为 {thresholds_text}（达标或用完时自动推送，同周期不重复刷屏）。",
        "active",
    )


def _evaluate_observation(
    bark: BarkConfig,
    database: Database,
    obs: Observation,
    min_threshold: float,
    send_fn: SendCallable,
) -> dict[str, Any] | None:
    quota = obs.quota
    if not isinstance(quota, dict) or quota.get("traffic_unlimited") is True:
        return None
    used = _non_negative_int(quota.get("traffic_used_bytes"))
    total = _non_negative_int(quota.get("traffic_total_bytes"))
    remaining = _non_negative_int(quota.get("traffic_remaining_bytes"))
    if used is None or total is None or total <= 0:
        return None

    percent = (used / total) * 100.0
    reset_marker = _reset_marker(quota)
    state = database.get_alert_state(obs.provider, obs.instance_key, TRAFFIC_RULE_KEY)

    if state is not None:
        old_marker = state.get("reset_marker")
        old_used = _non_negative_int(state.get("last_used_bytes"))
        cycle_changed = bool(reset_marker and old_marker and reset_marker != old_marker)
        counter_reset = (
            old_used is not None
            and old_used > 0
            and used < old_used * 0.5
            and percent < min_threshold
        )
        if cycle_changed or counter_reset:
            database.clear_alert_state(obs.provider, obs.instance_key, TRAFFIC_RULE_KEY)
            state = None

    crossed = max(
        (
            threshold
            for threshold in bark.traffic_thresholds
            if percent >= threshold or (threshold >= 100.0 and remaining == 0)
        ),
        default=None,
    )
    if crossed is None:
        return None

    if state is not None and crossed <= float(state["last_level"]):
        return None

    label = _display_label(bark, obs)
    title, body, level = _format_alert(label, crossed, percent, used, total, remaining, quota)
    try:
        send_fn(bark, title, body, level)
    except Exception as exc:
        # Never print exception message verbatim in case an HTTP client includes the Bark URL key.
        print(f"Bark 发送失败（{obs.provider}/{obs.instance_key}）：{type(exc).__name__}", flush=True)
        return None

    notified_at = utc_now()
    database.set_alert_state(
        obs.provider,
        obs.instance_key,
        TRAFFIC_RULE_KEY,
        last_level=crossed,
        last_used_bytes=used,
        reset_marker=reset_marker,
        notified_at=notified_at,
    )
    return {
        "provider": obs.provider,
        "instance_key": obs.instance_key,
        "threshold": crossed,
        "percent": round(percent, 2),
        "title": title,
        "body": body,
        "level": level,
    }


def _display_label(bark: BarkConfig, obs: Observation) -> str:
    alias = (
        bark.aliases.get(f"{obs.provider}:{obs.instance_key}")
        or bark.aliases.get(obs.instance_key)
    )
    return alias or obs.display_name


def _format_alert(
    name: str,
    threshold: float,
    percent: float,
    used: int,
    total: int,
    remaining: int | None,
    quota: dict[str, Any],
) -> tuple[str, str, str]:
    effective_remaining = remaining if remaining is not None else max(0, total - used)
    used_text = _format_bytes(used)
    total_text = _format_bytes(total)
    rem_text = _format_bytes(effective_remaining)
    reset_text = _format_reset_time(quota.get("traffic_reset_at"))
    reset_suffix = f"（重置：{reset_text}）" if reset_text else ""

    if threshold >= 100.0:
        title = f"🚨 流量已用完：{name}"
        body = f"当前已用 {used_text} / {total_text} ({percent:.1f}%)，请留意限速或停机{reset_suffix}"
        level = "timeSensitive"
    elif threshold >= 90.0:
        title = f"⚠️ 流量预警：{name} 已用 {threshold:g}%+"
        body = f"当前已用 {used_text} / {total_text} ({percent:.1f}%)，剩余 {rem_text}{reset_suffix}"
        level = "timeSensitive"
    else:
        title = f"📊 流量提醒：{name} 已用 {threshold:g}%+"
        body = f"当前已用 {used_text} / {total_text} ({percent:.1f}%)，剩余 {rem_text}{reset_suffix}"
        level = "active"
    return title, body, level


def _reset_marker(quota: dict[str, Any]) -> str | None:
    for key in ("traffic_reset_at", "traffic_period_start"):
        value = quota.get(key)
        if isinstance(value, str) and value.strip():
            return value.strip()
    return None


def _format_reset_time(value: Any) -> str | None:
    if not isinstance(value, str) or not value.strip():
        return None
    try:
        parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=UTC)
        local = parsed.astimezone(SHANGHAI_TZ)
        return local.strftime("%m-%d %H:%M")
    except ValueError:
        return None


def _format_bytes(num_bytes: int) -> str:
    value = float(max(0, num_bytes))
    units = ("B", "KB", "MB", "GB", "TB", "PB")
    index = 0
    while value >= 1024 and index < len(units) - 1:
        value /= 1024
        index += 1
    if value >= 100 or index == 0:
        return f"{value:.0f} {units[index]}"
    if value >= 10:
        return f"{value:.1f} {units[index]}"
    return f"{value:.2f} {units[index]}"


def _non_negative_int(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return max(0, int(value))
    return None
