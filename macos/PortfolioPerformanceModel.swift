import Foundation
import SwiftUI

struct PerformancePoint: Decodable, Identifiable, Equatable {
    let key: String
    let label: String
    let startDate: String
    let endDate: String
    let valuedAt: String?
    let asOfText: String?
    let inProgress: Bool?
    let isOrigin: Bool?
    let future: Bool?
    let hasGap: Bool?
    let openingAssetsCny: Double?
    let cumOpeningAssetsCny: Double?
    let periodStartAt: String?
    let periodOpeningSource: String?
    let closingAssetsCny: Double?
    let positionsMvCny: Double?
    let cashCny: Double?
    let externalInflowCny: Double
    let cumInflowCny: Double?
    let periodPnlCny: Double?
    let cumPnlCny: Double?
    let periodReturnPct: Double?
    let cumReturnPct: Double?
    let netInvestedCny: Double?
    let accountPnlCny: Double?
    let accountReturnPct: Double?
    let periodMethod: String?
    let cumMethod: String?
    let quality: String
    let valuationQuality: String?
    let periodEstimated: Bool?
    let cumEstimated: Bool?
    let isCarryForward: Bool?
    let periodFlowUnknown: Bool?
    let cumFlowUnknown: Bool?
    let statusBadge: String?
    let methodNote: String?
    let evidenceNotes: [String]?
    let flowCount: Int?
    let days: [PerformancePoint]?
    var id: String { key }
}

struct PortfolioPerformance: Decodable, Equatable {
    let timeZone: String
    let originDate: String?
    let originAt: String?
    let asOfDate: String
    let asOfTime: String
    let defaultWindowDays: Int
    let methodTag: String
    let estimated: Bool?
    let hasPendingGaps: Bool?
    let daily: [PerformancePoint]
    let weekly: [PerformancePoint]
    let monthly: [PerformancePoint]
    let today: [PerformancePoint]?
    let windows: [String: PerformanceWindow]?
}

enum PerformanceMetric: String, CaseIterable, Identifiable {
    case returnPct = "return_pct"
    case pnlCny = "pnl_cny"
    case totalAssetsCny = "total_assets_cny"

    var id: String { rawValue }

    func tabTitle(_ en: Bool) -> String {
        switch self {
        case .returnPct: return en ? "Return %" : "收益率"
        case .pnlCny: return en ? "Return CNY" : "收益额"
        case .totalAssetsCny: return en ? "Total Assets" : "总资产"
        }
    }

}

enum PerformanceScope: String {
    case account, cumulative, period
}

enum PerfHelper {
    static func formatAmount(_ value: Double?, signed: Bool = false) -> String {
        guard let value, value.isFinite else { return "—" }
        let norm = abs(value) < 0.005 ? 0.0 : value
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.locale = Locale(identifier: "en_US_POSIX")
        nf.minimumFractionDigits = 2
        nf.maximumFractionDigits = 2
        nf.usesGroupingSeparator = true
        let body = nf.string(from: NSNumber(value: abs(norm))) ?? String(format: "%.2f", abs(norm))
        if norm < 0 {
            return "−" + body
        }
        if signed && norm > 0 {
            return "+" + body
        }
        return body
    }

    static func formatPercent(_ value: Double?, signed: Bool = true) -> String {
        guard let value, value.isFinite else { return "—" }
        let norm = abs(value) < 0.005 ? 0.0 : value
        if norm < 0 {
            return String(format: "−%.2f%%", abs(norm))
        }
        if signed && norm > 0 {
            return String(format: "+%.2f%%", norm)
        }
        return String(format: "%.2f%%", norm)
    }

    static func valueColor(_ value: Double?, metric: PerformanceMetric, upIsRed: Bool) -> Color {
        guard let value, value.isFinite else { return .secondary }
        if metric == .totalAssetsCny {
            return .accentColor
        }
        if abs(value) < 0.005 {
            return .secondary
        }
        if value > 0 {
            return upIsRed ? .red : .green
        }
        return upIsRed ? .green : .red
    }

}

