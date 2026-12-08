import AppKit
import Darwin
import SwiftUI

enum SamuelVersion {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Samuel Finance"
    static let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    static let display = "\(name) v\(number)"
}

@MainActor
final class SamuelDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let feed = Feed()
    private let sentinel = SentinelStore()
    private let portfolioAI = PortfolioAIStore()
    private var portfolioWindow: NSWindow?
    private var bookkeepingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        button.title = "\(SamuelVersion.name) …"
        button.toolTip = SamuelVersion.display
        button.setAccessibilityLabel(SamuelVersion.name)
        button.target = self
        button.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self
        feed.onFrame = { [weak self] state in
            self?.applyTheme(state.effectiveTheme)
            self?.showStatus(state)
            self?.updatePortfolioTitle(state)
            self?.bookkeepingWindow?.title = state.tr("记账", "Bookkeeping") + " · " + SamuelVersion.display
            if self?.portfolioWindow?.isVisible == true && state.portfolio == nil {
                self?.feed.setPortfolioVisible(true)
            }
        }
        feed.start()
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = item.button else { return }
        let work = button.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let size = CGSize(width: min(560, (work?.width ?? 620) - 28),
                          height: min(592, (work?.height ?? 655) - 38))
        let panel = Panel(feed: feed, sentinel: sentinel, size: size,
                          close: { [weak self] in self?.popover.performClose(nil) },
                          openPortfolio: { [weak self] in self?.openPortfolioWindow() },
                          openBookkeeping: { [weak self] in self?.openBookkeepingWindow() },
                          quit: { NSApp.terminate(nil) })
        popover.contentSize = size
        popover.contentViewController = NSHostingController(rootView: panel)
        if let state = feed.frame {
            applyTheme(state.effectiveTheme)
        }
        feed.setVisible(true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func openPortfolioWindow() {
        popover.performClose(nil)
        if portfolioWindow == nil {
            let screen = NSScreen.main?.visibleFrame
            let w = min(1220, (screen?.width ?? 1280) - 60)
            let h = min(760, (screen?.height ?? 860) - 70)
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.minSize = NSSize(width: 860, height: 560)
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.appearance = NSApp.appearance
            win.title = (feed.frame?.tr("我的持仓", "My Portfolio") ?? "我的持仓") + " · " + SamuelVersion.display
            win.contentViewController = NSHostingController(rootView: PortfolioView(
                feed: feed, aiStore: portfolioAI, hostWindow: { [weak win] in win },
                openBookkeeping: { [weak self] in self?.openBookkeepingWindow() }
            ))
            win.setContentSize(NSSize(width: w, height: h))
            win.center()
            portfolioWindow = win
        }
        if let win = portfolioWindow {
            updatePortfolioTitle(feed.frame)
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
        }
        feed.setPortfolioVisible(true)
    }

    func openBookkeepingWindow() {
        popover.performClose(nil)
        if bookkeepingWindow == nil {
            let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 840)
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(1080, screen.width - 60), height: min(740, screen.height - 70)),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            win.minSize = NSSize(width: 820, height: 540)
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.appearance = NSApp.appearance
            win.title = (feed.frame?.tr("记账", "Bookkeeping") ?? "记账") + " · " + SamuelVersion.display
            win.contentViewController = NSHostingController(rootView: BookkeepingView(
                feed: feed, hostWindow: { [weak win] in win },
                openPortfolio: { [weak self] in self?.openPortfolioWindow() }
            ))
            win.center()
            bookkeepingWindow = win
        }
        NSApp.activate(ignoringOtherApps: true)
        bookkeepingWindow?.makeKeyAndOrderFront(nil)
    }

    private func updatePortfolioTitle(_ state: Frame?) {
        guard let win = portfolioWindow, let state else { return }
        let wanted = state.tr("我的持仓", "My Portfolio") + " · " + SamuelVersion.display
        if win.title != wanted { win.title = wanted }
    }

    private func applyTheme(_ theme: String) {
        let appearance: NSAppearance?
        switch theme {
        case "light":
            appearance = NSAppearance(named: .aqua)
        case "dark":
            appearance = NSAppearance(named: .darkAqua)
        default:
            appearance = nil
        }
        if NSApp.appearance?.name != appearance?.name {
            NSApp.appearance = appearance
        }
        popover.appearance = appearance
        portfolioWindow?.appearance = appearance
        bookkeepingWindow?.appearance = appearance
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === portfolioWindow {
            feed.setPortfolioVisible(false)
            portfolioWindow = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        feed.setVisible(false)
        popover.contentViewController = nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        portfolioAI.shutdown()
        sentinel.shutdown()
        feed.stop()
        NSStatusBar.system.removeStatusItem(item)
    }

    private func showStatus(_ state: Frame) {
        guard let button = item.button else { return }
        let title = NSMutableAttributedString(string: "")
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .medium)
        func append(_ text: String, _ color: NSColor = .labelColor) {
            title.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        }
        let status: NSColor
        switch state.status {
        case "online": status = .systemGreen
        case "degraded": status = .systemOrange
        case "offline": status = .systemRed
        default: status = .secondaryLabelColor
        }
        append("● ", status)
        append(state.country)
        if state.showNet {
            append(" ↑" + state.up, .systemGreen)
            append(" ↓" + state.down, .systemRed)
        }
        if state.latency != "--" { append(" " + state.latency, .secondaryLabelColor) }
        for quote in state.quotes {
            append("  │  ", .secondaryLabelColor)
            let name = quote.ticker.hasPrefix("SSE:") || quote.ticker.hasPrefix("SZSE:") ? quote.name : quote.ticker
            append(name + " ")
            if let move = quote.percent, abs(move) >= 0.005 {
                append(percentText(move), (move > 0) == state.upIsRed ? .systemRed : .systemGreen)
            } else {
                append(percentText(quote.percent), .secondaryLabelColor)
            }
        }
        if state.quotes.isEmpty { append("  " + state.tr("等待排名", "Ranking…"), .secondaryLabelColor) }
        button.attributedTitle = title
        button.toolTip = SamuelVersion.display + " · " + state.tr("点击打开分时详情", "Click for intraday details")
        button.setAccessibilityValue(title.string)
    }
}

