import Charts
import SwiftUI
import VPSMonitorCore

struct IOSHistoryChartView: View {
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore

    var body: some View {
        VStack(spacing: 14) {
            IOSHistorySection(instance: instance, store: store, isTraffic: true)
            IOSHistorySection(instance: instance, store: store, isTraffic: false)
        }
    }
}

private struct IOSHistorySection: View {
    let instance: MonitoredInstance
    @ObservedObject var store: IOSMonitorStore
    let isTraffic: Bool

    @State private var range: HistoryRange = .day
    @State private var points: [HistoryPoint] = []
    @State private var analysis = TrafficHistoryAnalysis(points: [], range: .day)
    @State private var samples: [HistorySample] = []
    @State private var windowEnd = Date.now
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selectedDate: Date?

    private var domain: ClosedRange<Date> {
        windowEnd.addingTimeInterval(-Double(range.rawValue) * 3_600)...windowEnd
    }

    private var taskID: String { "\(instance.id)-\(range.rawValue)-\(isTraffic)" }

    var body: some View {
        IOSSectionCard(
            title: isTraffic ? "流量消耗分析" : "使用率趋势",
            symbol: isTraffic ? "chart.bar.xaxis" : "chart.xyaxis.line"
        ) {
            Picker("时间范围", selection: $range) {
                ForEach(HistoryRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if isTraffic {
                HStack {
                    Text(range == .day ? "每小时新增消耗（估算）" : "每日新增消耗（估算）")
                    Spacer()
                    Text(range.title)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("\(domain.lowerBound.formatted(.dateTime.month().day().hour().minute())) — \(windowEnd.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let errorMessage {
                VStack(spacing: 8) {
                    ContentUnavailableView(
                        "无法加载历史",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                    .frame(minHeight: 140)
                    Button("重试") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if isTraffic {
                if analysis.buckets.isEmpty {
                    ContentUnavailableView(
                        "暂无可分析的流量历史",
                        systemImage: "chart.bar.xaxis",
                        description: Text("需要同一计费周期内至少两次有效累计用量。")
                    )
                    .frame(minHeight: 140)
                } else {
                    trafficChart(analysis)
                }
            } else {
                if samples.isEmpty {
                    ContentUnavailableView(
                        "暂无使用率历史",
                        systemImage: "chart.xyaxis.line",
                        description: Text("此时间范围内没有 CPU 或内存采样。")
                    )
                    .frame(minHeight: 140)
                } else {
                    utilizationChart
                }
            }
        }
        .task(id: taskID) {
            await load()
        }
    }

    private var utilizationChart: some View {
        Chart(samples) { sample in
            LineMark(
                x: .value("时间", sample.date),
                y: .value("使用率", sample.value),
                series: .value("分段", sample.segment)
            )
            .foregroundStyle(by: .value("指标", sample.metric))
            .lineStyle(StrokeStyle(lineWidth: 1.8))
        }
        .chartForegroundStyleScale(["CPU": Color.blue, "内存": Color.purple])
        .chartYScale(domain: 0...100)
        .chartXScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) {
                AxisGridLine().foregroundStyle(.secondary.opacity(0.14))
                AxisValueLabel(format: Decimal.FormatStyle.Percent.percent.scale(1))
            }
        }
        .chartXAxis { timeAxis }
        .frame(height: 180)
    }

    private func trafficChart(_ data: TrafficHistoryAnalysis) -> some View {
        let selected = selectedDate.flatMap { date in
            data.buckets.first { date >= $0.start && date < $0.end }
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已记录消耗").font(.caption).foregroundStyle(.secondary)
                    Text(VPSFormat.bytes(data.totalBytes)).font(.headline.monospacedDigit())
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("有效时段日均").font(.caption).foregroundStyle(.secondary)
                    Text(VPSFormat.bytes(data.dailyAverage)).font(.headline.monospacedDigit())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Chart(data.buckets) { bucket in
                BarMark(
                    xStart: .value("开始", max(bucket.start, domain.lowerBound)),
                    xEnd: .value("结束", min(bucket.end, domain.upperBound)),
                    y: .value("新增流量", bucket.bytes)
                )
                .foregroundStyle(Color.blue.opacity(selected == nil || selected?.id == bucket.id ? 0.85 : 0.3))
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: 0...max(1, (data.peak?.bytes ?? 0) * 1.15))
            .chartXAxis { timeAxis }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.14))
                    AxisValueLabel {
                        if let bytes = value.as(Double.self) {
                            Text(VPSFormat.bytes(bytes)).font(.caption2)
                        }
                    }
                }
            }
            .chartXSelection(value: $selectedDate)
            .frame(height: 180)

            if let bucket = selected ?? data.peak {
                HStack {
                    Text(selected == nil ? "最高记录时段" : "选中时段")
                    Spacer()
                    Text("\(bucket.start.formatted(date: .abbreviated, time: range == .day ? .shortened : .omitted)) · \(VPSFormat.bytes(bucket.bytes))")
                        .monospacedDigit()
                }
                .font(.caption)
            }
        }
    }

    @AxisContentBuilder
    private var timeAxis: some AxisContent {
        AxisMarks(values: .stride(by: range == .day ? .hour : .day, count: range == .day ? 6 : range == .week ? 2 : 7)) { value in
            AxisGridLine().foregroundStyle(.secondary.opacity(0.1))
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(range.axisLabel(date))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func buildSamples(metric: String, extractor: (HistoryPoint) -> Double?) -> [HistorySample] {
        var segment = 0
        var previous: Date?
        var result: [HistorySample] = []
        for point in points {
            guard let date = VPSFormat.date(point.observedAt),
                  let value = extractor(point), value.isFinite else {
                segment += 1
                previous = nil
                continue
            }
            if let previous, date.timeIntervalSince(previous) > 3_600 { segment += 1 }
            previous = date
            result.append(HistorySample(date: date, value: value, metric: metric, segment: "\(metric)-\(segment)"))
        }
        return result
    }

    private func load() async {
        let requestedID = taskID
        let requestedRange = range
        let end = Date.now
        windowEnd = end
        points = []
        selectedDate = nil
        errorMessage = nil
        isLoading = true

        do {
            let response = try await store.fetchHistory(for: instance, hours: requestedRange.rawValue)
            try Task.checkCancellation()
            guard requestedID == taskID else { return }
            let cutoff = end.addingTimeInterval(-Double(requestedRange.rawValue) * 3_600)
            points = response.points.filter {
                guard let date = VPSFormat.date($0.observedAt) else { return false }
                return date >= cutoff && date <= end
            }.sorted { (VPSFormat.date($0.observedAt) ?? .distantPast) < (VPSFormat.date($1.observedAt) ?? .distantPast) }

            if isTraffic {
                analysis = TrafficHistoryAnalysis(points: points, range: requestedRange)
            } else {
                samples = buildSamples(metric: "CPU", extractor: { $0.metric("cpu_percent") }) +
                    buildSamples(metric: "内存", extractor: { $0.memoryPercent })
            }
            isLoading = false
        } catch {
            guard !Task.isCancelled, requestedID == taskID else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }
}

private struct HistorySample: Identifiable {
    var id: String { "\(metric)-\(date.timeIntervalSince1970)" }
    let date: Date
    let value: Double
    let metric: String
    let segment: String
}