struct PerformanceWindow: Decodable, Equatable {
    let requestedStartDate: String
    let effectiveStartAt: String
    let openingAssetsCny: Double?
    let openingSource: String
    let points: [String: PerformanceWindowPoint]
}

struct PerformanceWindowPoint: Decodable, Equatable {
    let pnlCny: Double?
    let returnPct: Double?
    let netFlowCny: Double?
    let method: String?
    let estimated: Bool?
}

enum PerformanceInterval: String, CaseIterable, Identifiable {
    case today
    case week = "w1"
    case month = "m1"
    case quarter = "m3"
    case year = "ytd"
    case all

    var id: String { rawValue }

    func title(_ en: Bool) -> String {
        switch self {
        case .today: return en ? "Today · Intraday" : "分时(今日)"
        case .week: return en ? "1W" : "近1周"
        case .month: return en ? "1M" : "近1月"
        case .quarter: return en ? "3M" : "近3月"
        case .year: return en ? "YTD" : "今年来"
        case .all: return en ? "All" : "全部"
        }
    }

    func requestedStart(asOf: String) -> String {
        guard let end = PerfHelper.day(asOf) else { return asOf }
        let calendar = PerfHelper.beijingCalendar
        switch self {
        case .today: return asOf
        case .week, .month, .quarter:
            let previousDays = self == .week ? 6 : (self == .month ? 29 : 89)
            return calendar.date(byAdding: .day, value: -previousDays, to: end).map(PerfHelper.dayString) ?? asOf
        case .year: return String(asOf.prefix(4)) + "-01-01"
        case .all: return ""
        }
    }
}

struct PerformanceSelection: Equatable {
    var interval: PerformanceInterval = .month
    var metric: PerformanceMetric = .returnPct
    var scope: PerformanceScope = .period
}

extension PerformancePoint {
    var rawQuality: String { valuationQuality ?? quality }
    var isFuture: Bool { future == true || rawQuality == "future" }
    var isPending: Bool { rawQuality == "pending" || (hasGap == true && days == nil) }
    var isValuationEstimated: Bool { rawQuality == "estimate" }
    var isPeriodEstimated: Bool { valuationQuality == nil ? isValuationEstimated : periodEstimated == true }
    var isCumulativeEstimated: Bool { valuationQuality == nil ? isValuationEstimated : cumEstimated == true }
    var sampleTime: Date? { PerfHelper.timestamp(valuedAt) ?? PerfHelper.timestamp(key + " +08:00") }
    var timeLabel: String? { sampleTime.map(PerfHelper.timeString) }
}

struct PerformanceReading {
    let point: PerformancePoint?
    let pnl: Double?
    let rate: Double?
    let opening: Double?
    let closing: Double?
    let netFlow: Double?
    let netInvested: Double?
    let method: String?
    let openingSource: String?
    let startAt: String?
    let earningsEstimated: Bool

    func value(_ metric: PerformanceMetric) -> Double? {
        let number: Double?
        switch metric {
        case .returnPct: number = rate
        case .pnlCny: number = pnl
        case .totalAssetsCny: number = closing
        }
        guard let number, number.isFinite else { return nil }
        return number
    }

    func estimated(_ metric: PerformanceMetric) -> Bool {
        metric == .totalAssetsCny ? point?.isValuationEstimated == true : earningsEstimated
    }
}

struct PerformanceSeries {
    let snapshot: PortfolioPerformance?
    let selection: PerformanceSelection
    let points: [PerformancePoint]
    let hasTodaySamples: Bool
    let requestedStart: String
    let effectiveStartAt: String?
    let window: PerformanceWindow?

