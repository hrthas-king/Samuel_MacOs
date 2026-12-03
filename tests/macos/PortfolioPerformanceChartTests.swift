import CoreGraphics
import Foundation

@main
enum PortfolioPerformanceChartTests {
    static let plot = CGRect(x: 30, y: 4, width: 540, height: 144)

    static func main() throws {
        try readingsAndLegacy()
        try todayPortfolioReturn()
        try sparseGeometry()
        try continuousGeometry()
        try intradayGeometryAndNavigation()
        axes()
        print("Portfolio return readings, navigation and chart geometry passed")
    }

    private static func readingsAndLegacy() throws {
        let payload = payload(days: 95) { index, _ in
            index == 94 ? pending : ["cumReturnPct": Double(index) / 10, "accountReturnPct": -2.0]
        }
        let legacy = try decode(payload)
        let selection = PerformanceSelection()
        let unavailable = PerformanceSeries(snapshot: legacy, selection: selection)
        precondition(unavailable.points.count == 30)
        precondition(unavailable.window == nil)
        precondition(unavailable.reading(unavailable.points.first).pnl == nil)
        precondition(unavailable.reading(unavailable.points.first).closing != nil)
        let legacyCum = PerformanceSeries(snapshot: legacy,
            selection: PerformanceSelection(interval: .all, metric: .returnPct, scope: .cumulative))
        precondition(legacyCum.points.count == 95)
        precondition(legacyCum.reading(legacyCum.points[93]).rate == 9.3)

        let latestValid = legacy.daily[93].key
        let pendingKey = legacy.daily[94].key
        var modernPayload = payload
        modernPayload["windows"] = ["m1": [
            "requestedStartDate": unavailable.requestedStart,
            "effectiveStartAt": unavailable.requestedStart + " 00:00:00 +08:00",
            "openingAssetsCny": 250_000.00,
            "openingSource": "midnight",
            "points": [
                latestValid: ["pnlCny": -154.61, "returnPct": -0.061844, "netFlowCny": 0.0, "method": "twr", "estimated": true],
                pendingKey: ["pnlCny": NSNull(), "returnPct": NSNull(), "netFlowCny": 123.0, "estimated": false]
            ]
        ]]
        var modernDays = modernPayload["daily"] as! [[String: Any]]
        modernDays[93]["closingAssetsCny"] = 249_845.39
        modernDays[93]["accountPnlCny"] = -5_154.61
        modernDays[93]["valuationQuality"] = "verified"
        modernDays[93]["quality"] = "estimate"
        modernDays[94]["periodFlowUnknown"] = true
        modernPayload["daily"] = modernDays
        let modern = try decode(modernPayload)
        let month = PerformanceSeries(snapshot: modern, selection: selection)
        let valid = month.reading(modern.daily[93])
        precondition(PerfHelper.formatAmount(valid.pnl, signed: true) == "−154.61")
        precondition(PerfHelper.formatPercent(valid.rate) == "−0.06%")
        precondition(PerfHelper.formatAmount(valid.opening) == "250,000.00")
        precondition(PerfHelper.formatAmount(valid.closing) == "249,845.39")
        precondition(PerfHelper.formatAmount(valid.netFlow) == "0.00")
        precondition(valid.estimated(.returnPct) && !valid.estimated(.totalAssetsCny))
        precondition(!modern.daily[93].isCumulativeEstimated)
        let missing = month.reading(month.lastPoint)
        precondition(missing.point?.key == pendingKey && missing.closing == nil && missing.pnl == nil && missing.rate == nil)
        precondition(missing.opening == valid.opening && missing.netFlow == 123)
        let account = PerformanceSeries(snapshot: modern,
            selection: PerformanceSelection(interval: .month, metric: .totalAssetsCny, scope: .account))
        let accountReading = account.reading(modern.daily[93])
        precondition(accountReading.pnl == -5_154.61 && accountReading.rate == -2 && accountReading.netInvested == 255_000.00)
        precondition(accountReading.opening == valid.opening && accountReading.netFlow == 0)
        precondition(accountReading.value(.totalAssetsCny) == valid.closing)
        precondition(PerfHelper.formatAmount(-0.001, signed: true) == "0.00")
        precondition(PerfHelper.formatPercent(-0.001) == "0.00%")
        precondition(PerfHelper.redactEvidence("估值 −249,845.39 元", amountsHidden: true, mask: "••••") == "估值 •••• 元")
        precondition(PerformanceInterval.week.requestedStart(asOf: "2026-12-02") == "2026-11-26")
        precondition(PerformanceInterval.month.requestedStart(asOf: "2026-12-02") == "2026-11-03")
        precondition(PerformanceInterval.quarter.requestedStart(asOf: "2026-12-02") == "2026-09-04")
        precondition(PerformanceInterval.year.requestedStart(asOf: "2026-01-01") == "2026-01-01")
        precondition(PerformanceInterval.week.requestedStart(asOf: "2024-03-06") == "2024-02-29")
    }

