import Foundation
import SwiftUI

struct BookEnvelope: Decodable { let bookkeepingReply: BookReply }
struct BookReply: Decodable {
    let reqId: String, ok: Bool
    let error: String?, token: String?, view: BookSnapshot?
}
struct BookOpening: Decodable { let date: String, amountFen: Int64? }
struct BookCategory: Decodable, Identifiable {
    let id, type, name: String
    let english, parentId: String?
    let builtIn, archived: Bool
    var isPrimary: Bool { parentId == nil || parentId?.isEmpty == true }
    func label(_ en: Bool) -> String { en ? (english ?? name) : name }
}
struct BookEntry: Decodable, Identifiable {
    let id, type, date, categoryId, note: String
    let amountFen: Int64
    let portfolioAccount: String?
    static let investmentTransferType = "investment_transfer"
    var isInvestmentTransfer: Bool { type == Self.investmentTransferType }
}
struct BookTotals: Decodable {
    let incomeFen, expenseFen, netFen: Int64
    let investmentFen: Int64?
    var investment: Int64 { investmentFen ?? 0 }
    var cashOut: Int64 { expenseFen + investment }
}
struct BookBudget: Decodable {
    let usedFen: Int64
    let limitFen, remainingFen: Int64?
    let ratio: Double?
    let state: String
}
struct BookPoint: Decodable, Identifiable {
    let date: String, totals: BookTotals?, cashFen: Int64?
    var id: String { date }
}
struct BookShare: Decodable, Identifiable {
    let categoryId: String, amountFen: Int64, ratio: Double
    var id: String { categoryId }
}
struct BookSubcategorySummary: Decodable, Identifiable {
    let categoryId: String, amountFen: Int64, ratio: Double
    var id: String { categoryId }
}
struct BookCategorySummary: Decodable, Identifiable {
    let categoryId: String, amountFen: Int64, ratio: Double
    let subcategories: [BookSubcategorySummary]?
    var id: String { categoryId }
}
struct BookSnapshot: Decodable {
    let revision: Int64, today: String, timeZone: String, month: String, year: Int
    let opening: BookOpening, cashFen: Int64?, monthly: BookTotals, annual: BookTotals, yearCashFen: Int64?
    let categories: [BookCategory], budget: BookBudget, hasPreviousBudget: Bool
    let entries: [BookEntry], dayTotals: [String: BookTotals], count: Int, offset: Int, pageSize: Int
    let days, months: [BookPoint], shares: [BookShare]
    let expenseBreakdown, incomeBreakdown, annualExpenseBreakdown, annualIncomeBreakdown: [BookCategorySummary]?
    let portfolioRevision: Int64?
    let portfolioAccounts: [String]?
    let investmentIssue: String?
    func category(_ id: String, _ en: Bool) -> String {
        categories.first(where: { $0.id == id })?.label(en) ?? id
    }
    func rootCategoryId(for id: String) -> String {
        guard let c = categories.first(where: { $0.id == id }), let pid = c.parentId, !pid.isEmpty else { return id }
        return pid
    }
    func primaryCategories(type: String? = nil, includeArchived: Bool = false) -> [BookCategory] {
        categories.filter { c in
            c.isPrimary && (type == nil || c.type == type) && (includeArchived || !c.archived)
        }
    }
    func secondaryCategories(parentId: String, includeArchived: Bool = false) -> [BookCategory] {
        categories.filter { c in
            c.parentId == parentId && (includeArchived || !c.archived)
        }
    }
    func categoryPath(_ id: String, _ en: Bool) -> String {
        guard let c = categories.first(where: { $0.id == id }) else { return id }
        if let pid = c.parentId, !pid.isEmpty, let parent = categories.first(where: { $0.id == pid }) {
            return parent.label(en) + " / " + c.label(en)
        }
        return c.label(en)
    }
}
struct BookSelection: Equatable {
    var month = "", year = 0, type = "", category = "", search = "", offset = 0
    var filtered: Bool { !type.isEmpty || !category.isEmpty || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var payload: [String: Any] {
        ["timeZone": TimeZone.current.identifier, "month": month, "year": year, "type": type,
         "categoryId": category, "search": search, "offset": offset]
    }
}
enum BookFormat {
    static func money(_ value: Int64?) -> String {
        guard let value else { return "—" }
        if value < 0 {
            return "−¥" + PortfolioFormat.amount(Double(-value) / 100)
        }
        return "¥" + PortfolioFormat.amount(Double(value) / 100)
    }
    static func input(_ value: Int64?) -> String {
        guard let value else { return "" }
        let n = abs(value)
        return (value < 0 ? "-" : "") + String(n / 100) + "." + String(format: "%02d", Int(n % 100))
    }
    static func parse(_ input: String, signed: Bool = false) -> Int64? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let negative = signed && text.hasPrefix("-")
        if negative { text.removeFirst() }
        let parts = text.components(separatedBy: ".")
        guard (1...2).contains(parts.count), !parts[0].isEmpty,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy({ (48...57).contains($0) }) }),
              parts.count == 1 || parts[1].count <= 2,
              let whole = Int64(parts[0]), whole <= 9_999_999_999_999 else { return nil }
        let fraction = parts.count == 2 ? Int64(parts[1].padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0 : 0
        let amount = whole * 100 + fraction
        return negative ? -amount : amount
    }
    static func formatter(_ zone: String, pattern: String = "yyyy-MM-dd") -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: zone) ?? .current
        f.dateFormat = pattern
        return f
    }
    static func shift(_ month: String, by offset: Int) -> String {
        let f = formatter("UTC", pattern: "yyyy-MM")
        guard let d = f.date(from: month), let result = f.calendarUTC.date(byAdding: .month, value: offset, to: d) else { return month }
        return f.string(from: result)
    }
}
private extension DateFormatter {
    var calendarUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }
}

@MainActor
final class BookStore: ObservableObject {
    @Published var selection = BookSelection()
    @Published private(set) var snapshot: BookSnapshot?
    @Published var message: String?
    @Published private(set) var saving = false
    @Published var exporting = false
    let feed: Feed
    private var requestNumber = 0
    init(feed: Feed) { self.feed = feed }

    func refresh() async {
        let current = selection
        requestNumber += 1
        let number = requestNumber
        do {
            let reply = try await feed.bookkeepingCall("query", ["query": current.payload])
            if !Task.isCancelled, number == requestNumber, current == selection, let view = reply.view { accept(view) }
        } catch {
            if !Task.isCancelled && number == requestNumber && current == selection { message = error.localizedDescription }
        }
    }
    private func accept(_ view: BookSnapshot) {
        // A late query must not replace a successfully saved revision.
        if let old = snapshot {
            if old.revision > view.revision { return }
            if old.revision == view.revision, let previous = old.portfolioRevision, let received = view.portfolioRevision,
               previous > received { return }
        }
        snapshot = view
    }
    func change(_ action: String, _ fields: [String: Any], revision: Int64, portfolioRevision: Int64? = nil) async throws {
        guard !saving else { throw CancellationError() }
        saving = true
        defer { saving = false }
        let current = selection
        var data = fields
        data["expectedRevision"] = revision
        data["expectedPortfolioRevision"] = portfolioRevision
        data["query"] = current.payload
        do {
            let rep = try await feed.bookkeepingCall(action, data)
            if current == selection, let view = rep.view {
                requestNumber += 1
                accept(view)
            } else {
                await refresh()
            }
            message = nil
        } catch {
            await refresh()
            throw error
        }
    }
    func month(_ value: String) {
        selection.month = value
        selection.offset = 0
    }
}