    init(snapshot: PortfolioPerformance?, selection: PerformanceSelection) {
        self.snapshot = snapshot
        self.selection = selection
        let asOf = snapshot?.asOfDate ?? ""
        let interval = selection.interval
        let rollingWindow = snapshot?.windows?[interval.rawValue]
        window = rollingWindow
        let requested = rollingWindow?.requestedStartDate ?? interval.requestedStart(asOf: asOf)
        requestedStart = requested
        let today = (snapshot?.today ?? []).lazy.filter {
            $0.endDate == asOf && !$0.isFuture && $0.sampleTime != nil
        }
        hasTodaySamples = today.contains { !$0.isPending && $0.closingAssetsCny?.isFinite == true }
        if interval == .today {
            points = today.sorted { $0.key < $1.key }
            effectiveStartAt = points.last?.periodStartAt
        } else {
            effectiveStartAt = interval == .all
                ? snapshot?.originAt
                : rollingWindow?.effectiveStartAt ?? (requested < (snapshot?.originDate ?? "") ? snapshot?.originAt : nil)
            let start = max(requested, snapshot?.originDate ?? "")
            points = (snapshot?.daily ?? []).filter {
                $0.endDate >= start && $0.endDate <= asOf && !$0.isFuture
            }.sorted { $0.key < $1.key }
        }
    }

    var lastPoint: PerformancePoint? {
        if let last = points.last { return last }
        guard selection.interval == .today, let snapshot else { return nil }
        // A current daily mark can supply the summary even when there are no intraday points to plot.
        return snapshot.daily.last { $0.endDate == snapshot.asOfDate && !$0.isFuture }
    }

    static func todaySummary(_ snapshot: PortfolioPerformance?) -> PerformanceReading {
        let series = Self(snapshot: snapshot, selection: PerformanceSelection(interval: .today))
        return series.reading(series.lastPoint)
    }

    var wasClipped: Bool {
        guard selection.interval != .all, selection.interval != .today,
              let effectiveStartAt, let requested = PerfHelper.day(requestedStart),
              let effective = PerfHelper.timestamp(effectiveStartAt) else { return false }
        return effective > requested
    }

    func reading(_ point: PerformancePoint?) -> PerformanceReading {
        let isToday = selection.interval == .today
        let isAll = selection.interval == .all
        let roll = point.flatMap { window?.points[$0.key] }
        let visibleOpening = isToday ? point?.openingAssetsCny
            : (isAll ? point?.cumOpeningAssetsCny : window?.openingAssetsCny)
        let visibleFlow = isToday
            ? (point?.periodFlowUnknown == true ? nil : point?.externalInflowCny)
            : (isAll ? (point?.cumFlowUnknown == true ? nil : point?.cumInflowCny) : roll?.netFlowCny)
        let visibleStart = isToday ? point?.periodStartAt ?? effectiveStartAt
            : effectiveStartAt ?? (requestedStart.isEmpty ? nil : requestedStart)
        let visibleSource = isToday ? point?.periodOpeningSource : (isAll ? "origin" : window?.openingSource)
        let valid = point.map { !$0.isPending && !$0.isFuture } ?? false
        let hasEarnings = valid && !(isToday && point?.isCarryForward == true)
        let gain: Double?
        let rate: Double?
        let method: String?
        let estimate: Bool

        switch selection.scope {
        case .account:
            gain = point?.accountPnlCny
            rate = point?.accountReturnPct
            method = nil
            estimate = point?.isValuationEstimated == true
        case .cumulative:
            gain = point?.cumPnlCny
            rate = point?.cumReturnPct
            method = point?.cumMethod
            estimate = point?.isCumulativeEstimated == true
        case .period where isToday:
            gain = point?.periodPnlCny
            rate = point?.periodReturnPct
            method = point?.periodMethod
            estimate = point?.isPeriodEstimated == true
        case .period where isAll:
            gain = point?.cumPnlCny
            rate = point?.cumReturnPct
            method = point?.cumMethod
            estimate = point?.isCumulativeEstimated == true
        case .period:
            gain = roll?.pnlCny
            rate = roll?.returnPct
            method = roll?.method
            estimate = roll?.estimated == true
        }

        let usingOrigin = selection.scope == .cumulative || (selection.scope == .period && isAll)
        return PerformanceReading(
            point: point, pnl: hasEarnings ? gain : nil, rate: hasEarnings ? rate : nil,
            opening: usingOrigin ? point?.cumOpeningAssetsCny : visibleOpening,
            closing: valid ? point?.closingAssetsCny : nil,
            netFlow: usingOrigin ? (point?.cumFlowUnknown == true ? nil : point?.cumInflowCny) : visibleFlow,
            netInvested: valid ? point?.netInvestedCny : nil, method: method,
            openingSource: usingOrigin ? "origin" : visibleSource,
            startAt: usingOrigin ? snapshot?.originAt ?? snapshot?.originDate : visibleStart,
            earningsEstimated: hasEarnings && estimate && (gain != nil || rate != nil)
        )
    }
}

