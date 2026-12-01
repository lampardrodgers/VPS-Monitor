from __future__ import annotations

import unittest

from vpsmonitor.collectors.clouds666 import Clouds666Collector
from vpsmonitor.collectors.panstar import PanstarCollector
from vpsmonitor.collectors.quota_broker import QuotaBrokerCollector
from vpsmonitor.collectors.solusvm import RackNerdCollector, _parse_xml_fragment
from vpsmonitor.collectors.virtualizor import VirtualizorCollector
from vpsmonitor.collectors.aliyun_swas import AliyunSwasCollector


class ProviderNormalizationTests(unittest.TestCase):
    def test_racknerd_ctrl_full_document(self) -> None:
        result = _parse_xml_fragment(
            '<?xml version="1.0" encoding="UTF-8"?><ctrl>'
            '<status>success</status><statusmsg>online</statusmsg></ctrl>'
        )
        self.assertEqual(result, {"status": "success", "statusmsg": "online"})

    def test_panstar_new_read_only_schema(self) -> None:
        result = PanstarCollector({}, timeout=1)._observation("1", {"id": 1}, {
            "data": {"status": "RUNNING", "productRegionName": "Singapore",
                     "primaryIp": "203.0.113.10", "planName": "SGLite Nano"}
        })
        self.assertEqual(result.status, "running")
        self.assertEqual(result.metadata["region"], "Singapore")
        self.assertEqual(result.metadata["ip"], "203.0.113.10")
        self.assertEqual(result.metrics, {})
        self.assertEqual(result.quota, {})

    def test_racknerd_solusvm_info_is_normalized_without_fake_memory(self) -> None:
        collector = RackNerdCollector({}, timeout=1)
        info = _parse_xml_fragment(
            "<ipaddr>203.0.113.42</ipaddr>"
            "<hdd>107374182400,0,107374182400,0</hdd>"
            "<bw>1099511627776,274877906944,824633720832,25</bw>"
            "<mem>0,0,0,0</mem><status>success</status>"
            "<statusmsg></statusmsg><hostname>racknerd-demo</hostname>"
        )

        result = collector._observation(
            {"name": "RackNerd Example", "instance_id": "rn-example"},
            info,
            {"status": "success", "statusmsg": "online"},
        )

        self.assertEqual(result.instance_key, "rn-example")
        self.assertEqual(result.status, "online")
        self.assertEqual(result.metrics["disk_total_bytes"], 107374182400)
        self.assertNotIn("disk_used_bytes", result.metrics)
        self.assertNotIn("memory_total_bytes", result.metrics)
        self.assertNotIn("cpu_percent", result.metrics)
        self.assertEqual(result.quota["traffic_used_bytes"], 274877906944)
        self.assertEqual(result.quota["traffic_total_bytes"], 1099511627776)
        self.assertEqual(result.metadata["ip"], "203.0.113.42")

    def test_aliyun_bandwidth_plan_is_marked_unlimited(self) -> None:
        collector = AliyunSwasCollector({}, timeout=1)

        result = collector._observation(
            "cn-hangzhou",
            "instance-1",
            {
                "InstanceName": "aliyun-one",
                "Status": "Running",
                "ResourceSpec": {
                    "Bandwidth": 200,
                    "Cpu": 2,
                    "Memory": 2,
                    "DiskSize": 40,
                },
            },
            {},
            {},
            None,
        )

        self.assertTrue(result.quota["traffic_unlimited"])
        self.assertEqual(result.quota["traffic_billing_mode"], "bandwidth")
        self.assertEqual(result.metadata["peak_bandwidth_mbps"], 200)

    def test_panstar_plan_and_traffic_units(self) -> None:
        collector = PanstarCollector({}, timeout=1)
        detail = {
            "data": {
                "id": 1,
                "name": "vm-one",
                "cpu": 1,
                "memory": 512,
                "disk": 10,
                "traffic": 512,
                "useTrafficIn": 100,
                "useTrafficOut": 200,
                "deliveryStatus": "READY",
                "expireTime": 1_800_000_000,
            }
        }

        result = collector._observation("1", {"id": 1}, detail)

        self.assertEqual(result.status, "READY")
        self.assertEqual(result.metrics["memory_total_bytes"], 512 * 1024**2)
        self.assertEqual(result.metrics["disk_total_bytes"], 10 * 1024**3)
        self.assertEqual(result.quota["traffic_used_bytes"], 300)
        self.assertEqual(result.quota["traffic_total_bytes"], 512 * 1024**3)

    def test_virtualizor_nested_resource_metrics(self) -> None:
        collector = VirtualizorCollector({}, timeout=1)
        raw = {
            "vpsmanage": {"info": {"status": 1}},
            "ram": {"ram": {"used": 800, "limit": 1000}},
            "cpu": {"cpu": {"percent": 12.5}},
            "disk": {"disk": {"used": 9000, "limit": 20480}},
            "bandwidth": {"bandwidth": {"used": 10800.5, "limit": 0}},
        }

        result = collector._observation("7", {"hostname": "vm-seven"}, raw)

        self.assertEqual(result.status, "running")
        self.assertEqual(result.metrics["cpu_percent"], 12.5)
        self.assertEqual(result.metrics["memory_total_bytes"], 1000 * 1024**2)
        self.assertEqual(result.metrics["disk_used_bytes"], 9000 * 1024**2)
        self.assertNotIn("traffic_total_bytes", result.quota)

    def test_virtualizor_falls_back_to_vpsmanage_and_summary_when_subcalls_timeout(self) -> None:
        collector = VirtualizorCollector({}, timeout=1)
        summary = {
            "hostname": "vm-fallback",
            "os_name": "ubuntu-24.04-x86_64",
            "ram": "1024",
            "space": "20",
            "cpu_percent": "100.00",
            "ips": {"s1": "203.0.113.55"},
            "cached_disk": {"disk": {"Used": 8192000, "Available": 12288000}},
        }
        raw = {
            "list_item": summary,
            "vpsmanage": {
                "info": {
                    "status": 1,
                    "bandwidth": {"limit": 0, "used": 15360.5},
                    "vps": summary,
                }
            },
            "ram": {"collector_error": "ReadTimeout"},
            "cpu": {"collector_error": "ReadTimeout"},
            "disk": {"collector_error": "ReadTimeout"},
            "bandwidth": {"collector_error": "ReadTimeout"},
        }

        result = collector._observation("8", summary, raw)

        self.assertEqual(result.status, "running")
        self.assertNotIn("cpu_percent", result.metrics)
        self.assertEqual(result.metrics["memory_total_bytes"], 1024 * 1024**2)
        self.assertEqual(result.metrics["disk_total_bytes"], 20 * 1024**3)
        self.assertEqual(result.metrics["disk_used_bytes"], 8192000 * 1024)
        self.assertEqual(result.quota["traffic_used_bytes"], int(15360.5 * 1024**2))
        self.assertNotIn("traffic_total_bytes", result.quota)

    def test_666clouds_traffic_and_null_semantics(self) -> None:
        collector = Clouds666Collector({}, timeout=1)
        normal = collector._observation(
            "1001",
            {
                "serviceId": 1001,
                "name": "demo-node",
                "productName": "US Residential Plan",
                "serviceStatus": "active",
                "traffic": {
                    "status": "available",
                    "downloadBytes": "500000000",
                    "uploadBytes": "100000000",
                    "usedBytes": "600000000",
                    "quotaBytes": "2199023255552",
                    "remainingBytes": "2198423255552",
                    "usedPercent": 0.03,
                    "unlimited": False,
                    "meteringMode": "both",
                    "fetchedAt": "2026-11-24T06:00:00.000Z",
                    "cacheAgeSeconds": 0,
                    "errorCode": None,
                },
                "cycle": {
                    "manager": "site",
                    "state": "active",
                    "nextResetAt": "2026-12-23T08:00:00.000Z",
                    "resetStatus": "scheduled",
                },
                "policy": {
                    "state": "normal",
                    "liveApplied": True,
                    "downloadLimitBps": 200000000,
                    "uploadLimitBps": 200000000,
                    "observedAt": "2026-11-24T06:00:00.000Z",
                },
            },
        )
        self.assertEqual(normal.status, "running")
        self.assertEqual(normal.quota["traffic_used_bytes"], 600_000_000)
        self.assertEqual(normal.quota["traffic_total_bytes"], 2_199_023_255_552)
        self.assertEqual(normal.quota["traffic_reset_at"], "2026-12-23T08:00:00.000Z")
        self.assertNotIn("traffic_unlimited", normal.quota)

        unavailable = collector._observation(
            "1002",
            {
                "serviceId": 1002,
                "name": "demo-unavailable",
                "productName": "JP Plan",
                "serviceStatus": "suspended",
                "traffic": {
                    "status": "unavailable",
                    "downloadBytes": None,
                    "uploadBytes": None,
                    "usedBytes": None,
                    "quotaBytes": None,
                    "remainingBytes": None,
                    "usedPercent": None,
                    "unlimited": None,
                    "meteringMode": "unknown",
                    "fetchedAt": None,
                    "cacheAgeSeconds": None,
                    "errorCode": "upstream_timeout",
                },
                "cycle": {
                    "manager": "site",
                    "state": "active",
                    "nextResetAt": None,
                    "resetStatus": "unknown",
                },
                "policy": {
                    "state": "normal",
                    "liveApplied": None,
                    "downloadLimitBps": None,
                    "uploadLimitBps": None,
                    "observedAt": None,
                },
            },
        )
        self.assertEqual(unavailable.status, "suspended")
        self.assertEqual(unavailable.quota, {})

    def test_aaitr_quota_broker_normalization(self) -> None:
        collector = QuotaBrokerCollector(
            {
                "instance_id": "verizon",
                "name": "AaITR Demo",
                "traffic_total_gb": 2000,
                "location": "US",
            },
            timeout=1,
        )
        result = collector._observation(
            {
                "global_used_GB": 125.5,
                "cycle_start_UTC": "2026-11-21T03:10:00+00:00",
                "next_reset_UTC": "2026-12-21T03:10:00+00:00",
                "last_update_UTC": "2026-12-01T02:00:00+00:00",
                "accounts": [{"account": "u1", "status": "active"}],
            }
        )
        self.assertEqual(result.provider, "aaitr")
        self.assertEqual(result.instance_key, "verizon")
        self.assertEqual(result.status, "running")
        self.assertEqual(result.quota["traffic_used_bytes"], int(round(125.5 * 1024**3)))
        self.assertEqual(result.quota["traffic_total_bytes"], 2000 * 1024**3)
        self.assertEqual(result.quota["traffic_reset_at"], "2026-12-21T03:10:00+00:00")
        self.assertEqual(result.metadata["location"], "US")


if __name__ == "__main__":
    unittest.main()
