import Foundation

public enum HistoryRange: Int, CaseIterable, Identifiable, Sendable {
    case day = 24, week = 168, month = 720
    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .day: "24 小时"
        case .week: "7 天"
        case .month: "30 天"
        }
    }
    public var bucketComponent: Calendar.Component { self == .day ? .hour : .day }

    public func axisLabel(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = self == .day ? "HH:mm" : "M/d"
        return formatter.string(from: date)
    }
}

public struct TrafficHistoryBucket: Identifiable, Sendable {
    public var id: Date { start }
    public let start: Date
    public let end: Date
    public var bytes: Double = 0
    public var coveredSeconds: Double = 0
    public var midpoint: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }

    public init(start: Date, end: Date, bytes: Double = 0, coveredSeconds: Double = 0) {
        self.start = start
        self.end = end
        self.bytes = bytes
        self.coveredSeconds = coveredSeconds
    }
}

public struct TrafficHistoryAnalysis: Sendable {
    public let buckets: [TrafficHistoryBucket]
    public let excludedIntervals: Int
    public var totalBytes: Double { buckets.reduce(0) { $0 + $1.bytes } }
    public var coveredSeconds: Double { buckets.reduce(0) { $0 + $1.coveredSeconds } }
    public var dailyAverage: Double? {
        coveredSeconds >= 3_600 ? totalBytes / coveredSeconds * 86_400 : nil
    }
    public var peak: TrafficHistoryBucket? { buckets.max { $0.bytes < $1.bytes } }

    public init(points: [HistoryPoint], range: HistoryRange, calendar: Calendar = .current) {
        let ordered = points.compactMap { point -> (Date, HistoryPoint)? in
            VPSFormat.date(point.observedAt).map { ($0, point) }
        }.sorted { $0.0 < $1.0 }
        var grouped: [Date: TrafficHistoryBucket] = [:]
        var previous: (date: Date, bytes: Double, reset: Date?)?
        var excluded = 0

        for (date, point) in ordered {
            guard let used = point.quota["traffic_used_bytes"]?.number, used.isFinite, used >= 0 else {
                previous = nil
                continue
            }
            let reset = VPSFormat.date(point.quota["traffic_reset_at"]?.string)
            defer { previous = (date, used, reset) }
            guard let prior = previous else { continue }
            let duration = date.timeIntervalSince(prior.date)
            guard duration > 0 else { continue }
            let crossedReset = prior.reset.map { $0 > prior.date && $0 <= date } ?? false
            let changedCycle = prior.reset != nil && reset != nil && prior.reset != reset
            guard used >= prior.bytes, !crossedReset, !changedCycle, duration <= 3_600 else {
                excluded += 1
                continue
            }
            let delta = used - prior.bytes
            var cursor = prior.date
            while cursor < date {
                guard let interval = calendar.dateInterval(of: range.bucketComponent, for: cursor) else { break }
                let end = min(date, interval.end)
                let seconds = end.timeIntervalSince(cursor)
                guard seconds > 0 else { break }
                var bucket = grouped[interval.start] ?? TrafficHistoryBucket(start: interval.start, end: interval.end)
                bucket.bytes += delta * seconds / duration
                bucket.coveredSeconds += seconds
                grouped[interval.start] = bucket
                cursor = end
            }
        }
        buckets = grouped.values.sorted { $0.start < $1.start }
        excludedIntervals = excluded
    }
}