extension PerfHelper {
    static let beijingCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    private static func dateFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = beijingCalendar
        formatter.timeZone = beijingCalendar.timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static let dayFormatter = dateFormatter("yyyy-MM-dd")
    private static let timestampFormatter = dateFormatter("yyyy-MM-dd HH:mm:ss XXXXX")
    private static let timeFormatter = dateFormatter("HH:mm")

    static func day(_ value: String) -> Date? { dayFormatter.date(from: String(value.prefix(10))) }
    static func dayString(_ value: Date) -> String { dayFormatter.string(from: value) }
    static func timestamp(_ value: String?) -> Date? { value.flatMap { timestampFormatter.date(from: $0) } }
    static func timeString(_ value: Date) -> String { timeFormatter.string(from: value) }
    static func shortDay(_ value: String) -> String {
        String(value.prefix(10).suffix(5)).replacingOccurrences(of: "-", with: "/")
    }

    static func redactEvidence(_ value: String, amountsHidden: Bool, mask: String) -> String {
        guard amountsHidden else { return value }
        return value.replacingOccurrences(
            of: #"[+−-]?\p{Nd}+(?:[.,，]\p{Nd}+)*"#, with: mask, options: .regularExpression
        )
    }
}

struct PerformanceNavigation: Equatable {
    var selection = PerformanceSelection()
    private(set) var history: PerformanceSelection?
    var cursor: String?

    mutating func show(_ interval: PerformanceInterval) {
        guard interval != selection.interval else { return }
        if interval == .today {
            history = selection
            selection.scope = .period
        } else if let history {
            selection = history
            self.history = nil
        }
        selection.interval = interval
        cursor = nil
    }

    mutating func showTodayReturn() {
        show(.today)
        setScope(.period)
        cursor = nil
    }

    mutating func returnToHistory() {
        guard let history else { return }
        show(history.interval)
    }

    mutating func setScope(_ scope: PerformanceScope) {
        guard selection.scope != scope else { return }
        selection.scope = scope
        cursor = nil
    }

    mutating func setMetric(_ metric: PerformanceMetric) {
        guard selection.metric != metric else { return }
        selection.metric = metric
        cursor = nil
    }

    mutating func reconcile(keys: Set<String>, dayChanged: Bool = false) {
        if dayChanged || cursor.map({ !keys.contains($0) }) == true {
            cursor = nil
        }
    }
}

struct PerformanceAxis {
    let low: Double
    let high: Double
    let step: Double
    let ticks: [Double]
    let unit: Double

