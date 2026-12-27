import AppKit
import SwiftUI

struct PortfolioPerformanceView: View {
    let perf: PortfolioPerformance?
    let upIsRed: Bool
    let en: Bool
    let amountsHidden: Bool
    var compact = false
    var todayRequest = 0
    @ViewState private var navigation = PerformanceNavigation()

    @ViewState private var detail: Detail?
    @FocusState private var chartFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private enum Detail: Identifiable {
        case options, point(String)

        var id: String {
            switch self {
            case .options: return "options"
            case .point(let key): return key
            }
        }
    }

    private func tr(_ zh: String, _ english: String) -> String { en ? english : zh }
    private var height: CGFloat { compact ? 112 : 144 }
    private var scopeTitle: String {
        switch navigation.selection.scope {
        case .account: return tr("账户累计", "Account to Date")
        case .cumulative: return tr("建档以来", "Since Tracking")
        case .period: return navigation.selection.interval == .today
            ? tr("今日账户收益", "Today's Portfolio Return") : tr("区间收益", "Period Return")
        }
    }

    var body: some View {
        let series = PerformanceSeries(snapshot: perf, selection: navigation.selection)
        let chart = PerformanceChartData(series: series, height: height)
        let keys = Set(chart.available.map(\.key))
        let inspected = navigation.cursor.flatMap { key in chart.available.first { $0.key == key }?.point }
        let reading = series.reading(inspected ?? series.lastPoint)

        VStack(alignment: .leading, spacing: 8) {
            heading(reading, series: series)
            kpis(reading)
                .accessibilityElement(children: .combine)
            if navigation.selection.scope == .account {
                Text(tr("可见区间", "Visible Range"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            summary(reading, inspecting: inspected != nil)
            filters
            if let axis = chart.axis, !amountsHidden || navigation.selection.metric == .returnPct {
                plot(chart, axis: axis, reading: reading)
            } else {
                Text(emptyReason(chart, reading: reading))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: height + 20)
                    .multilineTextAlignment(.center)
                    .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 5))
            }
            footer(chart)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onChange(of: keys) { keys in
            navigation.reconcile(keys: keys)
            if case .point(let key) = detail, !series.points.contains(where: { $0.key == key }) {
                detail = nil
            }
        }
        .onChange(of: perf?.asOfDate) { _ in
            navigation.reconcile(keys: keys, dayChanged: true)
            detail = nil
        }
        .onChange(of: amountsHidden) { _ in navigation.cursor = nil }
        .onChange(of: todayRequest) { _ in showTodayReturn() }
        .onChange(of: navigation.cursor) { key in
            guard key != nil, NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.keyWindow else { return }
            NSAccessibility.post(element: window, notification: .announcementRequested,
                                 userInfo: [.announcement: spoken(reading),
                                            .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        .onExitCommand { escape() }
    }

    private func heading(_ reading: PerformanceReading, series: PerformanceSeries) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let history = navigation.history {
                    Button {
                        navigation.returnToHistory()
                        detail = nil
                    } label: {
                        Label(tr("返回\(history.interval.title(en))", "Back to \(history.interval.title(en))"),
                              systemImage: "arrow.left")
                    }
                    .buttonStyle(.borderless)
                }
                Text(tr("收益曲线", "Performance Curve"))
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Button {
                    detail = .options
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .buttonStyle(.borderless)
                .help(tr("收益口径、估值来源与自然周期明细", "Return basis, valuation evidence and calendar periods"))
                .accessibilityLabel(tr("收益口径与估值说明", "Return basis and valuation details"))
                .popover(item: $detail, arrowEdge: .bottom) { detail in
                    details(detail, series: series)
                }

                Spacer(minLength: 8)
                if let status = status(reading) {
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(reading.point?.isPending == true || reading.earningsEstimated ||
                                         reading.estimated(navigation.selection.metric) ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(scopeTitle).fontWeight(.medium)
                    coverage(reading, series: series)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(scopeTitle).fontWeight(.medium)
                    coverage(reading, series: series)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func coverage(_ reading: PerformanceReading, series: PerformanceSeries) -> some View {
        let end = reading.point.map { displayDate($0, intraday: series.selection.interval == .today) }
            ?? perf.map { PerfHelper.shortDay($0.asOfDate) }
        let clipped = series.wasClipped && navigation.selection.scope != .cumulative
        let start = reading.startAt.map { displayStart($0, includeTime: clipped || series.selection.interval == .today) }
        return Text(start.map { (clipped ? tr("实际自 ", "Actual start ") : "") + $0 }
            .map { $0 + (end.map { " → " + $0 } ?? "") } ?? end ?? "")
            .monospacedDigit()
    }

    private func kpis(_ reading: PerformanceReading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            kpi(tr("收益额 (元)", "Return (CNY)"), value: amount(reading.pnl, signed: true),
                size: 32, tint: heroColor(reading.pnl, metric: .pnlCny))
            kpi(tr("收益率", "Return (%)"), value: PerfHelper.formatPercent(reading.rate),
                size: 24, tint: heroColor(reading.rate, metric: .returnPct))
            Spacer(minLength: 0)
        }
    }

    private func kpi(_ title: String, value: String, size: CGFloat, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: size, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func summary(_ reading: PerformanceReading, inspecting: Bool) -> some View {
        let opening = summaryField(tr("期初资产", "Opening Assets"), reading.opening)
        let closing = summaryField(inspecting ? tr("当时资产", "Assets at Point") : tr("期末资产", "Closing Assets"),
                                   reading.closing, bold: navigation.selection.metric == .totalAssetsCny)
        let flow = summaryField(tr("净入金", "Net Inflow"), reading.netFlow, signed: true)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { opening; closing; flow }.fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 16) { opening; closing }
                flow
            }
        }
    }

    private func summaryField(_ title: String, _ value: Double?, signed: Bool = false, bold: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text(amount(value, signed: signed)).monospacedDigit()
                .fontWeight(bold ? .semibold : .regular)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { metrics; Spacer(minLength: 0); intervals }
            VStack(alignment: .leading, spacing: 6) { metrics; intervals }
        }
    }

    private var metrics: some View {
        Picker(selection: Binding(get: { navigation.selection.metric }, set: {
            navigation.setMetric($0)
            detail = nil
        })) {
            ForEach(PerformanceMetric.allCases) { metric in
                Text(metric.tabTitle(en)).tag(metric)
            }
        } label: {
            Text(tr("图表指标", "Chart Metric"))
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    private var intervals: some View {
        Picker(selection: Binding(get: { navigation.selection.interval }, set: {
            navigation.show($0)
            detail = nil
        })) {
            ForEach(PerformanceInterval.allCases) { interval in
                Text(interval.title(en)).tag(interval)
            }
        } label: {
            Text(tr("时间区间", "Time Range"))
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    @ViewBuilder
    private func plot(_ chart: PerformanceChartData, axis: PerformanceAxis, reading: PerformanceReading) -> some View {
        let canvas = PerformanceCanvas(data: chart, axis: axis, height: height, upIsRed: upIsRed, en: en,
                          cursor: navigation.cursor, onHover: inspect, onClick: { key in
            chartFocused = true
            open(key, in: chart.series)
        })
        .focusable()
        .focused($chartFocused)
        .onMoveCommand { direction in
            guard direction == .left || direction == .right else { return }
            inspect(chart.nextKey(from: navigation.cursor, left: direction == .left))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("收益曲线", "Performance Curve"))
        .accessibilityValue(spoken(reading))
        .accessibilityHint(tr("左右巡览估值。按回车查看明细。", "Move left or right through valuations. Press Return for details."))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: inspect(chart.nextKey(from: navigation.cursor, left: false))
            case .decrement: inspect(chart.nextKey(from: navigation.cursor, left: true))
            @unknown default: break
            }
        }
        .accessibilityAction {
            open(navigation.cursor ?? chart.available.last?.key, in: chart.series)
        }

        if #available(macOS 14, *) {
            canvas.onKeyPress(.return) {
                open(navigation.cursor ?? chart.available.last?.key, in: chart.series)
                return .handled
            }
        } else {
            canvas.background {
                if chartFocused {
                    Button {
                        open(navigation.cursor ?? chart.available.last?.key, in: chart.series)
                    } label: { EmptyView() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityHidden(true)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                }
            }
        }
    }

    private func footer(_ chart: PerformanceChartData) -> some View {
        let count = chart.observations.count
        let visible = !amountsHidden || chart.metric == .returnPct
        return HStack(spacing: 10) {
            if visible, let last = chart.available.last(where: { $0.value != nil }), last.key != chart.series.lastPoint?.key {
                let date = displayDate(last.point, intraday: chart.intraday)
                Text(tr("最后有效值 \(date)", "Last available \(date)"))
            }
            if visible && chart.hasBridgedGaps {
                Text(tr("缺失时段按相邻估值连线", "Line connects available valuations across gaps"))
            } else if visible && count > 0 && count < 4 {
                if chart.intraday {
                    Text(tr("\(count) 笔估值", "\(count) \(count == 1 ? "sample" : "samples")"))
                } else {
                    Text(tr("此区间仅 \(count) 个估值日", "Only \(count) valuation \(count == 1 ? "day" : "days") in range"))
                }
            }
            Spacer(minLength: 0)
            if !chart.intraday && chart.series.hasTodaySamples {
                Button {
                    showTodayReturn()
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("查看今日分时", "View Today's Intraday"))
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func emptyReason(_ chart: PerformanceChartData, reading: PerformanceReading) -> String {
        if amountsHidden && chart.metric != .returnPct {
            return tr("金额已隐藏，可查看收益率", "Amounts hidden. Return (%) is available.")
        }
        if chart.intraday && !chart.series.hasTodaySamples {
            return tr("今日暂无分时估值", "No intraday valuations today")
        }
        if chart.series.lastPoint?.isCarryForward == true && chart.samples.allSatisfy({ $0.point.isCarryForward == true || $0.point.isPending }) {
            return tr("此区间仅有休市沿用估值", "This range only has carried valuations from market closures")
        }
        if navigation.selection.scope == .period && chart.metric != .totalAssetsCny,
           !chart.intraday, navigation.selection.interval != .all, chart.series.window == nil,
           !chart.series.points.isEmpty {
            return tr("此区间暂无收益数据", "No return data for this range")
        }
        if chart.metric != .totalAssetsCny && navigation.selection.scope != .account && reading.opening == nil &&
            chart.series.points.contains(where: { $0.closingAssetsCny != nil }) {
            return tr("缺少区间期初", "Opening valuation unavailable")
        }
        if reading.method == "zero_base" && chart.metric == .returnPct {
            return tr("本金为零，无法计算收益率", "Return rate unavailable with zero capital")
        }
        if reading.netFlow == nil && reading.opening != nil && chart.metric != .totalAssetsCny &&
            navigation.selection.scope != .account {
            return tr("区间净入金待确认", "Net inflow is unconfirmed")
        }
        if chart.series.points.allSatisfy({ $0.closingAssetsCny == nil }) {
            return tr("尚无估值", "No valuations yet")
        }
        return tr("此区间暂无数据", "No values for this range")
    }

    private func inspect(_ key: String?) {
        if navigation.cursor != key { navigation.cursor = key }
    }

    private func open(_ key: String?, in series: PerformanceSeries) {
        guard let key, let point = series.points.first(where: { $0.key == key }) else { return }
        if series.selection.interval != .today, series.hasTodaySamples, point.endDate == perf?.asOfDate {
            showTodayReturn()
        } else {
            detail = .point(key)
        }
    }

    private func showTodayReturn() {
        navigation.showTodayReturn()
        detail = nil
    }

    private func escape() {
        if detail != nil {
            detail = nil
        } else if navigation.cursor != nil {
            navigation.cursor = nil
        } else {
            navigation.returnToHistory()
        }
    }

    private func amount(_ value: Double?, signed: Bool = false) -> String {
        PortfolioPrivacy.display(PerfHelper.formatAmount(value, signed: signed), hidden: amountsHidden)
    }

    private func heroColor(_ value: Double?, metric: PerformanceMetric) -> Color {
        guard !(metric == .pnlCny && amountsHidden) else { return .secondary }
        // System green has limited contrast on light backgrounds; the sign still identifies direction.
        if let value, abs(value) >= 0.005, colorScheme == .light, (value > 0) != upIsRed { return .primary }
        return PerfHelper.valueColor(value, metric: metric, upIsRed: upIsRed)
    }

    private func displayDate(_ point: PerformancePoint, intraday: Bool) -> String {
        let day = PerfHelper.shortDay(point.endDate)
        return intraday ? day + (point.timeLabel.map { " " + $0 } ?? "") : day
    }

    private func displayStart(_ value: String, includeTime: Bool) -> String {
        let day = PerfHelper.shortDay(value)
        guard includeTime, let time = PerfHelper.timestamp(value) else { return day }
        return day + " " + PerfHelper.timeString(time)
    }

    private func status(_ reading: PerformanceReading) -> String? {
        guard let point = reading.point else { return nil }
        if point.isPending { return tr("估值待补", "Valuation Pending") }
        let estimated = reading.earningsEstimated || reading.estimated(navigation.selection.metric)
        if point.isCarryForward == true && !estimated { return tr("休市沿用", "Closed · Carried") }
        let time = point.inProgress == true ? point.timeLabel.map { tr("截至 ", "As of ") + $0 } : nil
        if estimated { return [tr("含估算", "Includes Estimates"), time].compactMap { $0 }.joined(separator: " · ") }
        return time
    }

    private func spoken(_ reading: PerformanceReading) -> String {
        let timestamp = reading.point.map { point in
            point.endDate + (navigation.selection.interval == .today ? point.timeLabel.map { " " + $0 } ?? "" : "")
        } ?? perf?.asOfDate ?? ""
        let pnl = tr("收益额 ", "Return in CNY ") + amount(reading.pnl, signed: true)
        let rate = tr("收益率 ", "Return rate ") + PerfHelper.formatPercent(reading.rate)
        return [timestamp, pnl, rate, status(reading) ?? ""].filter { !$0.isEmpty }.joined(separator: "，")
    }

    private func details(_ panel: Detail, series: PerformanceSeries) -> some View {
        let point: PerformancePoint?
        switch panel {
        case .options:
            point = series.points.first { $0.key == navigation.cursor } ?? series.lastPoint
        case .point(let key):
            point = series.points.first { $0.key == key }
        }
        let reading = series.reading(point)
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(panel.id == "options" ? tr("收益口径与估值说明", "Return Basis and Valuation") :
                            tr("估值明细", "Valuation Details"))
                        .font(.headline)
                    Spacer()
                    Button {
                        detail = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(tr("关闭明细", "Close Details"))
                }
                if case .options = panel {
                    Picker(tr("收益口径", "Return Basis"), selection: Binding(get: { navigation.selection.scope }, set: {
                        navigation.setScope($0)
                    })) {
                        Text(tr(series.selection.interval == .today ? "今日账户收益" : "区间收益",
                                series.selection.interval == .today ? "Today's Portfolio Return" : "Period Return")).tag(PerformanceScope.period)
                        Text(tr("建档以来", "Since Tracking")).tag(PerformanceScope.cumulative)
                        Text(tr("账户累计", "Account to Date")).tag(PerformanceScope.account)
                    }
                    .pickerStyle(.radioGroup)
                } else {
                    summary(reading, inspecting: true)
                }

                if let start = reading.startAt {
                    detailLine(tr("实际起点", "Effective Start"), displayStart(start, includeTime: true))
                }
                if let point {
                    let end = point.valuedAt.map { displayStart($0, includeTime: true) } ?? point.endDate
                    detailLine(tr("截至", "Through"), end)
                }
                detailLine(tr("时区", "Time Zone"), tr("北京时间 (UTC+8)", "Beijing Time (UTC+8)"))
                if let method = methodName(reading.method) { detailLine(tr("收益方法", "Return Method"), method) }
                if let source = sourceName(reading.openingSource) { detailLine(tr("期初来源", "Opening Source"), source) }
                if series.selection.scope == .account {
                    detailLine(tr("累计净投入", "Net Invested to Date"), amount(reading.netInvested))
                }
                if let point {
                    evidence(point, reading: reading)
                }
                if case .options = panel, let perf, !perf.weekly.isEmpty || !perf.monthly.isEmpty {
                    Divider()
                    NaturalPerformanceDetails(perf: perf, en: en, amountsHidden: amountsHidden,
                                              preferredDate: point?.endDate)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 360)
        .frame(maxHeight: 475)
        .fixedSize(horizontal: false, vertical: true)
        .onExitCommand { detail = nil }
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func evidence(_ point: PerformancePoint, reading: PerformanceReading) -> some View {
        if point.isCarryForward == true {
            Text(tr("休市沿用已确认的前次估值", "Previous valuation carried during market closure"))
        }
        if point.isPending {
            Text(tr("期末估值待补", "Closing valuation pending"))
        } else {
            if point.isValuationEstimated { Text(tr("期末资产使用估算", "Closing assets use an estimate")) }
            if reading.earningsEstimated {
                Text(tr("收益额或收益率依赖估算", "Return amount or rate depends on estimates"))
            }
        }
        ForEach(Array((point.evidenceNotes ?? []).enumerated()), id: \.offset) { _, note in
            Text(PerfHelper.redactEvidence(note, amountsHidden: amountsHidden, mask: PortfolioPrivacy.mask))
                .foregroundStyle(.secondary).font(.caption)
        }
    }

    private func methodName(_ method: String?) -> String? {
        switch method {
        case "twr": return tr("时间加权 (TWR)", "Time-Weighted Return (TWR)")
        case "dietz": return "Modified Dietz"
        case "zero_base": return tr("本金为零，收益率不可用", "Zero capital; rate unavailable")
        default: return navigation.selection.scope == .account ? tr("按累计净投入", "Return on net invested") : nil
        }
    }

    private func sourceName(_ source: String?) -> String? {
        switch source {
        case "midnight": return tr("北京时间零点重建", "Reconstructed at Beijing midnight")
        case "previous_snapshot": return tr("上一快照估算", "Estimated from previous snapshot")
        case "missing_midnight": return tr("缺少零点期初", "Midnight opening unavailable")
        case "origin": return tr("建档基准", "Tracking baseline")
        default: return nil
        }
    }
}

private struct NaturalPerformanceDetails: View {
    let perf: PortfolioPerformance
    let en: Bool
    let amountsHidden: Bool
    let preferredDate: String?
    @ViewState private var monthly = false
    @ViewState private var selected: String?

    private func tr(_ zh: String, _ english: String) -> String { en ? english : zh }
    private var periods: [PerformancePoint] { monthly ? perf.monthly : perf.weekly }
    private var current: PerformancePoint? {
        periods.first { $0.key == selected }
            ?? preferredDate.flatMap { day in periods.first { $0.startDate <= day && day <= $0.endDate } }
            ?? periods.last
    }

    var body: some View {
        DisclosureGroup(tr("自然周期明细", "Calendar Period Details")) {
            VStack(alignment: .leading, spacing: 5) {
                Picker(tr("周期", "Period"), selection: $monthly) {
                    Text(tr("自然周", "Calendar Week")).tag(false)
                    Text(tr("自然月", "Calendar Month")).tag(true)
                }
                .onChange(of: monthly) { _ in selected = nil }
                if let current {
                    Picker(tr("日期", "Dates"), selection: Binding(get: { current.key }, set: { selected = $0 })) {
                        ForEach(periods.reversed()) { period in Text(period.label).tag(period.key) }
                    }
                    row(current, heading: tr("本期", "Period Total"))
                        .fontWeight(.semibold)
                    ForEach((current.days ?? []).filter { !$0.isFuture }) { day in
                        row(day, heading: PerfHelper.shortDay(day.endDate))
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func row(_ point: PerformancePoint, heading: String) -> some View {
        HStack {
            Text(heading)
            if point.isPending {
                Text(tr("待补", "Pending")).foregroundStyle(.orange)
            } else if point.isCarryForward == true {
                Text(tr("休市沿用", "Carried")).foregroundStyle(.secondary)
            } else if point.isPeriodEstimated {
                Text(tr("含估算", "Est.")).foregroundStyle(.orange)
            }
            Spacer(minLength: 4)
            Text(PortfolioPrivacy.display(PerfHelper.formatAmount(point.periodPnlCny, signed: true), hidden: amountsHidden))
            Text(PerfHelper.formatPercent(point.periodReturnPct)).frame(minWidth: 46, alignment: .trailing)
        }
        .font(.caption.monospacedDigit())
        .accessibilityElement(children: .combine)
    }
}

private struct PerformanceCanvas: View {
    let data: PerformanceChartData
    let axis: PerformanceAxis
    let height: CGFloat
    let upIsRed: Bool
    let en: Bool
    let cursor: String?
    let onHover: (String?) -> Void
    let onClick: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private var weight: CGFloat { contrast == .increased ? 2.6 : 2 }
    private var includesZero: Bool { data.metric != .totalAssetsCny }

    var body: some View {
        GeometryReader { geometry in
            let labels = axis.ticks.map { axis.label($0, metric: data.metric) }
            let unit = axis.unit == 1 ? "" : (en ? "×10,000 CNY" : "万元")
            let width = ([unit] + labels).map(labelWidth).max() ?? 0
            let plot = CGRect(x: ceil(width) + 8, y: 0,
                              width: max(0, geometry.size.width - ceil(width) - 14), height: height)
            let layout = PerformanceChartLayout(data: data, plot: plot)
            Canvas { context, _ in
                guard plot.width > 12 else { return }
                drawGrid(context, layout: layout, labels: labels, unit: unit)
                drawEdges(context, layout: layout)
                drawMarkers(context, layout: layout)
                drawDates(context, layout: layout)
                drawCursor(context, layout: layout)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): onHover(layout.hit(location))
                case .ended: onHover(nil)
                }
            }
            .gesture(SpatialTapGesture().onEnded { event in
                if let key = layout.hit(event.location) { onClick(key) }
            })
        }
        .frame(height: height + 20)
    }

    private func labelWidth(_ label: String) -> CGFloat {
        (label as NSString).size(withAttributes: [.font: labelFont]).width
    }

    private func label(_ text: String, color: Color = .secondary) -> Text {
        Text(text).font(.system(size: 10).monospacedDigit()).foregroundColor(color)
    }

    private func tint(_ value: Double) -> Color {
        // The plot changes color at the actual zero crossing, before label rounding.
        let direction: Double = value == 0 ? 0 : (value > 0 ? 1 : -1)
        return PerfHelper.valueColor(direction, metric: data.metric, upIsRed: upIsRed)
    }

    private func drawGrid(_ ctx: GraphicsContext, layout: PerformanceChartLayout, labels: [String], unit: String) {
        let plot = layout.plot
        let dark = colorScheme == .dark
        for (tick, text) in zip(axis.ticks, labels) {
            let y = axis.y(tick, in: plot)
            let zero = includesZero && tick == 0
            let stroke = chartSegment(CGPoint(x: plot.minX, y: y), CGPoint(x: plot.maxX, y: y))
            let opacity = zero ? (dark ? 0.48 : 0.40) : (dark ? 0.16 : 0.12)
            ctx.stroke(stroke, with: .color(.primary.opacity(opacity)),
                       style: StrokeStyle(lineWidth: zero ? 1.25 : 0.75, dash: zero ? [5, 3] : []))
            ctx.draw(label(text), at: CGPoint(x: plot.minX - 8, y: y), anchor: .trailing)
        }
        if !unit.isEmpty {
            ctx.draw(label(unit), at: CGPoint(x: plot.minX - 8, y: plot.maxY + 10), anchor: .trailing)
        }
    }

    private struct StrokePiece {
        let a: CGPoint
        let b: CGPoint
        let sign: Double
    }

    private func drawEdges(_ ctx: GraphicsContext, layout: PerformanceChartLayout) {
        let plot = layout.plot
        let baseline = includesZero ? axis.y(0, in: plot) : plot.maxY
        let pieces = layout.edges.flatMap { edge in
            edge.pieces(includeZero: includesZero).map { piece in
                StrokePiece(a: CGPoint(x: piece.start.x, y: axis.y(piece.start.y, in: plot)),
                            b: CGPoint(x: piece.end.x, y: axis.y(piece.end.y, in: plot)),
                            sign: piece.sign)
            }
        }
        if includesZero {
            drawArea(ctx, pieces: pieces.filter { $0.sign > 0 }, baseline: baseline, color: tint(1))
            drawArea(ctx, pieces: pieces.filter { $0.sign < 0 }, baseline: baseline, color: tint(-1))
        } else {
            drawArea(ctx, pieces: pieces, baseline: baseline, color: .accentColor)
        }
        guard let first = pieces.first else { return }
        let style = StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)
        var color = tint(first.sign)
        var line = Path()
        line.move(to: first.a)
        for piece in pieces {
            let next = tint(piece.sign)
            if next != color {
                ctx.stroke(line, with: .color(color), style: style)
                line = Path()
                line.move(to: piece.a)
                color = next
            }
            line.addLine(to: piece.b)
        }
        ctx.stroke(line, with: .color(color), style: style)
    }

    private func drawArea(_ ctx: GraphicsContext, pieces: [StrokePiece], baseline: CGFloat, color: Color) {
        guard !pieces.isEmpty else { return }
        // Each band follows the distance to the baseline at both ends of every segment.
        // The color therefore fades by the same fraction on either side of a sloped line.
        let bands = 16
        for index in 0..<bands {
            let lower = CGFloat(index) / CGFloat(bands)
            let upper = CGFloat(index + 1) / CGFloat(bands)
            var path = Path()
            for edge in pieces {
                let a = edge.a.y - baseline
                let b = edge.b.y - baseline
                path.move(to: CGPoint(x: edge.a.x, y: baseline + a * lower))
                path.addLine(to: CGPoint(x: edge.b.x, y: baseline + b * lower))
                path.addLine(to: CGPoint(x: edge.b.x, y: baseline + b * upper))
                path.addLine(to: CGPoint(x: edge.a.x, y: baseline + a * upper))
                path.closeSubpath()
            }
            ctx.fill(path, with: .color(color.opacity(0.22 * Double(index) / Double(bands - 1))))
        }
    }

    private func drawMarkers(_ ctx: GraphicsContext, layout: PerformanceChartLayout) {
        let plot = layout.plot
        let lastValid = layout.slots.last { $0.sample.value != nil }?.key
        for (index, slot) in layout.slots.enumerated() {
            guard let value = slot.sample.value else {
                if slot.sample.point.isPending {
                    let mark = CGPoint(x: slot.x, y: plot.maxY - 5)
                    ctx.stroke(circle(mark, radius: 2), with: .color(.orange.opacity(0.65)), lineWidth: 1)
                }
                continue
            }
            // Closely spaced estimate markers would cover the line. Keep the
            // endpoint visible and reveal individual readings with the cursor.
            if slot.key != lastValid {
                if index > 0 && slot.x - layout.slots[index - 1].x < 12 { continue }
                if index + 1 < layout.slots.count && layout.slots[index + 1].x - slot.x < 12 { continue }
            }
            let p = CGPoint(x: slot.x, y: axis.y(value, in: plot))
            let tint = tint(value)
            if data.isProvisional(slot.sample) {
                ctx.fill(circle(p, radius: 7), with: .color(tint.opacity(0.16)))
                chartDot(ctx, p, radius: 4, tint)
            } else if slot.sample.estimated || slot.sample.point.isValuationEstimated {
                let radius: CGFloat = 4
                var diamond = Path()
                diamond.move(to: CGPoint(x: p.x, y: p.y - radius))
                diamond.addLine(to: CGPoint(x: p.x + radius, y: p.y))
                diamond.addLine(to: CGPoint(x: p.x, y: p.y + radius))
                diamond.addLine(to: CGPoint(x: p.x - radius, y: p.y))
                diamond.closeSubpath()
                ctx.stroke(diamond, with: .color(tint), lineWidth: weight)
            } else {
                let radius: CGFloat = layout.slots.count < 4 || slot.key == lastValid ? 4 : 1.75
                chartDot(ctx, p, radius: radius, tint)
            }
        }
    }

    private func circle(_ point: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                              width: radius * 2, height: radius * 2))
    }

    private func axisDate(_ slot: PerformanceChartLayout.Slot, seconds: Bool) -> String {
        guard data.intraday else { return PerfHelper.shortDay(slot.sample.point.endDate) }
        return seconds ? PerfHelper.clockString(slot.sample.time) : PerfHelper.timeString(slot.sample.time)
    }

    private func labelPosition(_ x: CGFloat, width: CGFloat, plot: CGRect) -> (x: CGFloat, anchor: UnitPoint) {
        if x - width / 2 < plot.minX { return (plot.minX, .leading) }
        if x + width / 2 > plot.maxX { return (plot.maxX, .trailing) }
        return (x, .center)
    }

    private func drawDates(_ ctx: GraphicsContext, layout: PerformanceChartLayout) {
        let plot = layout.plot
        let slots = layout.slots
        guard let first = slots.first, let last = slots.last else { return }
        let seconds = last.sample.time.timeIntervalSince(first.sample.time) < 600
        let indices: [Int]
        if slots.count >= 4 {
            let count = min(slots.count, max(2, min(6, Int(plot.width / 90))))
            indices = (0..<count).map { $0 * (slots.count - 1) / (count - 1) }
        } else {
            indices = Array(slots.indices)
        }
        let picked = slots.first { $0.key == cursor }
        var previousEnd = -CGFloat.infinity
        for index in indices {
            let slot = slots[index]
            let date = axisDate(slot, seconds: seconds)
            let width = labelWidth(date)
            let placement = labelPosition(slot.x, width: width, plot: plot)
            let left = placement.x - placement.anchor.x * width
            if let picked, abs(picked.x - slot.x) < 40 { continue }
            if left < previousEnd + 14 { continue }
            ctx.draw(label(date), at: CGPoint(x: placement.x, y: plot.maxY + 10), anchor: placement.anchor)
            previousEnd = left + width
        }
    }

    private func drawCursor(_ ctx: GraphicsContext, layout: PerformanceChartLayout) {
        guard let cursor, let slot = layout.slots.first(where: { $0.key == cursor }) else { return }
        let plot = layout.plot
        let start = CGPoint(x: slot.x, y: plot.minY)
        let end = CGPoint(x: slot.x, y: plot.maxY)
        ctx.stroke(chartSegment(start, end), with: .color(Color.primary.opacity(0.45)), lineWidth: 1)
        if let value = slot.sample.value {
            let point = CGPoint(x: slot.x, y: axis.y(value, in: plot))
            ctx.stroke(circle(point, radius: 6), with: .color(tint(value).opacity(0.45)), lineWidth: 2)
            chartDot(ctx, point, radius: 4, tint(value))
        }
        let date = axisDate(slot, seconds: true)
        let width = labelWidth(date) + 12
        let placement = labelPosition(slot.x, width: width, plot: plot)
        let x = placement.x - width * placement.anchor.x
        let box = CGRect(x: x, y: plot.maxY + 2, width: width, height: 16)
        ctx.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(Color(nsColor: .controlBackgroundColor)))
        ctx.stroke(Path(roundedRect: box, cornerRadius: 4), with: .color(Color.primary.opacity(0.25)), lineWidth: 1)
        ctx.draw(label(date, color: .primary), at: CGPoint(x: box.midX, y: box.midY))
    }
}
