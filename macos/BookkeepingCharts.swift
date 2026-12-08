import SwiftUI

struct BookSeries: Identifiable {
    let name: String, color: Color, value: (BookPoint) -> Int64?
    var id: String { name }
}

struct BookLineChart: View {
    let title: String, points: [BookPoint], series: [BookSeries], en: Bool
    var includeZero = true
    @ViewState private var hover: Int?
    @ViewState private var pinned: Int?
    private let left: CGFloat = 80, right: CGFloat = 12, top: CGFloat = 10, bottom: CGFloat = 22
    private var selected: Int? { (pinned ?? hover).flatMap { points.indices.contains($0) ? $0 : nil } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline); Spacer()
                ForEach(series) { item in
                    HStack(spacing: 4) { Circle().fill(item.color).frame(width: 7, height: 7); Text(item.name) }
                }.font(.caption)
            }
            GeometryReader { geo in
                Canvas { ctx, size in draw(ctx, size) }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase { case .active(let p): hover = nearest(p.x, geo.size.width); case .ended: hover = nil }
                    }
                    .gesture(DragGesture(minimumDistance: 0).onEnded { gesture in
                        let index = nearest(gesture.location.x, geo.size.width)
                        pinned = pinned == index ? nil : index
                    })
            }.frame(height: 145)
            HStack(spacing: 12) {
                if let i = selected {
                    Text(points[i].date)
                    ForEach(series) { line in Text(line.name + " " + BookFormat.money(line.value(points[i]))).foregroundStyle(line.color) }
                } else { Text(en ? "Hover or click a date to inspect" : "悬停或点击查看当日或当月金额") }
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(height: 16)
        }
        .padding(12).background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .onChange(of: points.first?.date) { _ in pinned = nil; hover = nil }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
    private func nearest(_ px: CGFloat, _ width: CGFloat) -> Int? {
        BookChartAxis.nearest(px: px, width: width, count: points.count, left: left, right: right)
    }
    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let values = series.flatMap { s in points.compactMap(s.value).map(Double.init) }
        let w = size.width - left - right, h = size.height - top - bottom
        guard w > 0, h > 0, !points.isEmpty else { return }
        guard let axis = BookChartAxis(values: values, count: points.count, includeZero: includeZero, left: left, right: right, top: top, bottom: bottom) else {
            ctx.draw(Text(en ? "No data for this period" : "本期间暂无数据").font(.callout).foregroundColor(.secondary),
                     at: CGPoint(x: size.width / 2, y: size.height / 2)); return
        }
        func x(_ i: Int) -> CGFloat { axis.x(i, width: size.width) }
        func y(_ v: Double) -> CGFloat { axis.y(v, height: size.height) }
        for value in [axis.high, (axis.high + axis.low) / 2, axis.low] {
            let yy = y(value)
            ctx.stroke(chartSegment(CGPoint(x: left, y: yy), CGPoint(x: size.width - right, y: yy)),
                       with: .color(.secondary.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            ctx.draw(Text(BookFormat.money(Int64(value.rounded()))).font(.caption2).foregroundColor(.secondary),
                     at: CGPoint(x: left - 6, y: yy), anchor: .trailing)
        }
        if axis.low < 0 && axis.high > 0 {
            ctx.stroke(chartSegment(CGPoint(x: left, y: y(0)), CGPoint(x: size.width - right, y: y(0))),
                       with: .color(.secondary.opacity(0.65)), lineWidth: 1)
        }
        for i in BookChartAxis.xTickIndices(count: points.count) {
            ctx.draw(Text(String(points[i].date.suffix(2))).font(.caption2).foregroundColor(.secondary),
                     at: CGPoint(x: x(i), y: size.height - 7))
        }
        for s in series {
            var path = Path(), previous = false
            for (i, point) in points.enumerated() {
                guard let v = s.value(point) else { previous = false; continue }
                let p = CGPoint(x: x(i), y: y(Double(v)))
                if previous { path.addLine(to: p) } else { path.move(to: p) }
                chartDot(ctx, p, radius: selected == i ? 4 : 1.8, s.color)
                previous = true
            }
            ctx.stroke(path, with: .color(s.color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        if let i = selected {
            ctx.stroke(chartSegment(CGPoint(x: x(i), y: top), CGPoint(x: x(i), y: top + h)),
                       with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}

struct BookkeepingReports: View {
    let v: BookSnapshot, annual: Bool, en: Bool
    private func tr(_ zh: String, _ eng: String) -> String { en ? eng : zh }
    private var income: BookSeries { BookSeries(name: tr("收入", "Income"), color: .teal, value: { $0.totals?.incomeFen }) }
    private var expense: BookSeries { BookSeries(name: tr("花销", "Spending"), color: .orange, value: { $0.totals?.expenseFen }) }
    private var investment: BookSeries { BookSeries(name: tr("投资转入", "Investment transfer"), color: .purple, value: { $0.totals?.investment }) }
    private var net: BookSeries { BookSeries(name: tr("净现金流", "Net cash flow"), color: .indigo, value: { $0.totals?.netFen }) }
    private var cashFlowSeries: [BookSeries] {
        var series = [income, expense]
        if v.investmentIssue == nil {
            if (annual ? v.annual : v.monthly).investment > 0 { series.append(investment) }
            if annual { series.append(net) }
        }
        return series
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if annual {
                HStack {
                    annualCard(tr("年度总收入", "Annual income"), v.annual.incomeFen)
                    annualCard(tr("年度花销", "Annual spending"), v.annual.expenseFen)
                    annualCard(tr("年度投资转入", "Annual investment"), v.investmentIssue == nil ? v.annual.investment : nil)
                    annualCard(tr("年度净现金流", "Annual cash flow"), v.investmentIssue == nil ? v.annual.netFen : nil)
                    annualCard(tr("期末现金", "Closing cash"), v.yearCashFen)
                }
                BookLineChart(title: tr("每月现金流", "Monthly cash flow"), points: v.months,
                              series: cashFlowSeries, en: en)
                BookLineChart(title: tr("总现金走势 · 月末余额", "Cash balance at month end"), points: v.months,
                              series: [BookSeries(name: tr("现金", "Cash"), color: .accentColor, value: { $0.cashFen })],
                              en: en, includeZero: false)
                breakdownCard(title: tr("年度支出明细（一级 / 二级）", "Annual spending breakdown"), groups: v.annualExpenseBreakdown ?? [], tint: .orange, emptyText: tr("本年暂无支出", "No spending this year"))
                breakdownCard(title: tr("年度收入明细（一级 / 二级）", "Annual income breakdown"), groups: v.annualIncomeBreakdown ?? [], tint: .teal, emptyText: tr("本年暂无收入", "No income this year"))
            } else {
                BookLineChart(title: tr("每日现金流", "Daily cash flow"), points: v.days, series: cashFlowSeries, en: en)
                breakdownCard(title: tr("支出分类明细（一级 / 二级）", "Spending by category"), groups: monthlyExpenseGroups, tint: .orange, emptyText: tr("本月暂无支出", "No spending this month"))
                breakdownCard(title: tr("收入分类明细（一级 / 二级）", "Income by category"), groups: v.incomeBreakdown ?? [], tint: .teal, emptyText: tr("本月暂无收入", "No income this month"))
            }
        }
    }
    private var monthlyExpenseGroups: [BookCategorySummary] {
        if let groups = v.expenseBreakdown { return groups }
        return v.shares.map { BookCategorySummary(categoryId: $0.categoryId, amountFen: $0.amountFen, ratio: $0.ratio, subcategories: nil) }
    }
    private func breakdownCard(title: String, groups: [BookCategorySummary], tint: Color, emptyText: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if groups.isEmpty {
                Text(emptyText).foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(v.category(group.categoryId, en)).fontWeight(.medium).frame(width: 130, alignment: .leading).lineLimit(1)
                        ProgressView(value: min(1, max(0, group.ratio))).tint(tint)
                        Text(PortfolioFormat.percent(group.ratio * 100)).frame(width: 72, alignment: .trailing)
                        Text(BookFormat.money(group.amountFen)).frame(width: 125, alignment: .trailing)
                    }.font(.callout.monospacedDigit())
                    if let subs = group.subcategories, !subs.isEmpty {
                        ForEach(subs) { sub in
                            HStack {
                                let name = sub.categoryId == group.categoryId ? tr("不细分（直接记入）", "Direct (unsubcategorized)") : v.category(sub.categoryId, en)
                                Text("└ " + name).foregroundStyle(.secondary).frame(width: 130, alignment: .leading).lineLimit(1)
                                ProgressView(value: min(1, max(0, sub.ratio))).tint(tint.opacity(0.6)).scaleEffect(x: 1, y: 0.72)
                                Text(PortfolioFormat.percent(sub.ratio * 100)).foregroundStyle(.secondary).frame(width: 72, alignment: .trailing)
                                Text(BookFormat.money(sub.amountFen)).foregroundStyle(.secondary).frame(width: 125, alignment: .trailing)
                            }.font(.caption.monospacedDigit()).padding(.leading, 14)
                        }
                    }
                }
            }
        }.padding(12).background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }
    private func annualCard(_ label: String, _ amount: Int64?) -> some View {
        summaryCard(title: label, value: BookFormat.money(amount), valueColor: .primary,
                    subtitle: String(v.year) == String(v.today.prefix(4)) ? tr("截至今日", "Through today") : String(v.year))
    }
}