    init?(values: [Double], metric: PerformanceMetric, height: CGFloat) {
        let values = values.filter(\.isFinite)
        guard let minValue = values.min(), let maxValue = values.max() else { return nil }
        let isAsset = metric == .totalAssetsCny
        var a = isAsset ? minValue : min(minValue, 0)
        var b = isAsset ? maxValue : max(maxValue, 0)
        if b - a < 0.04 {
            let mid = a + (b - a) / 2
            let half: Double
            switch metric {
            case .returnPct: half = 0.10
            case .pnlCny: half = 1
            case .totalAssetsCny: half = max(1, abs(mid) * 0.005)
            }
            a = mid - half
            b = mid + half
        }
        let span = (b - a) / 0.64
        guard span.isFinite, span > 0 else { return nil }
        let low = a - span * 0.18
        let high = b + span * 0.18
        guard low.isFinite, high.isFinite else { return nil }
        let target = max(0.01, span / Double(min(5, max(3, Int(height / 30)))))
        let magnitude = pow(10, floor(log10(target)))
        let step = ([1.0, 2.0, 2.5, 5.0, 10.0].first { $0 * magnitude >= target } ?? 10) * magnitude
        let first = ceil((isAsset && minValue >= 0 ? max(0, low) : low) / step - 1e-10)
        let last = floor(high / step + 1e-10)
        let count = max(0, Int(last - first + 1))
        let ticks = (0..<count).map { (first + Double($0)) * step }
        self.low = low
        self.high = high
        self.step = step
        self.ticks = ticks
        unit = metric != .returnPct && ticks.contains { abs($0) >= 100_000 } ? 10_000 : 1
    }

    func y(_ value: Double, in plot: CGRect) -> CGFloat {
        plot.maxY - plot.height * CGFloat((value - low) / (high - low))
    }

    func label(_ value: Double, metric: PerformanceMetric) -> String {
        let scaledStep = step / unit
        let digits = (0...8).first { digits in
            let scaled = scaledStep * pow(10, Double(digits))
            return abs(scaled.rounded() - scaled) < max(1e-10, abs(scaled) * 1e-12)
        } ?? 8
        let value = value == 0 ? 0 : value / unit
        let digitsForValue = value == 0 ? 0 : digits
        let text = String(format: "%.*f", digitsForValue, abs(value))
        return (value < 0 ? "−" : "") + text + (metric == .returnPct ? "%" : "")
    }
}

struct PerformanceChartData {
    struct Sample {
        let point: PerformancePoint
        let time: Date
        let value: Double?
        let estimated: Bool

        var key: String { point.key }
    }

    let series: PerformanceSeries
    let samples: [Sample]
    let observations: [Sample]
    let axis: PerformanceAxis?

    var dense: Bool { observations.count >= 4 }
    var intraday: Bool { series.selection.interval == .today }
    var metric: PerformanceMetric { series.selection.metric }
    var available: [Sample] { dense ? samples : observations }

    init(series: PerformanceSeries, height: CGFloat) {
        self.series = series
        let intraday = series.selection.interval == .today
        let metric = series.selection.metric
        var sampleTimes = Set<Date>()
        samples = series.points.compactMap { point in
            guard let time = intraday ? point.sampleTime : PerfHelper.day(point.endDate),
                  sampleTimes.insert(time).inserted else { return nil }
            let reading = series.reading(point)
            return Sample(point: point, time: time, value: reading.value(metric), estimated: reading.estimated(metric))
        }.sorted { $0.time < $1.time }
        observations = samples.filter { $0.value != nil && (intraday || $0.point.isCarryForward != true) }
        let plotted = observations.count >= 4 ? samples : observations
        axis = PerformanceAxis(values: plotted.compactMap(\.value), metric: metric, height: height)
    }

    func isProvisional(_ sample: Sample) -> Bool {
        sample.key == samples.last?.key &&
            (sample.point.inProgress == true || sample.point.isValuationEstimated || sample.estimated)
    }

    func nextKey(from key: String?, left: Bool) -> String? {
        let points = available
        guard let key, let index = points.firstIndex(where: { $0.key == key }) else {
            return left ? points.last?.key : points.first?.key
        }
        return points[min(points.count - 1, max(0, index + (left ? -1 : 1)))].key
    }
}

struct PerformanceChartLayout {
    struct Slot {
        let sample: PerformanceChartData.Sample
        let x: CGFloat

        var key: String { sample.key }
    }

    struct Edge {
        let from: Slot
        let to: Slot
        let start: Double
        let end: Double
        let dashed: Bool

