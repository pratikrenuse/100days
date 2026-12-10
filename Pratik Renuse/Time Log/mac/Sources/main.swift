import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private var timers: [Timer] = []
    /// Only a logout, restart or shutdown may close the app. Cmd+Q and Quit requests are refused.
    private var systemIsShuttingDown = false

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = " 0m"
        let img = NSImage(systemSymbolName: "clock", accessibilityDescription: "Time Log")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            self?.systemIsShuttingDown = true
            Tracker.shared.close(at: Date())
        }
        Store.shared.prune(before: Date().addingTimeInterval(-365 * 86400))
        Tracker.shared.start()
        every(30) { self.updateTitle() }
        updateTitle()

        if !SetupWindow.shared.allGood && !UserDefaults.standard.bool(forKey: "setup_seen") {
            UserDefaults.standard.set(true, forKey: "setup_seen")
            SetupWindow.shared.show()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if systemIsShuttingDown { return .terminateNow }
        return .terminateCancel
    }

    func applicationWillTerminate(_ n: Notification) {
        Tracker.shared.close(at: Date())
    }

    private func every(_ seconds: TimeInterval, _ block: @escaping () -> Void) {
        let t = Timer(timeInterval: seconds, repeats: true) { _ in block() }
        RunLoop.main.add(t, forMode: .common)
        timers.append(t)
    }

    static func fmt(_ sec: Double) -> String {
        let m = Int((sec / 60).rounded())
        if m < 60 { return "\(m)m" }
        return "\(m / 60)h \(String(format: "%02d", m % 60))m"
    }

    private func updateTitle() {
        let total = Tracker.shared.todaySessions().reduce(0) { $0 + $1.seconds }
        item.button?.title = " " + AppDelegate.fmt(total)
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let today = Tracker.shared.todaySessions().sorted { $0.start < $1.start }
        let total = today.reduce(0) { $0 + $1.seconds }
        let idle = today.reduce(0) { $0 + min($1.idle, $1.seconds) }
        let dayStart = Calendar.current.startOfDay(for: Date())

        menu.addItem(info("Today \(AppDelegate.fmt(total))", bold: true))
        menu.addItem(row("Active", "\(AppDelegate.fmt(total - idle)), idle \(AppDelegate.fmt(idle))"))

        // Switches: each time the front app or website changes.
        var switches = 0
        var last: String?
        for s in today {
            let k = s.domain ?? s.appName
            if let l = last, l != k { switches += 1 }
            last = k
        }
        let unlocks = Store.shared.count("unlock", since: dayStart)
        menu.addItem(row("Unlocked", "\(unlocks) times"))
        menu.addItem(row("Switches", "\(switches)"))

        if let c = Tracker.shared.current {
            menu.addItem(row("Right now", "\(c.domain ?? c.appName), \(AppDelegate.fmt(Date().timeIntervalSince(c.start)))"))
        }

        var by: [String: Double] = [:]
        for s in today { by[s.domain ?? s.appName, default: 0] += s.seconds }
        let top = by.sorted { $0.value > $1.value }.filter { $0.value >= 60 }.prefix(8)
        if !top.isEmpty {
            menu.addItem(.separator())
            menu.addItem(info("Top today", bold: true))
            for (name, sec) in top { menu.addItem(row(name, AppDelegate.fmt(sec))) }
        }

        if !AXIsProcessTrusted() {
            menu.addItem(.separator())
            menu.addItem(action("Fix: Accessibility is off, so titles are missing", #selector(openSetup), key: ""))
        }
        menu.addItem(.separator())
        menu.addItem(action("Open dashboard", #selector(openDashboard), key: "d"))
        menu.addItem(action("Setup", #selector(openSetup), key: ""))
        menu.addItem(info("Kept on this Mac only"))
    }

    /// A menu line with the label on the left and the value lined up on the right.
    private func row(_ left: String, _ right: String) -> NSMenuItem {
        let p = NSMutableParagraphStyle()
        p.tabStops = [NSTextTab(textAlignment: .left, location: 150)]
        let s = NSAttributedString(string: "\(left)\t\(right)", attributes: [
            .paragraphStyle: p,
            .font: NSFont.menuFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
        ])
        let m = NSMenuItem(title: "\(left) \(right)", action: nil, keyEquivalent: "")
        m.attributedTitle = s
        m.isEnabled = true
        return m
    }

    private func info(_ s: String, bold: Bool = false) -> NSMenuItem {
        let m = NSMenuItem(title: s, action: nil, keyEquivalent: "")
        m.isEnabled = true
        if bold { m.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]) }
        return m
    }

    private func action(_ s: String, _ sel: Selector, key: String) -> NSMenuItem {
        let m = NSMenuItem(title: s, action: sel, keyEquivalent: key)
        m.target = self
        return m
    }

    @objc private func openDashboard() { DashboardWindow.shared.show() }
    @objc private func openSetup() { SetupWindow.shared.show() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
