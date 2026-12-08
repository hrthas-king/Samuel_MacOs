import SwiftUI

enum BookEditorKind {
    case entry(BookEntry?), opening, budget, categories
}
struct BookEditorRoute: Identifiable {
    let id = UUID()
    let kind: BookEditorKind
    let view: BookSnapshot
}

@MainActor
struct BookkeepingSheet: View {
    @ObservedObject var store: BookStore
    let route: BookEditorRoute
    let en: Bool
    @Environment(\.dismiss) private var dismiss
    @ViewState private var amount: String
    @ViewState private var date: Date
    @ViewState private var type: String
    @ViewState private var primaryCategory: String
    @ViewState private var category: String
    @ViewState private var note: String
    @ViewState private var portfolioAccount: String
    @ViewState private var shiftedOpeningAmount = ""
    @ViewState private var categoryName = ""
    @ViewState private var newParentId = ""
    @ViewState private var renaming: String?
    @ViewState private var error: String?
    @ViewState private var revision: Int64
    @ViewState private var portfolioRevision: Int64?
    @ViewState private var newID = UUID().uuidString
    @FocusState private var focusAmount: Bool

    init(store: BookStore, route: BookEditorRoute, en: Bool) {
        self.store = store; self.route = route; self.en = en
        let v = route.view
        var input: Int64?, day = v.today, kind = "expense", cat = "", rootCat = "", memo = ""
        var account = v.portfolioAccounts?.first ?? ""
        switch route.kind {
        case .entry(let row):
            if let row {
                input = row.amountFen; day = row.date; kind = row.type; cat = row.categoryId; memo = row.note
                rootCat = v.rootCategoryId(for: row.categoryId)
                account = row.portfolioAccount ?? account
            }
        case .budget: input = v.budget.limitFen
        case .opening:
            input = v.opening.amountFen
            day = v.opening.date.isEmpty ? (v.days.first(where: { $0.totals != nil })?.date ?? v.today) : v.opening.date
        case .categories: break
        }
        if rootCat.isEmpty {
            rootCat = v.primaryCategories(type: kind).first?.id ?? ""
        }
        if cat.isEmpty {
            cat = v.secondaryCategories(parentId: rootCat).first?.id ?? rootCat
        }
        _amount = ViewState(initialValue: BookFormat.input(input))
        _type = ViewState(initialValue: kind)
        _primaryCategory = ViewState(initialValue: rootCat)
        _category = ViewState(initialValue: cat)
        _note = ViewState(initialValue: memo)
        _portfolioAccount = ViewState(initialValue: account)
        _revision = ViewState(initialValue: v.revision)
        _portfolioRevision = ViewState(initialValue: v.portfolioRevision)
        _date = ViewState(initialValue: BookFormat.formatter(v.timeZone).date(from: day) ?? Date())
    }
    private func tr(_ zh: String, _ eng: String) -> String { en ? eng : zh }
    private var snapshot: BookSnapshot { store.snapshot ?? route.view }
    private var selectedDay: String { BookFormat.formatter(route.view.timeZone).string(from: date) }
    private var needsOpeningShift: Bool {
        if case .entry = route.kind, snapshot.opening.amountFen != nil, !snapshot.opening.date.isEmpty {
            return selectedDay < snapshot.opening.date
        }
        return false
    }
    private var isInvestment: Bool { type == BookEntry.investmentTransferType }
    private var editingInvestment: Bool {
        guard case .entry(let row) = route.kind else { return false }
        return row?.isInvestmentTransfer == true
    }
    private var allowsInvestment: Bool {
        guard case .entry(let row) = route.kind else { return false }
        return row == nil || editingInvestment
    }
    private var title: String {
        switch route.kind {
        case .entry(let e): return e == nil ? tr("记一笔", "New entry") : tr("编辑流水", "Edit entry")
        case .opening: return tr("期初现金", "Opening cash")
        case .budget: return tr("月度支出预算", "Monthly spending budget") + " · " + route.view.month
        case .categories: return tr("管理分类", "Manage categories")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            switch route.kind {
            case .entry(let row):
                typePicker
                amountField
                dateField
                if needsOpeningShift && isInvestment {
                    Text(tr("这笔投资转入早于期初日期。请先在账本设置中前移期初。",
                            "This transfer precedes the opening date. Update opening cash in Ledger settings first."))
                        .font(.caption).foregroundStyle(.orange)
                } else if needsOpeningShift {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("所选日期早于当前期初（\(snapshot.opening.date)）。保存此流水须同时将期初基准日前移至 \(selectedDay)，并确认该日首笔流水前的余额：",
                                "Selected date precedes the confirmed opening (\(snapshot.opening.date)). Confirm the cash balance before this entry to shift opening back to \(selectedDay):"))
                            .font(.caption).foregroundStyle(.orange)
                        HStack {
                            Text(tr("前移期初余额（元）", "Shifted opening (CNY)")).font(.callout)
                            TextField("0.00", text: $shiftedOpeningAmount).textFieldStyle(.roundedBorder).monospacedDigit()
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                if isInvestment {
                    investmentFields
                } else {
                    entryCategories(row)
                }
                TextField(tr("备注（可选）", "Note (optional)"), text: $note).textFieldStyle(.roundedBorder)
            case .opening:
                Text(tr("填写基准日第一笔流水发生前的人民币余额。留空表示待补录，填 0 表示余额为零。",
                        "Enter the balance before the first entry on this date. Leave blank if unknown, or enter 0 for zero cash."))
                    .font(.callout).foregroundStyle(.secondary)
                dateField; amountField
            case .budget:
                amountField
                Text(tr("只对本月生效。留空取消预算，填 0 设置零预算。", "Applies to this month. Leave blank to clear the budget, or enter 0 for a zero budget."))
                    .font(.callout).foregroundStyle(.secondary)
                Button(tr("复制上月额度并保存", "Copy previous month's limit and save")) {
                    submit("copy_budget", ["month": route.view.month])
                }.disabled(!route.view.hasPreviousBudget || store.saving)
            case .categories:
                categoryManager
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(tr("关闭", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                if case .categories = route.kind {} else {
                    Button(tr("保存", "Save"), action: save).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }.disabled(store.saving)
        }
        .padding(22).frame(width: 470)
        .environment(\.timeZone, TimeZone(identifier: route.view.timeZone) ?? .current)
        .onAppear { if case .entry = route.kind { focusAmount = true } }
    }
    @ViewBuilder
    private func entryCategories(_ row: BookEntry?) -> some View {
        let rootOptions = entryPrimaryOptions(row: row)
        Picker(tr("一级分类", "Category"), selection: Binding(
            get: { primaryCategory },
            set: { newRoot in
                primaryCategory = newRoot
                if let row, snapshot.rootCategoryId(for: row.categoryId) == newRoot {
                    category = row.categoryId
                } else {
                    category = snapshot.secondaryCategories(parentId: newRoot).first?.id ?? newRoot
                }
            }
        )) {
            ForEach(rootOptions) { c in
                Text(c.label(en) + (c.archived ? tr("（归档）", " (archived)") : "")).tag(c.id)
            }
        }
        let subOptions = entrySecondaryOptions(parentId: primaryCategory, row: row)
        Picker(tr("二级分类", "Subcategory"), selection: $category) {
            ForEach(subOptions) { sub in
                Text(sub.label(en) + (sub.archived ? tr("（归档）", " (archived)") : "")).tag(sub.id)
            }
            Text(tr("不细分（仅一级）", "Direct (primary only)")).tag(primaryCategory)
        }
    }

    private var investmentFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let accounts = snapshot.portfolioAccounts, !accounts.isEmpty {
                Picker(tr("转入持仓账户", "Portfolio account"), selection: $portfolioAccount) {
                    ForEach(accounts, id: \.self) { Text($0).tag($0) }
                }
                Text(tr("从记账现金转到该账户的人民币余额，并增加累计净投入。消费和预算单独统计。",
                        "Moves ledger cash into this account as a CNY deposit and increases net invested capital. Spending and budgets are tracked separately."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(tr("持仓账本暂不可用", "Portfolio ledger unavailable")).font(.callout).foregroundStyle(.orange)
            }
        }
    }

    private var amountField: some View {
        HStack {
            Text(tr("金额（元）", "Amount (CNY)"))
            TextField("0.00", text: $amount).textFieldStyle(.roundedBorder).monospacedDigit().focused($focusAmount)
        }
    }
    private var dateField: some View {
        DatePicker(tr("日期", "Date"), selection: $date, in: ...Date(), displayedComponents: .date)
    }
    private var typePicker: some View {
        Picker(tr("类型", "Type"), selection: $type) {
            Text(tr("支出", "Expense")).tag("expense")
            Text(tr("收入", "Income")).tag("income")
            if allowsInvestment {
                Text(tr("投资转入", "Investment transfer")).tag(BookEntry.investmentTransferType)
            }
        }.pickerStyle(.segmented)
        .disabled(editingInvestment)
        .onChange(of: type) { value in
            let nextRoot = snapshot.primaryCategories(type: value).first?.id ?? ""
            primaryCategory = nextRoot
            category = snapshot.secondaryCategories(parentId: nextRoot).first?.id ?? nextRoot
            newParentId = ""; renaming = nil; categoryName = ""
        }
    }
    private func entryPrimaryOptions(row: BookEntry?) -> [BookCategory] {
        let editRoot = row.map { snapshot.rootCategoryId(for: $0.categoryId) }
        return snapshot.primaryCategories(type: type, includeArchived: true).filter { !$0.archived || $0.id == editRoot }
    }
    private func entrySecondaryOptions(parentId: String, row: BookEntry?) -> [BookCategory] {
        snapshot.secondaryCategories(parentId: parentId, includeArchived: true).filter { !$0.archived || $0.id == row?.categoryId }
    }
    private var categoryManager: some View {
        VStack(alignment: .leading, spacing: 10) {
            typePicker
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(snapshot.primaryCategories(type: type, includeArchived: true)) { root in
                        HStack {
                            Text(root.label(en)).fontWeight(.semibold)
                            Spacer()
                            if root.archived {
                                Text(tr("已归档", "Archived")).font(.caption).foregroundStyle(.secondary)
                            } else if !root.builtIn {
                                Button(tr("改名", "Rename")) { renaming = root.id; categoryName = root.name }
                                Button(tr("归档", "Archive")) { submit("archive_category", ["id": root.id], keepOpen: true) }
                            }
                        }
                        .padding(.top, 3)
                        ForEach(snapshot.secondaryCategories(parentId: root.id, includeArchived: true)) { sub in
                            HStack {
                                Text("└ " + sub.label(en)).font(.callout)
                                Spacer()
                                if sub.archived {
                                    Text(tr("已归档", "Archived")).font(.caption).foregroundStyle(.secondary)
                                } else if !sub.builtIn {
                                    Button(tr("改名", "Rename")) { renaming = sub.id; categoryName = sub.name }
                                    Button(tr("归档", "Archive")) { submit("archive_category", ["id": sub.id], keepOpen: true) }
                                }
                            }
                            .padding(.leading, 14)
                        }
                    }
                }.padding(4)
            }.frame(maxHeight: 230)
            if renaming == nil {
                Picker(tr("归属层级", "Level"), selection: $newParentId) {
                    Text(tr("作为新的一级分类", "New primary category")).tag("")
                    ForEach(snapshot.primaryCategories(type: type, includeArchived: false)) { root in
                        Text(tr("添加到「\(root.label(en))」下（二级）", "Subcategory of \(root.label(en))")).tag(root.id)
                    }
                }
            }
            HStack {
                TextField(renaming == nil ? tr("分类名称", "Category name") : tr("新分类名称", "New name"), text: $categoryName).textFieldStyle(.roundedBorder)
                if renaming != nil {
                    Button(tr("取消", "Cancel")) { renaming = nil; categoryName = "" }
                }
                Button(renaming == nil ? tr("新增", "Add") : tr("保存名称", "Save name")) {
                    var payload: [String: Any] = ["id": renaming ?? newID, "type": type, "name": categoryName]
                    if renaming == nil && !newParentId.isEmpty {
                        payload["parentId"] = newParentId
                    }
                    submit(renaming == nil ? "add_category" : "rename_category", payload, keepOpen: true)
                }.disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.disabled(store.saving)
    }
    private func save() {
        let day = BookFormat.formatter(route.view.timeZone).string(from: date)
        let text = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        switch route.kind {
        case .entry(let row):
            guard let fen = BookFormat.parse(text), fen > 0 else { invalidAmount(); return }
            if isInvestment {
                guard snapshot.portfolioAccounts?.contains(portfolioAccount) == true else {
                    error = tr("请选择可用的持仓账户。", "Select an available portfolio account.")
                    return
                }
                guard !needsOpeningShift else {
                    error = tr("请先在账本设置中前移期初日期。", "Update the opening date in Ledger settings first.")
                    return
                }
            } else if category.isEmpty {
                error = tr("请选择一个分类。", "Select a category.")
                return
            }
            var fields: [String: Any] = ["id": row?.id ?? newID, "type": type, "date": day,
                                         "amountFen": fen, "categoryId": isInvestment ? "" : category, "note": note]
            if isInvestment { fields["portfolioAccount"] = portfolioAccount }
            if needsOpeningShift {
                let openText = shiftedOpeningAmount.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !openText.isEmpty, let openFen = BookFormat.parse(openText, signed: true) else {
                    error = tr("请输入前移基准日后的期初现金余额（允许 0 或负数，最多两位小数）。",
                               "Enter the confirmed opening cash balance (0 or negative allowed, up to 2 decimal places).")
                    return
                }
                fields["openingDate"] = day
                fields["openingAmountFen"] = openFen
            }
            submit(row == nil ? "add" : "edit", fields)
        case .opening, .budget:
            var fields: [String: Any] = ["date": day, "month": route.view.month]
            let opening: Bool
            if case .opening = route.kind { opening = true } else { opening = false }
            if !text.isEmpty {
                guard let fen = BookFormat.parse(text, signed: opening) else { invalidAmount(); return }
                fields["amountFen"] = fen
            }
            submit(opening ? "opening" : "budget", fields)
        case .categories: break
        }
    }
    private func invalidAmount() { error = tr("请输入有效人民币金额，最多两位小数。", "Enter a valid CNY amount with up to two decimal places.") }
    private func submit(_ action: String, _ fields: [String: Any], keepOpen: Bool = false) {
        error = nil
        Task {
            do {
                try await store.change(action, fields, revision: revision, portfolioRevision: portfolioRevision)
                if keepOpen {
                    revision = snapshot.revision
                    portfolioRevision = snapshot.portfolioRevision
                    categoryName = ""; renaming = nil; newID = UUID().uuidString
                } else {
                    if action == "add", let d = fields["date"] as? String { store.month(String(d.prefix(7))) }
                    dismiss()
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