    private static func todayPortfolioReturn() throws {
        var frame = payload(days: 2) { i, day in
            i == 0 ? ["periodPnlCny": 470.0] : [
                "periodPnlCny": 590.0, "periodReturnPct": 2.95,
                "periodStartAt": day + " 00:00:00 +08:00", "valuationQuality": "estimate"
            ]
        }
        let captured = try decode(frame)
        let daySelection = PerformanceSelection(interval: .today)
        let close = PerformanceSeries.todaySummary(captured)
        precondition(close.pnl == 590 && close.rate == 2.95,
                     "a saved valuation for today must be used when intraday samples are missing")

        let date = captured.asOfDate
        frame["today"] = [
            point(day: date, replacing: [
                "key": date + " 15:00:00", "valuedAt": date + " 15:00:00 +08:00",
                "periodPnlCny": 470.0, "periodReturnPct": 2.35
            ]),
            point(day: date, replacing: [
                "key": date + " 16:00:00", "valuedAt": date + " 16:00:00 +08:00",
                "periodPnlCny": 590.0, "periodReturnPct": 2.95
            ])
        ]
        let live = try decode(frame)
        let curve = PerformanceSeries(snapshot: live, selection: daySelection)
        precondition(curve.reading(curve.points.first).pnl == 470)
        let end = curve.reading(curve.lastPoint)
        let total = PerformanceSeries.todaySummary(live)
        precondition(total.point?.key == end.point?.key && total.pnl == end.pnl && total.rate == end.rate)
        precondition(PerfHelper.formatAmount(total.pnl, signed: true) == "+590.00")

        var navigation = PerformanceNavigation()
        let history = navigation.selection
        navigation.show(.today)
        navigation.setScope(.account)
        navigation.cursor = curve.points.first?.key
        navigation.showTodayReturn()
        precondition(navigation.selection.scope == .period && navigation.cursor == nil)
        navigation.returnToHistory()
        precondition(navigation.selection == history)

        frame["today"] = []
        frame["daily"] = [point(day: captured.daily[0].endDate, replacing: ["periodPnlCny": 470.0])]
        let waiting = try decode(frame)
        precondition(PerformanceSeries.todaySummary(waiting).pnl == nil, "do not reuse yesterday's P&L")
    }

    private static func sparseGeometry() throws {
        for count in 0...4 {
            let perf = try decode(payload(days: count + 2) { i, _ in
                if i == count { return ["isCarryForward": true, "quality": "closed"] }
                if i > count { return pending }
                return ["cumReturnPct": 0.5]
            })
            let layout = makeLayout(perf)
            precondition(layout.data.observations.count == count)
            precondition(layout.data.dense == (count == 4))
            if count < 4 {
                precondition(layout.slots.count == count && layout.edges.isEmpty)
            }
            if count == 1 {
                precondition(layout.slots[0].x == plot.midX)
                precondition(layout.hit(CGPoint(x: plot.midX + 18, y: plot.midY)) == perf.daily[0].key)
                precondition(layout.hit(CGPoint(x: plot.midX + 19, y: plot.midY)) == nil)
            }
            if count == 2 || count == 3 {
                precondition(layout.slots[1].x - layout.slots[0].x == 96)
                precondition(layout.hit(CGPoint(x: layout.slots[0].x + 48, y: plot.midY)) == nil)
            }
            if let slot = layout.slots.first {
                precondition(layout.hit(CGPoint(x: slot.x, y: plot.maxY + 1)) == nil)
                precondition(layout.hit(CGPoint(x: slot.x, y: plot.midY)) == slot.key)
            }
        }
    }

