import AppKit
import ApplicationServices
import CoreGraphics

/// Banking, payments, tax, passwords and sign-in pages are never recorded: no address, no title, no site name.
enum Privacy {
    static let pattern = try! NSRegularExpression(pattern: #"(bank|netbanking|onlinesbi|hdfc|icici|axis ?bank|kotak|idfc|indusind|canara|cboi|sbi ?card|onecard|wise\.com|transferwise|revolut|paypal|payu|razorpay|xpay|stripe\.com|paytm|phonepe|\bupi\b|\bneft\b|\brtgs\b|\bimps\b|credit ?card|debit ?card|statement|net ?worth|zerodha|groww|upstox|smallcase|mutual ?fund|\bsip\b|folio|camsonline|kfintech|mfcentral|nsdl|cdsl|demat|epfo|epfindia|\bppf\b|income ?tax|incometax|efiling|\bitr\b|26as|form ?16|\bgst\b|\btds\b|cibil|experian|crypto|binance|coinbase|wazirx|coindcx|salary|payslip|\bloan|\bemi\b|balance|invoice|insurance|mortgage|do not share|password|passcode|passkey|\botp\b|one.time code|2fa|two.factor|authenticator|verification|verify|sign ?in|sign-in|signin|log ?in|login|logon|sign ?up|signup|\bsso\b|oauth|accounts\.google|myaccount\.google|\biam\.|identity\.|\bauth|security|recovery|reset|aadhaa?r|\bpan ?card|passport|1password|bitwarden|lastpass|dashlane|keychain|wallet|payment|billing|checkout|remittance)"#, options: [.caseInsensitive])

    static func isPrivate(_ parts: String?...) -> Bool {
        let s = parts.compactMap { $0 }.joined(separator: " ")
        return pattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Only these address parts are kept: search terms and video ids. Everything else after ? and # is dropped,
    /// so sign-in tokens and one-time codes are never saved.
    static let keepParams: Set<String> = ["q", "query", "search_query", "v", "list", "k", "search", "term", "keyword", "keywords"]

    static func clean(_ url: String) -> String {
        let noHash = String(url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        let bare = String(noHash.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        guard var c = URLComponents(string: noHash) else { return bare }
        let kept = (c.queryItems ?? []).filter { keepParams.contains($0.name.lowercased()) && !($0.value ?? "").isEmpty }
        c.queryItems = kept.isEmpty ? nil : kept
        return c.string ?? bare
    }
}

/// Browsers the app can ask for the open address and title.
enum MacBrowsers {
    enum Kind { case chromium, safari, titleOnly }
    struct Info { let name: String; let kind: Kind }
    static let all: [String: Info] = [
        "com.google.Chrome": Info(name: "Google Chrome", kind: .chromium),
        "com.google.Chrome.beta": Info(name: "Chrome Beta", kind: .chromium),
        "com.google.Chrome.canary": Info(name: "Chrome Canary", kind: .chromium),
        "org.chromium.Chromium": Info(name: "Chromium", kind: .chromium),
        "com.brave.Browser": Info(name: "Brave", kind: .chromium),
        "com.microsoft.edgemac": Info(name: "Edge", kind: .chromium),
        "company.thebrowser.Browser": Info(name: "Arc", kind: .chromium),
        "company.thebrowser.dia": Info(name: "Dia", kind: .chromium),
        "com.vivaldi.Vivaldi": Info(name: "Vivaldi", kind: .chromium),
        "com.operasoftware.Opera": Info(name: "Opera", kind: .chromium),
        "ai.perplexity.comet": Info(name: "Comet", kind: .chromium),
        "com.apple.Safari": Info(name: "Safari", kind: .safari),
        "com.apple.SafariTechnologyPreview": Info(name: "Safari Preview", kind: .safari),
        "org.mozilla.firefox": Info(name: "Firefox", kind: .titleOnly),
        "app.zen-browser.zen": Info(name: "Zen", kind: .titleOnly),
    ]

    static func domain(of url: String) -> String? {
        guard let host = URL(string: url)?.host?.lowercased(), host.contains(".") else { return nil }
        var h = host
        for p in ["www.", "m.", "mobile."] where h.hasPrefix(p) { h.removeFirst(p.count); break }
        return h
    }

    private static var scripts: [String: NSAppleScript] = [:]

    private static func run(_ key: String, _ src: String) -> String? {
        let script: NSAppleScript
        if let s = scripts[key] { script = s } else {
            guard let s = NSAppleScript(source: src) else { return nil }
            scripts[key] = s
            script = s
        }
        var err: NSDictionary?
        let out = script.executeAndReturnError(&err)
        if err != nil { return nil }
        return out.stringValue
    }

    /// Returns (url, tab title) for the front window, or nil if the browser has no window or refused.
    static func current(bundleId: String) -> (String, String?)? {
        guard let info = all[bundleId], info.kind != .titleOnly else { return nil }
        let tab = info.kind == .safari ? "current tab" : "active tab"
        let name = info.kind == .safari ? "name" : "title"
        let src = """
        tell application id "\(bundleId)"
          if (count of windows) is 0 then return ""
          return (URL of \(tab) of front window) & linefeed & (\(name) of \(tab) of front window)
        end tell
        """
        guard let text = run("url|" + bundleId, src), !text.isEmpty else { return nil }
        let parts = text.components(separatedBy: "\n")
        let url = parts[0].trimmingCharacters(in: .whitespaces)
        if url.isEmpty || url == "missing value" { return nil }
        let title = parts.count > 1 ? parts[1] : nil
        return (url, title)
    }

    /// How many tabs are open across all windows of this browser.
    static func tabCount(bundleId: String) -> Int? {
        guard let info = all[bundleId], info.kind != .titleOnly else { return nil }
        let src = """
        tell application id "\(bundleId)"
          set n to 0
          repeat with w in windows
            set n to n + (count of tabs of w)
          end repeat
          return n as text
        end tell
        """
        guard let t = run("tabs|" + bundleId, src) else { return nil }
        return Int(t.trimmingCharacters(in: .whitespaces))
    }
}

/// Watches the front app every 2 seconds. Every app, website and page gets its own line.
/// No idle cutoff: time counts whenever the screen is on and unlocked. Idle time is kept separately.
final class Tracker: NSObject {
    static let shared = Tracker()

    private(set) var current: Session?
    private var timer: Timer?
    private var lastTick = Date()
    private var lastSave = Date.distantPast
    private var lastTabs = Date.distantPast
    private var locked = false
    private var asleep = false
    private var pendingKey: String?
    private var lastUnlock = Date.distantPast
    var onChange: (() -> Void)?

    func start() {
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(lockedNow), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dn.addObserver(self, selector: #selector(unlockedNow), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        dn.addObserver(self, selector: #selector(lockedNow), name: NSNotification.Name("com.apple.screensaver.didstart"), object: nil)
        dn.addObserver(self, selector: #selector(unlockedNow), name: NSNotification.Name("com.apple.screensaver.didstop"), object: nil)
        let wc = NSWorkspace.shared.notificationCenter
        wc.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(wakeNow), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wc.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.willSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(wakeNow), name: NSWorkspace.didWakeNotification, object: nil)
        wc.addObserver(self, selector: #selector(lockedNow), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wc.addObserver(self, selector: #selector(unlockedNow), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        wc.addObserver(self, selector: #selector(appSwitched), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        wc.addObserver(self, selector: #selector(appLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    /// Counts each time he comes back to the Mac: an unlock, or a wake when no password is asked.
    private func recordUnlock() {
        let now = Date()
        guard now.timeIntervalSince(lastUnlock) > 15 else { return }
        lastUnlock = now
        Store.shared.addEvent("unlock", "Mac")
    }

    @objc private func lockedNow() { locked = true; close(at: Date()) }
    @objc private func unlockedNow() {
        if locked { recordUnlock() }
        locked = false
        lastTick = Date()
    }
    @objc private func sleepNow() { asleep = true; close(at: Date()) }
    @objc private func wakeNow() {
        let wasAsleep = asleep
        asleep = false
        lastTick = Date()
        if wasAsleep && !locked { recordUnlock() }
    }
    @objc private func appSwitched() { DispatchQueue.main.async { self.tick() } }

    @objc private func appLaunched(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        guard app.activationPolicy == .regular else { return }
        let name = app.localizedName ?? app.bundleIdentifier ?? "App"
        if Privacy.isPrivate(app.bundleIdentifier, name) { return }
        Store.shared.addEvent("launch", name)
    }

    func close(at end: Date) {
        guard var c = current else { return }
        c.end = max(c.start, end)
        if c.seconds >= 1 { Store.shared.save(c) }
        current = nil
        pendingKey = nil
    }

    /// Saves the open line so the dashboard sees it before it ends.
    func flush() {
        guard var c = current else { return }
        c.end = Date()
        current = c
        if c.seconds >= 1 { Store.shared.save(c) }
    }

    private func windowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var win: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &win) == .success, let w = win else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        guard let t = (title as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return String(t.prefix(300))
    }

    private static func key(_ url: String?, _ title: String?) -> String { (url ?? "") + "\u{1}" + (title ?? "") }

    private func tick() {
        let now = Date()
        let gap = now.timeIntervalSince(lastTick)
        // A long gap means the Mac was asleep or the lid was shut: end the line where it stopped.
        if gap > 20 { close(at: lastTick) }
        lastTick = now
        if locked || asleep {
            close(at: now)
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        var bid = app.bundleIdentifier ?? (app.localizedName ?? "unknown")
        if bid == "com.apple.loginwindow" || bid == "com.apple.ScreenSaver.Engine" {
            close(at: now)
            return
        }
        var name = app.localizedName ?? bid
        var title = windowTitle(pid: app.processIdentifier)
        var browser: String?
        var url: String?
        var domain: String?
        if let info = MacBrowsers.all[bid] {
            browser = info.name
            if let found = MacBrowsers.current(bundleId: bid) {
                let (u, t) = found
                url = String(Privacy.clean(u).prefix(600))
                domain = MacBrowsers.domain(of: u)
                if let t, !t.isEmpty { title = String(t.prefix(300)) }
            }
            if now.timeIntervalSince(lastTabs) >= 60, let n = MacBrowsers.tabCount(bundleId: bid) {
                lastTabs = now
                Store.shared.addEvent("tabs", info.name, Double(n))
            }
        }
        if bid == Bundle.main.bundleIdentifier { title = "Time Log" }
        if Privacy.isPrivate(domain, title, url) {
            domain = browser != nil ? "private" : nil
            url = nil
            title = "Private"
        }
        if Privacy.isPrivate(bid, name) { bid = "private"; name = "Private"; title = "Private" }

        let idleSecs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let step = min(max(gap, 0), 3)
        let key = Tracker.key(url, title)

        if var c = current {
            let sameDay = Calendar.current.isDate(c.start, inSameDayAs: now)
            if !sameDay {
                let midnight = Calendar.current.startOfDay(for: now)
                close(at: midnight)
                begin(bid, name, browser, domain, url, title, midnight)
            } else if c.appId != bid || c.domain != domain {
                close(at: now)
                begin(bid, name, browser, domain, url, title, now)
            } else if key != Tracker.key(c.url, c.title) {
                if c.seconds < 4 {
                    // The page was still loading: keep the line and take the settled address and title.
                    c.url = url; c.title = title; c.end = now
                    if idleSecs >= 60 { c.idle += step }
                    current = c
                    pendingKey = nil
                } else if pendingKey == key {
                    // A new page, video, document or chat that held for 2 checks: give it its own line.
                    close(at: now)
                    begin(bid, name, browser, domain, url, title, now)
                } else {
                    pendingKey = key
                    c.end = now
                    if idleSecs >= 60 { c.idle += step }
                    current = c
                }
            } else {
                c.end = now
                if idleSecs >= 60 { c.idle += step }
                current = c
                pendingKey = nil
            }
        } else {
            begin(bid, name, browser, domain, url, title, now)
        }
        if now.timeIntervalSince(lastSave) >= 30 {
            lastSave = now
            flush()
        }
        onChange?()
    }

    private func begin(_ bid: String, _ name: String, _ browser: String?, _ domain: String?, _ url: String?, _ title: String?, _ at: Date) {
        let uid = "\(bid)|\(Int(at.timeIntervalSince1970 * 1000))"
        current = Session(uid: uid, appId: bid, appName: name, browser: browser, domain: domain, url: url, title: title,
                          start: at, end: at, idle: 0)
        pendingKey = nil
    }

    func todaySessions() -> [Session] {
        let start = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        var list = Store.shared.sessions(from: start, to: Date().timeIntervalSince1970 + 60)
        if var c = current {
            c.end = Date()
            list.removeAll { $0.uid == c.uid }
            list.append(c)
        }
        // A line that started before midnight only counts from midnight.
        return list.map { s in
            var t = s
            if t.start.timeIntervalSince1970 < start { t.start = Date(timeIntervalSince1970: start) }
            return t
        }
    }
}
