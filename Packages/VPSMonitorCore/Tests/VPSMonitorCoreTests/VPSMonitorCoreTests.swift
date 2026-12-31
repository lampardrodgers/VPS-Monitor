import Foundation
import Testing
@testable import VPSMonitorCore

@Suite("VPSMonitorCore Tests")
struct VPSMonitorCoreTests {

    @Test("Decode snake_case API responses and normalize source sync keys")
    func apiTypesAndSyncKey() throws {
        let json = """
        {
          "total": 1,
          "offset": 0,
          "limit": 100,
          "items": [
            {
              "provider": "666clouds",
              "instance_key": "203278",
              "display_name": "66ATT",
              "observed_at": "2026-12-31T10:00:00Z",
              "status": "running",
              "metrics": { "cpu_percent": 2.5 },
              "quota": {
                "traffic_used_bytes": 536870912000,
                "traffic_total_bytes": 2147483648000,
                "traffic_unlimited": false
              },
              "metadata": {
                "region": "US",
                "public_ip": "198.51.100.42"
              }
            }
          ]
        }
        """
        let decoded = try JSONDecoder.vpsMonitor.decode(InstanceListResponse.self, from: Data(json.utf8))
        #expect(decoded.total == 1)
        let obs = try #require(decoded.items.first)
        #expect(obs.providerDisplayName == "六六云")
        #expect(obs.normalizedState == .online)
        #expect(obs.trafficPercent == 25.0)
        #expect(obs.ipAddresses.ipv4 == ["198.51.100.42"])
        #expect(IPAddressPrivacy.masked("198.51.100.42") == "198.51.*.*")

        let source = MonitorSource(name: "主节点", baseURL: "https://VPS.SJH.LIFE:443///")
        #expect(source.normalizedBaseURL == "https://VPS.SJH.LIFE:443")
        #expect(source.syncKey == "https://vps.sjh.life")
        #expect(!source.isLoopback)
    }

    @Test("Formatters handle bytes, bitrates, percentages, and provider labels")
    func formatters() {
        #expect(VPSFormat.bytes(0) == "0 B")
        #expect(VPSFormat.bytes(1024) == "1.00 KB")
        #expect(VPSFormat.bytes(1_073_741_824 * 12.5) == "12.5 GB")
        #expect(VPSFormat.bitrate(1_500_000) == "1.50 Mbps")
        #expect(VPSFormat.percent(39.04) == "39.0%")

        let aaitr = InstanceObservation(provider: "aaitr", instanceKey: "1", displayName: "Verizon", observedAt: "2026-12-31T10:00:00Z")
        #expect(aaitr.providerDisplayName == "AaITR")
    }

    @Test("TrafficHistoryAnalysis computes hourly deltas and excludes cycle resets")
    func trafficHistory() {
        let points = [
            HistoryPoint(
                observedAt: "2026-12-31T08:00:00Z",
                quota: [
                    "traffic_used_bytes": .number(100_000_000),
                    "traffic_reset_at": .string("2027-01-11T03:18:00Z")
                ]
            ),
            HistoryPoint(
                observedAt: "2026-12-31T08:30:00Z",
                quota: [
                    "traffic_used_bytes": .number(250_000_000),
                    "traffic_reset_at": .string("2027-01-11T03:18:00Z")
                ]
            ),
            // Cycle reset: counter drops back down
            HistoryPoint(
                observedAt: "2026-12-31T09:00:00Z",
                quota: [
                    "traffic_used_bytes": .number(10_000_000),
                    "traffic_reset_at": .string("2027-02-11T03:18:00Z")
                ]
            ),
            HistoryPoint(
                observedAt: "2026-12-31T09:30:00Z",
                quota: [
                    "traffic_used_bytes": .number(60_000_000),
                    "traffic_reset_at": .string("2027-02-11T03:18:00Z")
                ]
            )
        ]

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let analysis = TrafficHistoryAnalysis(points: points, range: .day, calendar: utcCalendar)
        #expect(analysis.excludedIntervals == 1)
        #expect(abs(analysis.totalBytes - 200_000_000) < 1)
        #expect(analysis.buckets.count == 2)
    }

