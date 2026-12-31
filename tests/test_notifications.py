from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from vpsmonitor.config import AppConfig
from vpsmonitor.db import Database
from vpsmonitor.models import CollectorResult, Observation
from vpsmonitor.notifications import BarkConfig, evaluate_traffic_alerts


def _make_config(db_path: Path) -> AppConfig:
    return AppConfig(
        path=db_path.parent / "providers.yaml",
        database_path=db_path,
        history_retention_days=7,
        run_retention_days=30,
        poll_interval_seconds=300,
        timeout_seconds=20.0,
        providers={},
        notifications={
            "bark": {
                "enabled": True,
                "base_url": "https://api.day.app",
                "device_key": {"env": "VPSMON_TEST_BARK_KEY"},
                "group": "VPS Monitor",
                "traffic_thresholds": [50, 90, 100],
                "aliases": {"666clouds:1001": "DemoATT"},
            }
        },
    )


def _make_result(
    used_gb: float,
    total_gb: float = 100.0,
    *,
    reset_at: str | None = "2027-01-21T03:10:00+00:00",
    unlimited: bool = False,
    provider: str = "666clouds",
    instance_key: str = "1001",
) -> list[CollectorResult]:
    used = int(used_gb * 1024**3)
    total = int(total_gb * 1024**3)
    quota = {
        "traffic_used_bytes": used,
        "traffic_total_bytes": total,
        "traffic_remaining_bytes": max(0, total - used),
    }
    if reset_at:
        quota["traffic_reset_at"] = reset_at
    if unlimited:
        quota["traffic_unlimited"] = True
    obs = Observation(
        provider=provider,
        instance_key=instance_key,
        display_name="demo-node",
        status="running",
        quota=quota,
    )
    return [
        CollectorResult(
            provider=provider,
            started_at="2026-12-31T10:00:00+00:00",
            finished_at="2026-12-31T10:00:01+00:00",
            observations=[obs],
        )
    ]


class BarkNotificationTests(unittest.TestCase):
    def test_thresholds_fire_once_per_tier_and_reset_on_new_cycle(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            db = Database(Path(tmp) / "test.sqlite3")
            try:
                config = _make_config(Path(tmp) / "test.sqlite3")
                sent: list[tuple[str, str, str]] = []

                def fake_send(_bark: BarkConfig, title: str, body: str, level: str) -> None:
                    sent.append((title, body, level))

                with patch.dict(os.environ, {"VPSMON_TEST_BARK_KEY": "test-only-key"}):
                    # Below 50% -> no alert
                    evaluate_traffic_alerts(config, db, _make_result(49.5), sender=fake_send)
                    self.assertEqual(len(sent), 0)

                    # Cross 50% -> fires once (using configured alias DemoATT)
                    evaluate_traffic_alerts(config, db, _make_result(50.2), sender=fake_send)
                    self.assertEqual(len(sent), 1)
                    self.assertIn("DemoATT", sent[0][0])
                    self.assertIn("50%", sent[0][0])
                    self.assertEqual(sent[0][2], "active")

                    # Stay between 50% and 90% -> no duplicate alert
                    evaluate_traffic_alerts(config, db, _make_result(75.0), sender=fake_send)
                    self.assertEqual(len(sent), 1)

                    # Cross 90% -> fires timeSensitive once
                    evaluate_traffic_alerts(config, db, _make_result(91.0), sender=fake_send)
                    self.assertEqual(len(sent), 2)
                    self.assertIn("90%", sent[1][0])
                    self.assertEqual(sent[1][2], "timeSensitive")

                    # Stay at 95% -> no duplicate
                    evaluate_traffic_alerts(config, db, _make_result(95.0), sender=fake_send)
                    self.assertEqual(len(sent), 2)

                    # Exhausted (100%) -> fires timeSensitive once
                    evaluate_traffic_alerts(config, db, _make_result(100.0), sender=fake_send)
                    self.assertEqual(len(sent), 3)
                    self.assertIn("已用完", sent[2][0])
                    self.assertEqual(sent[2][2], "timeSensitive")

                    # Repeat at 100% -> no duplicate
                    evaluate_traffic_alerts(config, db, _make_result(100.0), sender=fake_send)
                    self.assertEqual(len(sent), 3)

                    # Next billing cycle reset -> clears state, then 52% alerts again
                    evaluate_traffic_alerts(
                        config,
                        db,
                        _make_result(5.0, reset_at="2027-02-21T03:10:00+00:00"),
                        sender=fake_send,
                    )
                    self.assertEqual(len(sent), 3)
                    evaluate_traffic_alerts(
                        config,
                        db,
                        _make_result(52.0, reset_at="2027-02-21T03:10:00+00:00"),
                        sender=fake_send,
                    )
                    self.assertEqual(len(sent), 4)
                    self.assertIn("50%", sent[3][0])
            finally:
                db.close()

    def test_unlimited_and_send_failure_behavior(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            db = Database(Path(tmp) / "test.sqlite3")
            try:
                config = _make_config(Path(tmp) / "test.sqlite3")
                sent: list[str] = []

                def failing_send(_bark: BarkConfig, title: str, body: str, level: str) -> None:
                    raise RuntimeError("network down")

                def ok_send(_bark: BarkConfig, title: str, body: str, level: str) -> None:
                    sent.append(title)

                with patch.dict(os.environ, {"VPSMON_TEST_BARK_KEY": "test-only-key"}):
                    # Unlimited traffic never triggers
                    evaluate_traffic_alerts(
                        config, db, _make_result(999.0, unlimited=True), sender=ok_send
                    )
                    self.assertEqual(sent, [])

                    # Failed delivery does not mark alert_state, so next run retries
                    evaluate_traffic_alerts(config, db, _make_result(60.0), sender=failing_send)
                    self.assertIsNone(db.get_alert_state("666clouds", "1001", "traffic_threshold"))

                    evaluate_traffic_alerts(config, db, _make_result(61.0), sender=ok_send)
                    self.assertEqual(len(sent), 1)
            finally:
                db.close()


if __name__ == "__main__":
    unittest.main()