    private static func continuousGeometry() throws {
        let perf = try decode(payload(days: 101) { index, _ in
            if index == 1 || index == 101 { return pending }
            if index == 3 { return ["isCarryForward": true, "quality": "closed", "cumReturnPct": 3.0] }
            return [
                "cumReturnPct": index.isMultiple(of: 2) ? -1.0 : 3.0,
                "valuationQuality": "verified", "quality": "estimate", "cumEstimated": true,
                "inProgress": index == 100
            ]
        })
        let layout = makeLayout(perf)
        precondition(layout.slots.count == 101 && layout.data.observations.count == 99)
        precondition(!layout.edges.contains { $0.from.key == perf.daily[1].key || $0.to.key == perf.daily[1].key })
        precondition(layout.edges.filter(\.dashed).map { $0.to.key } == [perf.daily.last!.key])
        let slot = layout.slots[1]
        precondition(layout.hit(CGPoint(x: slot.x, y: plot.midY)) == slot.key)
        let first = layout.slots[2]
        let next = layout.slots[3]
        precondition(layout.hit(CGPoint(x: (first.x + next.x) / 2, y: plot.midY)) == first.key)
        let split = layout.edges[0].pieces(includeZero: true)
        precondition(split.count == 2 && split[0].end.y == 0 && split[1].start == split[0].end)
        precondition(abs(split[0].end.x - (first.x + (next.x - first.x) / 4)) < 0.00001)
        let assets = makeLayout(perf, selection: PerformanceSelection(interval: .all, metric: .totalAssetsCny, scope: .cumulative))
        precondition(assets.data.samples[2].estimated == false)
        precondition(assets.edges.allSatisfy { $0.pieces(includeZero: false).count == 1 })

        let missing = try decode(payload(days: 6) { index, _ in
            index == 5 ? pending : ["cumReturnPct": 2.0, "quality": "estimate"]
        })
        let gapAtEnd = makeLayout(missing)
        precondition(gapAtEnd.edges.allSatisfy { !$0.dashed })
        precondition(gapAtEnd.data.series.reading(gapAtEnd.data.series.lastPoint).pnl == nil)
    }

    private static func intradayGeometryAndNavigation() throws {
        var daily = payload(days: 6) { _, _ in ["inProgress": true] }
        let date = daily["asOfDate"] as! String
        daily["today"] = ["09:00:00", "09:05:00", "10:32:00", "10:39:00"].map { time in
            point(day: date, replacing: [
                "key": date + " " + time, "valuedAt": date + " " + time + " +08:00",
                "periodPnlCny": 400.0, "periodReturnPct": 0.36, "periodFlowUnknown": true,
                "cumReturnPct": 2.0, "inProgress": time == "10:39:00"
            ])
        }
        let perf = try decode(daily)
        var navigation = PerformanceNavigation()
        navigation.show(.quarter)
        navigation.setScope(.account)
        navigation.setMetric(.pnlCny)
        let historical = navigation.selection
        navigation.cursor = perf.daily[3].key
        navigation.show(.today)
        precondition(navigation.selection.scope == .period && navigation.cursor == nil)
        let layout = makeLayout(perf, selection: navigation.selection)
        let slots = layout.slots
        precondition(slots.count == 4 && layout.edges.count == 2 && layout.edges.last?.dashed == true)
        let gap = CGPoint(x: (slots[1].x + slots[2].x) / 2, y: plot.midY)
        precondition(layout.hit(gap) == nil)
        precondition(layout.hit(CGPoint(x: slots[1].x + 12, y: plot.midY)) == slots[1].key)
        let series = layout.data.series
        precondition(series.reading(series.lastPoint).pnl == 400 && series.reading(series.lastPoint).netFlow == nil)
        precondition(layout.data.nextKey(from: nil, left: true) == slots.last?.key)
        precondition(layout.data.nextKey(from: nil, left: false) == slots.first?.key)
        precondition(layout.data.nextKey(from: slots[1].key, left: false) == slots[2].key)
        navigation.cursor = slots[1].key
        let stable = Set(slots.map(\.key))
        navigation.reconcile(keys: stable)
        precondition(navigation.cursor == slots[1].key)
        navigation.reconcile(keys: stable, dayChanged: true)
        precondition(navigation.cursor == nil && navigation.selection.interval == .today)
        navigation.setMetric(.totalAssetsCny)
        navigation.setScope(.cumulative)
        navigation.returnToHistory()
        precondition(navigation.selection == historical && navigation.cursor == nil)

        daily["today"] = ["00:00:00", "00:01:00", "00:03:00", "00:05:00"].map { time in
            point(day: date, replacing: ["key": date + " " + time, "valuedAt": date + " " + time + " +08:00", "periodPnlCny": 4.0])
        }
        let compactTime = makeLayout(try decode(daily),
                selection: PerformanceSelection(interval: .today, metric: .pnlCny, scope: .period))
        precondition(compactTime.slots.last!.x - compactTime.slots.first!.x < plot.width / 10)
        precondition(compactTime.hit(CGPoint(x: plot.midX, y: plot.midY)) == nil)
    }