    @Test("WidgetSnapshot sorts by highest traffic or custom order with pinned item first")
    func widgetSorting() {
        let snapshot = WidgetSnapshot.placeholder
        let highest = snapshot.sortedItems(mode: .highestTraffic)
        #expect(highest.first?.displayName == "BandwagonHost")

        let pinned = snapshot.sortedItems(mode: .highestTraffic, pinnedID: "placeholder-3")
        #expect(pinned.first?.displayName == "66ATT")

        let custom = snapshot.sortedItems(mode: .customOrder)
        #expect(custom.map(\.displayName) == ["BandwagonHost", "1313SanJose", "66ATT"])

        let multiOnly = snapshot.sortedItems(
            mode: .highestTraffic,
            selectedIDs: ["placeholder-3", "placeholder-2"],
            onlyShowSelected: true
        )
        #expect(multiOnly.map(\.displayName) == ["66ATT", "1313SanJose"])

        let multiFill = snapshot.sortedItems(
            mode: .highestTraffic,
            selectedIDs: ["placeholder-3"],
            onlyShowSelected: false
        )
        #expect(multiFill.map(\.displayName) == ["66ATT", "BandwagonHost", "1313SanJose"])
    }

    @Test("APIClient attaches Bearer Token and falls back when /api/v1/widget returns 404")
    func apiClientBearerAndWidgetFallback() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)

        let capturedAuth = LockedBox<String?>(nil)
        MockURLProtocol.handler = { request in
            capturedAuth.set(request.value(forHTTPHeaderField: "Authorization"))
            let path = request.url?.path ?? ""
            if path == "/api/v1/widget" {
                let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (response, Data(#"{"detail":"Not Found"}"#.utf8))
            }
            if path == "/api/v1/summary" {
                let body = """
                {
                  "generated_at": "2026-12-31T10:00:00Z",
                  "providers_total": 1,
                  "providers_ok": 1,
                  "instances_total": 1,
                  "instances_online": 1,
                  "instances_unlimited_traffic": 0,
                  "traffic_used_bytes": 1000,
                  "traffic_total_bytes": 2000
                }
                """
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, Data(body.utf8))
            }
            if path == "/api/v1/instances" {
                let body = """
                {
                  "total": 1,
                  "offset": 0,
                  "limit": 500,
                  "items": [
                    {
                      "provider": "bandwagon",
                      "instance_key": "bwg-1",
                      "display_name": "BandwagonHost",
                      "observed_at": "2026-12-31T10:00:00Z",
                      "status": "running",
                      "metrics": {},
                      "quota": {"traffic_used_bytes": 1000, "traffic_total_bytes": 2000},
                      "metadata": {}
                    }
                  ]
                }
                """
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, Data(body.utf8))
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let source = MonitorSource(name: "Test", baseURL: "https://vps.example.com")
        let client = try APIClient(baseURL: source.baseURL, bearerToken: "secret-token-123", session: session)
        let (summary, instances) = try await client.fetchWidgetData(source: source)
        #expect(capturedAuth.get() == "Bearer secret-token-123")
        #expect(summary.instancesOnline == 1)
        #expect(instances.count == 1)
        #expect(instances.first?.observation.displayName == "BandwagonHost")
    }

    @Test("CloudSyncMerger preserves explicit flags and merges newer preferences")
    func cloudSyncMerge() {
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        let newer = Date(timeIntervalSince1970: 1_700_010_000)

        let local = CloudSyncSnapshot(
            sources: [
                CloudSyncSourceEntry(
                    key: "https://vps.example.com",
                    id: UUID(),
                    name: "主监控服务",
                    baseURL: "https://vps.example.com",
                    isEnabled: true,
                    updatedAt: newer
                )
            ],
            preferences: [
                CloudSyncPreferenceEntry(
                    id: "local-tunnel|666clouds|203278",
                    alias: "66ATT",
                    countryOverride: "US",
                    manualResetTime: nil,
                    resetDayAnchor: nil,
                    autoAdvance: true,
                    updatedAt: older
                )
            ],
            order: ["local-tunnel|666clouds|203278"],
            orderUpdatedAt: older
        )
        let cloud = CloudSyncSnapshot(
            sources: [],
            preferences: [
                CloudSyncPreferenceEntry(
                    id: "local-tunnel|666clouds|203278",
                    alias: "66ATT 家宽",
                    countryOverride: nil,
                    manualResetTime: nil,
                    resetDayAnchor: nil,
                    autoAdvance: true,
                    updatedAt: newer,
                    countryOverrideCleared: false
                )
            ],
            order: ["local-tunnel|bandwagon|1", "local-tunnel|666clouds|203278"],
            orderUpdatedAt: newer
        )

        let merged = CloudSyncMerger.merge(local: local, cloud: cloud)
        #expect(merged.snapshot.preferences.first?.alias == "66ATT 家宽")
        #expect(merged.snapshot.preferences.first?.countryOverride == "US")
        #expect(merged.snapshot.order == ["local-tunnel|bandwagon|1", "local-tunnel|666clouds|203278"])
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
