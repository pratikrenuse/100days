import AppKit
import ApplicationServices
import WebKit

enum Theme {
    static let bg = NSColor(red: 0xF6 / 255, green: 0xF2 / 255, blue: 0xF1 / 255, alpha: 1)
    static let surface = NSColor(red: 0xEE / 255, green: 0xE8 / 255, blue: 0xE4 / 255, alpha: 1)
    static let ink = NSColor(red: 0x1A / 255, green: 0x15 / 255, blue: 0x12 / 255, alpha: 1)
    static let ink2 = NSColor(red: 0x38 / 255, green: 0x30 / 255, blue: 0x2A / 255, alpha: 1)
    static let ink4 = NSColor(red: 0x78 / 255, green: 0x6E / 255, blue: 0x66 / 255, alpha: 1)
    static let ok = NSColor(red: 0x3C / 255, green: 0x7A / 255, blue: 0x4A / 255, alpha: 1)

    static func label(_ s: String, size: CGFloat, color: NSColor, serif: Bool = false) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s)
        t.isEditable = false
        t.isBordered = false
        t.drawsBackground = false
        t.textColor = color
        if serif, let f = NSFont(name: "Georgia", size: size) { t.font = f } else { t.font = NSFont.systemFont(ofSize: size) }
        return t
    }

    static func button(_ title: String, target: AnyObject, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = ink.cgColor
        b.attributedTitle = NSAttributedString(string: title.uppercased(), attributes: [
            .foregroundColor: bg, .kern: 1.6, .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        ])
        return b
    }
}