        // A signed edge contributes two pieces only when its interior crosses zero.
        func pieces(includeZero: Bool) -> [(start: CGPoint, end: CGPoint, sign: Double)] {
            let a = CGPoint(x: from.x, y: start)
            let b = CGPoint(x: to.x, y: end)
            guard includeZero, (start < 0 && end > 0) || (start > 0 && end < 0) else {
                return [(a, b, start == 0 ? end : start)]
            }
            let fraction = -start / (end - start)
            let intersection = CGPoint(x: a.x + (b.x - a.x) * fraction, y: 0)
            return [(a, intersection, start), (intersection, b, end)]
        }
    }

    let data: PerformanceChartData
    let plot: CGRect
    let slots: [Slot]
    let spacing: CGFloat

    init(data: PerformanceChartData, plot: CGRect) {
        self.data = data
        self.plot = plot
        let available = data.available
        guard let first = available.first, let last = available.last else {
            self.slots = []
            self.spacing = 0
            return
        }
        if !data.dense {
            let step = min(96, plot.width / CGFloat(available.count + 1))
            self.spacing = step
            self.slots = available.enumerated().map { index, sample in
                let offset = CGFloat(index) - CGFloat(available.count - 1) / 2
                return Slot(sample: sample, x: plot.midX + offset * step)
            }
            return
        }

        spacing = 0
        let series = data.series
        var lower = first.time
        var upper = last.time
        if data.intraday {
            if upper.timeIntervalSince(lower) < 3_600,
               let startOfDay = series.snapshot.flatMap({ PerfHelper.day($0.asOfDate) }),
               let endOfDay = PerfHelper.beijingCalendar.date(byAdding: .day, value: 1, to: startOfDay) {
                let middle = lower.addingTimeInterval(upper.timeIntervalSince(lower) / 2)
                lower = max(startOfDay, min(middle.addingTimeInterval(-1_800), endOfDay.addingTimeInterval(-3_600)))
                upper = lower.addingTimeInterval(3_600)
            }
        } else {
            if let start = PerfHelper.day(series.effectiveStartAt ?? series.requestedStart) {
                lower = min(lower, start)
            }
            if let end = series.snapshot.flatMap({ PerfHelper.day($0.asOfDate) }) {
                upper = max(upper, end)
            }
        }
        let span = max(1, upper.timeIntervalSince(lower))
        slots = available.map { sample in
            let fraction = sample.time.timeIntervalSince(lower) / span
            return Slot(sample: sample, x: plot.minX + 5 + CGFloat(fraction) * max(0, plot.width - 10))
        }
    }

    func hit(_ location: CGPoint) -> String? {
        guard plot.width > 0, plot.height > 0, !slots.isEmpty,
              location.x >= plot.minX, location.x <= plot.maxX,
              location.y >= plot.minY, location.y <= plot.maxY else { return nil }

        var low = 0
        var high = slots.count
        while low < high {
            let mid = (low + high) / 2
            if slots[mid].x < location.x { low = mid + 1 } else { high = mid }
        }
        let left = max(0, low - 1)
        let right = min(slots.count - 1, low)
        let nearest = slots[location.x <= (slots[left].x + slots[right].x) / 2 ? left : right]
        let distance = abs(nearest.x - location.x)

        if !data.dense {
            let radius = slots.count == 1 ? 18 : min(18, spacing / 2)
            return distance <= radius ? nearest.key : nil
        }
        if data.intraday {
            if left != right, slots[right].sample.time.timeIntervalSince(slots[left].sample.time) > 900, distance > 18 {
                return nil
            }
            if (location.x < slots[0].x || location.x > slots[slots.count - 1].x) && distance > 18 {
                return nil
            }
        }
        return nearest.key
    }

    var edges: [Edge] {
        guard data.dense else { return [] }
        return zip(slots, slots.dropFirst()).compactMap { from, to in
            guard let a = from.sample.value, let b = to.sample.value,
                  !data.intraday || to.sample.time.timeIntervalSince(from.sample.time) <= 900 else { return nil }
            return Edge(from: from, to: to, start: a, end: b, dashed: data.isProvisional(to.sample))
        }
    }
}