@main
@MainActor
enum SamuelApp {
    static func main() {
        if CommandLine.arguments.contains("--version") {
            print("\(SamuelVersion.name) \(SamuelVersion.number)")
            return
        }
        if CommandLine.arguments.contains("--check-feed") {
            guard let line = readLine(), let data = line.data(using: .utf8),
                  let state = try? JSONDecoder().decode(Frame.self, from: data),
                  state.groups.contains(where: { $0.id == state.group }) else { exit(1) }
            return
        }
        if CommandLine.arguments.contains("--check-bookkeeping") {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            guard let envelope = try? JSONDecoder().decode(BookEnvelope.self, from: data),
                  let view = envelope.bookkeepingReply.view,
                  view.months.count == 12,
                  (28...31).contains(view.days.count) else { exit(1) }
            return
        }
        if CommandLine.arguments.contains("--check-portfolio") {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            if let envelope = try? JSONDecoder().decode(PortfolioReplyEnvelope.self, from: data),
               envelope.portfolioReply.snapshot != nil {
                return
            }
            if let frame = try? JSONDecoder().decode(Frame.self, from: data),
               frame.portfolio != nil {
                return
            }
            exit(1)
        }
        if CommandLine.arguments.contains("--check-sentinel") {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            guard (try? SentinelReport.decode(data)) != nil else { exit(1) }
            return
        }
        if CommandLine.arguments.contains("--check-portfolio-ai") {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            guard (try? PortfolioAIResult.decode(data)) != nil else { exit(1) }
            return
        }
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = SamuelDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