    private static func axes() {
        let negative = PerformanceAxis(values: [-236, -154.61], metric: .pnlCny, height: 144)!
        precondition(abs(negative.low - (-302.375)) < 0.000001 && abs(negative.high - 66.375) < 0.000001)
        precondition(negative.step == 100 && negative.ticks == [-300, -200, -100, 0])
        precondition(abs(negative.y(-236, in: plot) - (plot.maxY - plot.height * 0.18)) < 0.000001)
        precondition(abs(negative.y(0, in: plot) - (plot.minY + plot.height * 0.18)) < 0.000001)
        let positive = PerformanceAxis(values: [4.0, 16.0], metric: .returnPct, height: 112)!
        precondition(positive.low < 0 && positive.label(0, metric: .returnPct) == "0%")
        let crossing = PerformanceAxis(values: [-2.0, 2.0], metric: .returnPct, height: 144)!
        precondition(crossing.ticks.filter { $0 == 0 }.count == 1)
        let flat = PerformanceAxis(values: [0.0, 0.0], metric: .pnlCny, height: 144)!
        precondition(flat.low < -1 && flat.high > 1)
        let near = PerformanceAxis(values: [-0.001, 0.003], metric: .returnPct, height: 112)!
        precondition(near.step >= 0.01 && near.label(-0.0, metric: .returnPct) == "0%")
        let assets = PerformanceAxis(values: [250_000.00, 249_845.39], metric: .totalAssetsCny, height: 144)!
        precondition(assets.low > 200_000 && assets.unit == 10_000 && assets.label(249_900, metric: .totalAssetsCny) == "24.99")
        let lowAssets = PerformanceAxis(values: [0.0], metric: .totalAssetsCny, height: 112)!
        precondition(lowAssets.low < 0 && lowAssets.ticks.allSatisfy { $0 >= 0 })
        precondition(PerformanceAxis(values: [.nan, .infinity], metric: .pnlCny, height: 112) == nil)
    }

    private static let pending: [String: Any] = ["quality": "pending", "hasGap": true, "closingAssetsCny": NSNull()]

    private static func makeLayout(_ perf: PortfolioPerformance, selection: PerformanceSelection =
        PerformanceSelection(interval: .all, metric: .returnPct, scope: .cumulative)) -> PerformanceChartLayout {
        let series = PerformanceSeries(snapshot: perf, selection: selection)
        return PerformanceChartLayout(data: PerformanceChartData(series: series, height: plot.height), plot: plot)
    }

    private static func point(day: String, replacing fields: [String: Any]) -> [String: Any] {
        [
            "key": day, "label": String(day.suffix(5)), "startDate": day, "endDate": day,
            "valuedAt": day + " 16:00:00 +08:00", "quality": "verified",
            "openingAssetsCny": 100_000.0, "cumOpeningAssetsCny": 100_000.0,
            "closingAssetsCny": 100_500.0, "externalInflowCny": 0.0, "cumInflowCny": 0.0,
            "periodPnlCny": 500.0, "cumPnlCny": 500.0, "cumReturnPct": 0.5,
            "netInvestedCny": 255_000.00
        ].merging(fields) { _, fresh in fresh }
    }

    private static func payload(days: Int, fields: (Int, String) -> [String: Any]) -> [String: Any] {
        let start = PerfHelper.day("2026-08-20")!
        let daily = (0..<days).map { index in
            let date = PerfHelper.dayString(start.addingTimeInterval(Double(index) * 86_400))
            return point(day: date, replacing: fields(index, date))
        }
        let end = daily.last!["endDate"] as! String
        return [
            "timeZone": "Asia/Shanghai", "originDate": "2026-08-20", "originAt": "2026-08-20 09:00:00 +08:00",
            "asOfDate": end, "asOfTime": end + " 16:00:00 +08:00", "defaultWindowDays": 30,
            "methodTag": "TWR", "daily": daily, "weekly": [], "monthly": []
        ]
    }

    private static func decode(_ json: [String: Any]) throws -> PortfolioPerformance {
        try JSONDecoder().decode(PortfolioPerformance.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