/// The dashboard: a local page inside the app. It asks the app for data through a message handler,
/// so nothing is fetched from the internet.
final class DashboardWindow: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = DashboardWindow()
    private var window: NSWindow?
    private var web: WKWebView?

    func show() {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            web?.evaluateJavaScript("window.TL && TL.reload && TL.reload()", completionHandler: nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 860), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Time Log"
        w.backgroundColor = Theme.bg
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 820, height: 560)
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "tl")
        config.websiteDataStore = .nonPersistent()
        let v = WKWebView(frame: w.contentView!.bounds, configuration: config)
        v.autoresizingMask = [.width, .height]
        v.navigationDelegate = self
        v.setValue(false, forKey: "drawsBackground")
        w.contentView?.addSubview(v)
        if let path = Bundle.main.path(forResource: "dashboard", ofType: "html"), let html = try? String(contentsOfFile: path, encoding: .utf8) {
            v.loadHTMLString(html, baseURL: nil)
        } else {
            v.loadHTMLString("<p style='font-family:sans-serif;padding:24px'>The dashboard file is missing from the app. Run the installer again.</p>", baseURL: nil)
        }
        w.center()
        w.setFrameAutosaveName("TimeLogDashboard")
        window = w
        web = v
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "load":
            let from = (body["from"] as? NSNumber)?.doubleValue ?? Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
            let to = (body["to"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
            let req = (body["req"] as? NSNumber)?.intValue ?? 0
            Tracker.shared.flush()
            let current = Tracker.shared.current
            DispatchQueue.global(qos: .userInitiated).async {
                let json = Store.shared.json(from: from, to: to, current: current)
                DispatchQueue.main.async {
                    self.web?.evaluateJavaScript("TL.receive(\(json), \(req))", completionHandler: nil)
                }
            }
        case "save":
            let name = body["name"] as? String ?? "time-log.csv"
            let text = body["text"] as? String ?? ""
            let p = NSSavePanel()
            p.nameFieldStringValue = name
            p.canCreateDirectories = true
            if p.runModal() == .OK, let url = p.url {
                try? text.write(to: url, atomically: true, encoding: .utf8)
            }
        case "open":
            if let s = body["url"] as? String, let u = URL(string: s), u.scheme == "https" || u.scheme == "http" {
                NSWorkspace.shared.open(u)
            }
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only the local dashboard page may load here. Links open in the normal browser.
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            if url.scheme == "https" || url.scheme == "http" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
}

/// One window that shows every permission and lets him grant each one.
final class SetupWindow: NSObject, NSWindowDelegate {
    static let shared = SetupWindow()
    private var window: NSWindow?
    private var stack: NSStackView?

    static var agentInstalled: Bool {
        FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/LaunchAgents/com.pratikrenuse.timelog.plist")
    }

    var allGood: Bool { AXIsProcessTrusted() && UserDefaults.standard.bool(forKey: "browsers_tested") }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Time Log setup"
            w.backgroundColor = Theme.bg
            w.isReleasedWhenClosed = false
            w.delegate = self
            let scroll = NSScrollView(frame: w.contentView!.bounds)
            scroll.autoresizingMask = [.width, .height]
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            let s = NSStackView()
            s.orientation = .vertical
            s.alignment = .leading
            s.spacing = 10
            s.edgeInsets = NSEdgeInsets(top: 28, left: 32, bottom: 28, right: 32)
            s.translatesAutoresizingMaskIntoConstraints = false
            let doc = FlippedView()
            doc.translatesAutoresizingMaskIntoConstraints = false
            doc.addSubview(s)
            scroll.documentView = doc
            NSLayoutConstraint.activate([
                s.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
                s.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
                s.topAnchor.constraint(equalTo: doc.topAnchor),
                s.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
                doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            ])
            w.contentView?.addSubview(scroll)
            stack = s
            window = w
            w.center()
        }
        rebuild()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidBecomeKey(_ notification: Notification) { rebuild() }

    private func row(_ n: Int, _ title: String, _ why: String, done: Bool, button: String?, action: Selector?) {
        guard let s = stack else { return }
        let box = NSStackView()
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = 6
        box.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        box.wantsLayer = true
        box.layer?.backgroundColor = Theme.surface.cgColor
        box.addArrangedSubview(Theme.label((done ? "\u{2713}  " : "\(n).  ") + title, size: 15, color: done ? Theme.ok : Theme.ink))
        if !done {
            let w = Theme.label(why, size: 13, color: Theme.ink2)
            w.preferredMaxLayoutWidth = 460
            box.addArrangedSubview(w)
            if let button, let action {
                let b = Theme.button(button, target: self, action: action)
                b.translatesAutoresizingMaskIntoConstraints = false
                b.heightAnchor.constraint(equalToConstant: 36).isActive = true
                b.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
                box.addArrangedSubview(b)
            }
        }
        box.translatesAutoresizingMaskIntoConstraints = false
        s.addArrangedSubview(box)
        box.widthAnchor.constraint(equalToConstant: 496).isActive = true
    }

    private func rebuild() {
        guard let s = stack else { return }
        s.arrangedSubviews.forEach { $0.removeFromSuperview() }
        s.addArrangedSubview(Theme.label("Time Log setup", size: 28, color: Theme.ink, serif: true))
        let sub = Theme.label("Allow these once. Everything stays on this Mac and is never sent anywhere.", size: 13, color: Theme.ink4)
        sub.preferredMaxLayoutWidth = 480
        s.addArrangedSubview(sub)

        row(1, "Allow Accessibility", "Lets Time Log read window titles, like the video, document or chat you have open. In System Settings, switch on Time Log. If it is already on, switch it off and on again.",
            done: AXIsProcessTrusted(), button: "Open Accessibility", action: #selector(openAccessibility))
        let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }.filter { MacBrowsers.all[$0] != nil && MacBrowsers.all[$0]!.kind != .titleOnly }
        row(2, "Allow browser access", "Reads the website and page open in Chrome, Safari, Arc, Brave or Edge. Open your browsers first, then click the button and choose OK on each prompt." + (running.isEmpty ? " No supported browser is open right now." : ""),
            done: UserDefaults.standard.bool(forKey: "browsers_tested"), button: "Ask my browsers", action: #selector(testBrowsers))
        row(3, "Always on", "Starts at login and restarts itself if it is closed. The installer sets this up; run it again if this is not ticked.",
            done: SetupWindow.agentInstalled, button: nil, action: nil)

        let open = Theme.button("Open dashboard", target: self, action: #selector(openDashboard))
        open.translatesAutoresizingMaskIntoConstraints = false
        open.heightAnchor.constraint(equalToConstant: 40).isActive = true
        open.widthAnchor.constraint(equalToConstant: 496).isActive = true
        s.addArrangedSubview(open)
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        s.addArrangedSubview(Theme.label("Version \(ver). Data file: ~/Library/Application Support/TimeLog", size: 11, color: Theme.ink4))
    }

    @objc private func openAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }

    @objc private func testBrowsers() {
        var asked = 0
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, let info = MacBrowsers.all[id], info.kind != .titleOnly else { continue }
            asked += 1
            _ = MacBrowsers.current(bundleId: id)
        }
        if asked > 0 { UserDefaults.standard.set(true, forKey: "browsers_tested") }
        rebuild()
    }

    @objc private func openDashboard() { DashboardWindow.shared.show() }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
