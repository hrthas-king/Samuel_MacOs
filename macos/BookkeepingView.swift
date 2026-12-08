import AppKit
import Combine
import SwiftUI

@MainActor
struct BookkeepingView: View {
    @ObservedObject var feed: Feed
    @StateObject private var store: BookStore
    let hostWindow: () -> NSWindow?
    let openPortfolio: () -> Void
    @ViewState private var tab = "entries"
    @ViewState private var sheet: BookEditorRoute?
    @ViewState private var deletion: BookEntry?
    @ViewState private var deleteRevision: Int64 = 0
    @ViewState private var deletePortfolioRevision: Int64?
    @ViewState private var exported: URL?
    private let dayTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    init(feed: Feed, hostWindow: @escaping () -> NSWindow?, openPortfolio: @escaping () -> Void) {
        self.feed = feed; self.hostWindow = hostWindow
        self.openPortfolio = openPortfolio
        _store = StateObject(wrappedValue: BookStore(feed: feed))
    }
    private var en: Bool { feed.frame?.language == "en" }
    private func tr(_ zh: String, _ eng: String) -> String { en ? eng : zh }
    private func edit(_ kind: BookEditorKind, _ v: BookSnapshot) { sheet = BookEditorRoute(kind: kind, view: v) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(tr("记账", "Bookkeeping"), systemImage: "book.closed").font(.title2.bold())
                Spacer()
                if let v = store.snapshot {
                    Menu {
                        Button(tr("期初现金…", "Opening cash…")) { edit(.opening, v) }
                        Button(tr("月度预算…", "Monthly budget…")) { edit(.budget, v) }
                        Button(tr("管理分类…", "Manage categories…")) { edit(.categories, v) }
                    } label: { Label(tr("账本设置", "Ledger settings"), systemImage: "slider.horizontal.3") }.fixedSize()
                    Menu {
                        Button(tr("导出完整月份", "Export full month") + " · " + v.month) { export(v, annual: false) }
                        Button(tr("导出完整年度", "Export full year") + " · " + String(v.year)) { export(v, annual: true) }
                    } label: { Label(tr("导出 Excel", "Export Excel"), systemImage: "square.and.arrow.up") }.fixedSize().disabled(store.exporting || v.investmentIssue != nil)
                    Button { edit(.entry(nil), v) } label: { Label(tr("记一笔", "New entry"), systemImage: "plus") }
                        .buttonStyle(.borderedProminent).keyboardShortcut("n", modifiers: .command)
                }
            }.padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            if let error = store.message {
                HStack {
                    Image(systemName: "exclamationmark.circle"); Text(error).textSelection(.enabled)
                    Spacer(); Button(tr("重试", "Retry")) { retry() }
                    Button { store.message = nil } label: { Image(systemName: "xmark") }
                }.foregroundStyle(.orange).padding(8)
            }
            if let url = exported {
                HStack {
                    Text(tr("已导出", "Exported") + " · " + url.lastPathComponent)
                    Button(tr("在 Finder 中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Spacer(); Button { exported = nil } label: { Image(systemName: "xmark") }
                }.font(.caption).padding(8)
            }
            if let v = store.snapshot {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        monthNavigator(v)
                        summary(v)
                        if let issue = v.investmentIssue {
                            Label(tr("持仓数据待核对", "Portfolio data needs review") + " · " + issue,
                                  systemImage: "exclamationmark.circle")
                                .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                        }
                        budget(v)
                        Picker("", selection: $tab) {
                            Text(tr("每日流水", "Entries")).tag("entries")
                            Text(tr("月报", "Monthly")).tag("month")
                            Text(tr("年报", "Annual")).tag("year")
                        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 350)
                        if tab == "entries" { entries(v) }
                        else {
                            if tab == "year" { yearNavigator(v) }
                            BookkeepingReports(v: v, annual: tab == "year", en: en)
                        }
                    }.padding(18)
                }
            } else {
                VStack(spacing: 12) {
                    if !feed.failed && store.message == nil { ProgressView() }
                    Text(feed.failed ? tr("本地记账助手未连接", "Local helper disconnected") : tr("正在打开账本", "Opening ledger"))
                    Button(tr("重新连接", "Reconnect")) { retry() }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(item: $sheet) { route in BookkeepingSheet(store: store, route: route, en: en) }
        .preferredColorScheme(feed.frame?.preferredColorScheme)
        .alert(tr("删除这笔流水？", "Delete this entry?"), isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
               presenting: deletion) { row in
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(row.isInvestmentTransfer ? tr("撤销转入", "Undo transfer") : tr("删除", "Delete"), role: .destructive) {
                Task {
                    do {
                        try await store.change("delete", ["id": row.id], revision: deleteRevision,
                                               portfolioRevision: deletePortfolioRevision)
                    } catch { store.message = error.localizedDescription }
                }
            }
        } message: { row in
            let effect = row.isInvestmentTransfer
                ? tr("记账现金与对应持仓入金会一并撤销。", "This undoes both the household cash outflow and the portfolio deposit.")
                : (row.note.isEmpty ? tr("现金与预算将同步重算", "Cash and budget will update") : row.note)
            Text(row.date + " · " + BookFormat.money(row.amountFen) + "\n" + effect)
        }
        .task(id: store.selection) {
            do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            await store.refresh()
        }
        .onChange(of: feed.failed) { failed in
            if failed { store.message = tr("本地助手已停止，请重试。", "Local helper stopped. Retry to reconnect.") }
        }
        .onChange(of: feed.portfolio?.revision) { revision in
            if hostWindow()?.isVisible == true, store.snapshot?.portfolioRevision != revision, !store.saving {
                Task { await store.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let window = note.object as? NSWindow, window === hostWindow(), !store.saving { Task { await store.refresh() } }
        }
        .onReceive(dayTimer) { now in
            if hostWindow()?.isVisible == true, let v = store.snapshot, BookFormat.formatter(v.timeZone).string(from: now) != v.today {
                Task { await store.refresh() }
            }
        }
    }
    private func retry() { if feed.failed { feed.start() }; store.message = nil; Task { await store.refresh() } }
    private func summary(_ v: BookSnapshot) -> some View {
        let reconciled = v.investmentIssue == nil
        let cash = reconciled
            ? (v.cashFen == nil ? tr("待补录", "Not set") : BookFormat.money(v.cashFen))
            : tr("待核对", "Pending")
        return HStack {
            summaryCard(title: tr("记账总现金", "Ledger cash"), value: cash, valueColor: .primary,
                        subtitle: tr("截至今日", "As of today") + " · " + v.today,
                        highlighted: true, action: { edit(.opening, v) })
            summaryCard(title: tr("当月收入", "Monthly income"), value: BookFormat.money(v.monthly.incomeFen), valueColor: .teal, subtitle: v.month)
            summaryCard(title: tr("当月花销", "Monthly spending"), value: BookFormat.money(v.monthly.expenseFen), valueColor: .orange, subtitle: v.month)
            summaryCard(title: tr("当月投资转入", "Invested this month"), value: BookFormat.money(reconciled ? v.monthly.investment : nil),
                        valueColor: .purple, subtitle: tr("同步到持仓", "Synced to portfolio"))
            summaryCard(title: tr("当月净现金流", "Monthly net cash flow"), value: BookFormat.money(reconciled ? v.monthly.netFen : nil),
                        valueColor: .primary, subtitle: tr("现金流出 ", "Cash out ") + BookFormat.money(reconciled ? v.monthly.cashOut : nil))
        }
    }

    private func monthNavigator(_ v: BookSnapshot) -> some View {
        HStack {
            Label(tr("月份", "Month"), systemImage: "calendar").foregroundStyle(.secondary)
            Button { store.month(BookFormat.shift(v.month, by: -1)) } label: { Image(systemName: "chevron.left") }
            Text(v.month).font(.headline.monospacedDigit())
            Button { store.month(BookFormat.shift(v.month, by: 1)) } label: { Image(systemName: "chevron.right") }
            Button(tr("本月", "This month")) { store.month(String(v.today.prefix(7))) }
            Spacer()
        }
    }
    private func yearNavigator(_ v: BookSnapshot) -> some View {
        HStack {
            Text(tr("报表年份", "Report year")).foregroundStyle(.secondary)
            Button { store.selection.year = v.year - 1 } label: { Image(systemName: "chevron.left") }.disabled(v.year <= 1)
            Text(String(v.year)).font(.headline.monospacedDigit())
            Button { store.selection.year = v.year + 1 } label: { Image(systemName: "chevron.right") }.disabled(v.year >= 9999)
            Button(tr("今年", "This year")) { store.selection.year = Int(v.today.prefix(4)) ?? v.year }
        }
    }
    private func budget(_ v: BookSnapshot) -> some View {
        let b = v.budget
        let color: Color = ["over", "full"].contains(b.state) ? .red : (b.state == "warning" ? .orange : .accentColor)
        let states = ["unset": tr("未设置", "Not set"), "zero": tr("零预算", "Zero budget"), "warning": tr("接近上限（≥80%）", "Near limit (≥80%)"),
                      "full": tr("已用完 · 100%", "100% used"), "over": tr("已超预算", "Over budget")]
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(tr("月度支出预算", "Monthly spending budget")).font(.headline)
                if let state = states[b.state] { Text(state).font(.caption.bold()).foregroundStyle(color) }
                Spacer()
                if let ratio = b.ratio { Text(PortfolioFormat.percent(ratio * 100)).monospacedDigit() }
                Button { edit(.budget, v) } label: { Image(systemName: "pencil") }.help(tr("编辑本月预算", "Edit this month's budget"))
            }
            ProgressView(value: min(1, b.ratio ?? (b.state == "over" ? 1 : 0))).tint(color)
            HStack(spacing: 18) {
                Text(tr("预算 ", "Limit ") + BookFormat.money(b.limitFen))
                Text(tr("已用 ", "Used ") + BookFormat.money(b.usedFen))
                if let rest = b.remainingFen, rest < 0 { Text(tr("超支 ", "Over by ") + BookFormat.money(-rest)).foregroundStyle(color) }
                else { Text(tr("剩余 ", "Remaining ") + BookFormat.money(b.remainingFen)) }
            }.font(.caption.monospacedDigit())
        }.padding(12).background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }
    private func entries(_ v: BookSnapshot) -> some View {
        let groups = Dictionary(grouping: v.entries, by: \.date)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("", selection: Binding(get: { store.selection.type }, set: { store.selection.type = $0; store.selection.category = ""; store.selection.offset = 0 })) {
                    Text(tr("全部类型", "All types")).tag("")
                    Text(tr("收入", "Income")).tag("income")
                    Text(tr("花销", "Spending")).tag("expense")
                    Text(tr("投资转入", "Investment transfer")).tag(BookEntry.investmentTransferType)
                }.labelsHidden().frame(width: en ? 155 : 115)
                Picker("", selection: Binding(get: { store.selection.category }, set: { store.selection.category = $0; store.selection.offset = 0 })) {
                    Text(tr("全部分类", "All categories")).tag("")
                    ForEach(v.primaryCategories(type: store.selection.type.isEmpty ? nil : store.selection.type, includeArchived: true)) { root in
                        let children = v.secondaryCategories(parentId: root.id, includeArchived: true)
                        Text(root.label(en) + (children.isEmpty ? "" : tr("（全部）", " (all)")) + (root.archived ? tr("（归档）", " (archived)") : "")).tag(root.id)
                        ForEach(children) { sub in
                            Text("   └ " + sub.label(en) + (sub.archived ? tr("（归档）", " (archived)") : "")).tag(sub.id)
                        }
                    }
                }.labelsHidden().frame(width: 175).disabled(store.selection.type == BookEntry.investmentTransferType)
                TextField(tr("搜索备注、分类或持仓账户", "Search notes, categories or accounts"), text: Binding(get: { store.selection.search }, set: { store.selection.search = $0; store.selection.offset = 0 })).textFieldStyle(.roundedBorder)
                if store.selection.filtered {
                    Button(tr("清除", "Clear")) {
                        store.selection.type = ""; store.selection.category = ""; store.selection.search = ""; store.selection.offset = 0
                    }
                }
            }
            if v.count == 0 {
                Text(store.selection.filtered ? tr("没有匹配的流水", "No matching entries") : tr("本月暂无流水", "No entries this month"))
                    .foregroundStyle(.secondary).padding(.vertical, 16)
            }
            ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(day).font(.headline); Spacer()
                        if let sums = v.dayTotals[day] {
                            Text((store.selection.filtered ? tr("筛选小计", "Filtered subtotal") : tr("当日小计", "Day subtotal")) +
                                 "   " + tr("收 ", "In ") + BookFormat.money(sums.incomeFen) +
                                 "   " + tr("花销 ", "Spent ") + BookFormat.money(sums.expenseFen) +
                                 (sums.investment > 0 ? "   " + tr("投资 ", "Invested ") + BookFormat.money(sums.investment) : "") +
                                 "   " + tr("净 ", "Net ") + BookFormat.money(v.investmentIssue == nil ? sums.netFen : nil))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                    ForEach(groups[day] ?? []) { row in
                        HStack {
                            let income = row.type == "income"
                            let label = row.isInvestmentTransfer ? tr("投资转入", "Investment transfer")
                                : (income ? tr("收入", "Income") : tr("花销", "Spending"))
                            Text(label)
                                .foregroundStyle(row.isInvestmentTransfer ? Color.purple : (income ? Color.teal : Color.orange))
                                .frame(width: en ? 125 : 73, alignment: .leading)
                            Group {
                                if let account = row.portfolioAccount {
                                    Button(action: openPortfolio) {
                                        Label(account, systemImage: "arrow.up.right.square").lineLimit(1)
                                    }.buttonStyle(.borderless).help(tr("打开持仓", "Open portfolio"))
                                } else {
                                    Text(v.categoryPath(row.categoryId, en)).lineLimit(1).help(v.categoryPath(row.categoryId, en))
                                }
                            }.frame(width: 185, alignment: .leading)
                            Text(row.note).foregroundStyle(.secondary).lineLimit(2); Spacer()
                            Text((row.type == "income" ? "+" : "−") + BookFormat.money(row.amountFen)).monospacedDigit()
                            Button { edit(.entry(row), v) } label: { Image(systemName: "pencil") }.help(tr("编辑", "Edit"))
                            Button {
                                deleteRevision = v.revision
                                deletePortfolioRevision = v.portfolioRevision
                                deletion = row
                            } label: { Image(systemName: "trash") }
                            .help(row.isInvestmentTransfer ? tr("撤销转入", "Undo transfer") : tr("删除", "Delete"))
                        }.padding(.vertical, 3)
                        Divider()
                    }
                }
            }
            if v.count > v.pageSize {
                HStack {
                    Button(tr("上一页", "Previous")) { store.selection.offset = max(0, v.offset - v.pageSize) }.disabled(v.offset == 0)
                    Text("\(v.offset + 1)–\(v.offset + v.entries.count) / \(v.count)").font(.caption.monospacedDigit())
                    Button(tr("下一页", "Next")) { store.selection.offset = v.offset + v.pageSize }.disabled(v.offset + v.pageSize >= v.count)
                }
            }
        }
    }
    private func export(_ v: BookSnapshot, annual: Bool) {
        let period = annual ? String(v.year) : v.month
        store.exporting = true
        Task {
            defer { store.exporting = false }
            do {
                var request: [String: Any] = ["expectedRevision": v.revision, "scope": annual ? "year" : "month",
                                               "period": period, "query": store.selection.payload]
                request["expectedPortfolioRevision"] = v.portfolioRevision
                let r = try await feed.bookkeepingCall("pin_export", request)
                guard let token = r.token else { throw CocoaError(.coderReadCorrupt) }
                guard let url = await chooseWorkbookDestination(title: tr("导出记账 Excel", "Export bookkeeping workbook"),
                        suggestedName: "Samuel_记账_\(period).xlsx", window: hostWindow()) else {
                    _ = try? await feed.bookkeepingCall("discard_export", ["token": token]); return
                }
                _ = try await feed.bookkeepingCall("write_export", ["token": token, "path": url.path])
                exported = url
            } catch { store.message = error.localizedDescription }
        }
    }
}
