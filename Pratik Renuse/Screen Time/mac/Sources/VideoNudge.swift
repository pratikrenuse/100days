import AppKit
import AVFoundation
import AVKit

/// One video nudge as it is saved and uploaded: which clip played, why, and what happened next.
struct VideoNudgeRecord {
    var uid: String
    var at: Date
    var target: String
    var item: String
    var usedMinutes: Int
    var clip: String?
    var outcome: String?
    var backAfter: Int?
    var buildId: Int?
}

/// The clips the app can play: the Daily Fuel videos plus any new ones, copied by install.sh into
/// ~/Library/Application Support/ScreenTime/Clips. No clip repeats until every clip has played once.
enum ClipLibrary {
    struct Clip { let file: URL; let headline: String; let who: String }

    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScreenTime/Clips", isDirectory: true)
    }

    /// Headlines come from fuel.json (Daily Fuel) and clips.json (new clips), both lists of {file, headline, who}.
    private static func meta() -> [String: (String, String)] {
        var out: [String: (String, String)] = [:]
        for name in ["fuel.json", "clips.json"] {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)),
                  let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { continue }
            for m in list {
                guard let f = m["file"] as? String else { continue }
                out[f] = (m["headline"] as? String ?? "", m["who"] as? String ?? "")
            }
        }
        return out
    }

    static func all() -> [Clip] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        let m = meta()
        return files.filter { ["mp4", "mov", "m4v"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let f = url.lastPathComponent
                let fallback = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "^[0-9]+ ", with: "", options: .regularExpression)
                let (h, w) = m[f] ?? ("", fallback)
                return Clip(file: url, headline: h, who: w.isEmpty ? fallback : w)
            }
    }

    /// A random clip that has not played yet. Once every clip has played, the round starts again,
    /// never opening with the clip that closed the last round.
    static func next() -> Clip? {
        let clips = all()
        guard !clips.isEmpty else { return nil }
        let d = UserDefaults.standard
        var played = Set(d.stringArray(forKey: "clips_played") ?? [])
        var fresh = clips.filter { !played.contains($0.file.lastPathComponent) }
        if fresh.isEmpty {
            let last = d.string(forKey: "clips_last")
            played = []
            fresh = clips.filter { $0.file.lastPathComponent != last }
            if fresh.isEmpty { fresh = clips }
        }
        let pick = fresh.randomElement()!
        played.insert(pick.file.lastPathComponent)
        d.set(Array(played), forKey: "clips_played")
        d.set(pick.file.lastPathComponent, forKey: "clips_last")
        return pick
    }
}

/// What to build next, from the build queue in the backend: money first, then how close to done,
/// rotating so the same item is not suggested every time.
enum BuildQueue {
    struct Item { let id: Int; let project: String; let step: String; let why: String; let est: String; let prompt: String }

    static func next() -> Item? {
        guard let list = Api.shared.feed?["build_queue"] as? [[String: Any]], !list.isEmpty else { return nil }
        let d = UserDefaults.standard
        var shown = d.dictionary(forKey: "build_shown") as? [String: Int] ?? [:]
        let items: [(Item, Int, Int)] = list.compactMap { (r: [String: Any]) -> (Item, Int, Int)? in
            guard let id = (r["id"] as? NSNumber)?.intValue, let project = r["project"] as? String, let step = r["step"] as? String else { return nil }
            let money = (r["money"] as? NSNumber)?.intValue ?? 3
            let progress = (r["progress"] as? NSNumber)?.intValue ?? 1
            let prompt = r["prompt"] as? String ?? "Let's build: \(project). Next step: \(step). Propose the plan and wait for my go before writing files."
            let item = Item(id: id, project: project, step: step, why: r["why"] as? String ?? "", est: r["est"] as? String ?? "", prompt: prompt)
            return (item, money * 2 + progress, shown["\(id)"] ?? 0)
        }
        // Fewest showings first, then the best score. Higher money items get shown twice as often.
        guard let pick = items.min(by: { a, b in
            let wa = Double(a.2) / Double(max(a.1, 1)), wb = Double(b.2) / Double(max(b.1, 1))
            return wa == wb ? a.1 > b.1 : wa < wb
        }) else { return nil }
        shown["\(pick.0.id)"] = pick.2 + 1
        d.set(shown, forKey: "build_shown")
        return pick.0
    }
}

/// Plays one clip over whatever is on screen when a waste nudge fires, then suggests what to build next.
final class VideoNudge: NSObject {
    static let shared = VideoNudge()

    private var panel: NSPanel?
    private var player: AVPlayer?
    private var record: VideoNudgeRecord?
    private var triggerAt = Date()
    private var watchTimer: Timer?
    private var unlockTimer: Timer?
    /// When the last clip was closed. The next one can play 1 minute after this.
    private(set) var lastClosed = Date.distantPast
    private var snoozedUntil: [String: Date] = [:]
    private var buildItem: BuildQueue.Item?
    /// The last app you were working in, so "Back to work" knows where to go. Claude until something else is seen.
    private var lastWork: (bundleId: String, name: String) = ("com.anthropic.claudefordesktop", "Claude")

    var isShowing: Bool { panel != nil }

    func noteWork(_ s: Session) {
        guard s.appId != Bundle.main.bundleIdentifier, MacBrowsers.all[s.appId] == nil else { return }
        if ["com.apple.finder", "com.apple.Terminal", "com.apple.systempreferences", "com.apple.loginwindow"].contains(s.appId) { return }
        lastWork = (s.appId, s.appName)
    }

    func isSnoozed(_ target: String) -> Bool { (snoozedUntil[target] ?? .distantPast) > Date() }

    func markClosed() { lastClosed = Date() }
    var inCall: Bool { inMeeting() }

    /// True while you are in a call or were in one in the last 3 minutes: no video then.
    private func inMeeting() -> Bool {
        let since = Date().addingTimeInterval(-180)
        let meet = try! NSRegularExpression(pattern: "(meet\\.google|zoom\\.us|teams\\.microsoft|teams\\.live|whereby|webex|us\\.zoom\\.xos|com\\.microsoft\\.teams|com\\.apple\\.FaceTime|com\\.cisco\\.webex)", options: [.caseInsensitive])
        return Tracker.shared.todaySessions().contains { s in
            guard s.end >= since else { return false }
            let hay = "\(s.domain ?? "") \(s.appId)"
            return meet.firstMatch(in: hay, range: NSRange(hay.startIndex..., in: hay)) != nil
        }
    }

    /// Plays a clip now. Returns false when it cannot (a call, no clips), so the caller can fall back to a
    /// plain notification. Never sooner than 1 minute after the last clip closed.
    @discardableResult
    func show(target: String, item: String, usedMinutes: Int, force: Bool = false) -> Bool {
        if panel != nil { return true }
        if !force {
            if inMeeting() || isSnoozed(target) { return false }
            if Date().timeIntervalSince(lastClosed) < Nudges.videoEvery { return true }
        }
        guard let clip = ClipLibrary.next(), let screen = NSScreen.main else { return false }
        triggerAt = Date()
        record = VideoNudgeRecord(uid: "mac-v-\(Int(triggerAt.timeIntervalSince1970 * 1000))", at: triggerAt, target: target,
                                  item: item, usedMinutes: usedMinutes, clip: clip.file.lastPathComponent)
        save()

        let vf = screen.visibleFrame
        let videoH = min(600, vf.height - 250)
        let videoW = (videoH * 9 / 16).rounded()
        let width = max(videoW + 48, 380)
        let height = videoH + 240
        let p = NSPanel(contentRect: NSRect(x: vf.midX - width / 2, y: vf.midY - height / 2, width: width, height: height),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        panel = p

        let box = Self.box()
        p.contentView = box
        let stack = Self.stack()
        box.addSubview(stack)
        Self.pin(stack, in: box)

        let label = Theme.label("BACK TO WORK", size: 10, color: Theme.gold, kern: 1.8)
        let head = Theme.label(clip.headline.isEmpty ? clip.who : clip.headline, size: 19, color: Theme.ink, serif: true)
        let who = Theme.label(clip.headline.isEmpty ? "" : clip.who, size: 12, color: Theme.ink4)
        for v in [label, head, who] {
            v.preferredMaxLayoutWidth = width - 48
            v.alignment = .center
            stack.addArrangedSubview(v)
        }

        let pv = AVPlayerView()
        pv.controlsStyle = .none
        pv.videoGravity = .resizeAspect
        pv.wantsLayer = true
        pv.layer?.cornerRadius = 10
        pv.layer?.masksToBounds = true
        pv.layer?.backgroundColor = NSColor.black.cgColor
        pv.translatesAutoresizingMaskIntoConstraints = false
        pv.widthAnchor.constraint(equalToConstant: videoW).isActive = true
        pv.heightAnchor.constraint(equalToConstant: videoH).isActive = true
        let av = AVPlayer(url: clip.file)
        pv.player = av
        player = av
        stack.addArrangedSubview(pv)
        NotificationCenter.default.addObserver(self, selector: #selector(videoEnded), name: .AVPlayerItemDidPlayToEndTime, object: av.currentItem)

        // The buttons stay hidden for the first 12 seconds, long enough to break the scroll.
        let wait = Theme.label("You can close this in 12s", size: 12, color: Theme.ink4)
        wait.alignment = .center
        stack.addArrangedSubview(wait)
        var left = 12
        unlockTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] t in
            left -= 1
            if left > 0 { wait.stringValue = "You can close this in \(left)s"; return }
            t.invalidate()
            guard let self, self.panel === p else { return }
            stack.removeArrangedSubview(wait)
            wait.removeFromSuperview()
            // No "5 more minutes": on a time waster the next clip comes 1 minute after this one closes.
            stack.addArrangedSubview(self.buttonRow([
                Theme.button("Back to \(self.lastWork.name)", primary: true, target: self, action: #selector(VideoNudge.backFromVideo)),
            ]))
        }
        RunLoop.main.add(t, forMode: .common)
        unlockTimer = t

        p.orderFrontRegardless()
        av.play()
        startWatching()
        return true
    }

    // MARK: actions

    @objc private func videoEnded() { showBuildCard() }

    @objc private func backFromVideo() {
        if record?.outcome == nil { record?.outcome = "back" }
        showBuildCard()
    }

    @objc private func snooze() {
        guard let r = record else { return close() }
        snoozedUntil[r.target] = Date().addingTimeInterval(5 * 60)
        record?.outcome = "snooze"
        save()
        close()
    }

    @objc private func goBack() {
        if record?.outcome == nil || record?.outcome == "watched" { record?.outcome = "back" }
        save()
        leaveDistraction()
        activate(lastWork.bundleId)
        close()
    }

    @objc private func startBuilding() {
        guard let b = buildItem else { return goBack() }
        record?.outcome = "build"
        record?.buildId = b.id
        save()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(b.prompt, forType: .string)
        leaveDistraction()
        activate("com.anthropic.claudefordesktop")
        close()
        NudgeCard.show(title: "Prompt copied", body: "Paste it into Claude with Cmd+V: \(b.project).")
    }

    @objc private func notNow() {
        if record?.outcome == nil { record?.outcome = "closed" }
        save()
        close()
    }

    /// After the clip: one concrete thing to build, with a button that takes you straight into Claude.
    private func showBuildCard() {
        guard let p = panel else { return }
        player?.pause()
        unlockTimer?.invalidate()
        if record?.outcome == nil { record?.outcome = "watched" }
        save()
        guard let b = BuildQueue.next() else { return goBack() }
        buildItem = b
        let width: CGFloat = 440
        let box = Self.box()
        let stack = Self.stack()
        stack.spacing = 10
        box.addSubview(stack)
        Self.pin(stack, in: box)
        let label = Theme.label("BUILD NEXT", size: 10, color: Theme.gold, kern: 1.8)
        let project = Theme.label(b.project, size: 24, color: Theme.ink, serif: true)
        let step = Theme.label(b.step, size: 15, color: Theme.ink2)
        let why = Theme.label(b.est.isEmpty ? b.why : "\(b.why). About \(b.est).", size: 13, color: Theme.ink4)
        for v in [label, project, step, why] {
            v.preferredMaxLayoutWidth = width - 48
            v.alignment = .left
            stack.addArrangedSubview(v)
        }
        stack.alignment = .leading
        stack.setCustomSpacing(18, after: why)
        stack.addArrangedSubview(buttonRow([
            Theme.button("Start building", primary: true, target: self, action: #selector(startBuilding)),
            Theme.button("Back to \(lastWork.name)", primary: false, target: self, action: #selector(goBack)),
        ]))
        let skip = NSButton(title: "Not now", target: self, action: #selector(notNow))
        skip.isBordered = false
        skip.attributedTitle = NSAttributedString(string: "Not now", attributes: [.foregroundColor: Theme.ink4, .font: NSFont.systemFont(ofSize: 12)])
        stack.addArrangedSubview(skip)
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: width).isActive = true
        p.contentView = box
        box.layoutSubtreeIfNeeded()
        let h = stack.fittingSize.height
        let vf = (NSScreen.main ?? p.screen)?.visibleFrame ?? p.frame
        p.setFrame(NSRect(x: vf.midX - width / 2, y: vf.midY - h / 2, width: width, height: h), display: true)
    }

    private func buttonRow(_ buttons: [NSButton]) -> NSStackView {
        let row = NSStackView(views: buttons)
        row.orientation = .horizontal
        row.spacing = 10
        for b in buttons {
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            b.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
            b.layer?.cornerRadius = 8
        }
        return row
    }

    /// Closes the distracting tab if it is still the one in front.
    private func leaveDistraction() {
        guard let r = record, let c = Tracker.shared.current, MacBrowsers.all[c.appId] != nil,
              let d = c.domain, d == r.item || d.hasSuffix("." + r.item) || r.item.hasSuffix(d) else { return }
        MacBrowsers.closeTab(bundleId: c.appId)
    }

    private func activate(_ bundleId: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
            app.activate(options: [.activateAllWindows])
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    private func close() {
        player?.pause()
        player = nil
        unlockTimer?.invalidate()
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        panel?.orderOut(nil)
        panel = nil
        lastClosed = Date()
    }

    private func save() {
        if let r = record { LocalStore.shared.saveVideoNudge(r) }
    }

    /// Watches for up to 15 minutes how long it takes to be back on something that is not a time waster.
    private func startWatching() {
        watchTimer?.invalidate()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] t in
            guard let self, var r = self.record else { t.invalidate(); return }
            let elapsed = Date().timeIntervalSince(self.triggerAt)
            if let c = Tracker.shared.current, c.appId != Bundle.main.bundleIdentifier, !Nudges.shared.isWasteful(c) {
                r.backAfter = Int(elapsed)
                self.record = r
                self.save()
                t.invalidate()
            } else if elapsed > 15 * 60 {
                t.invalidate()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        watchTimer = t
    }

    // MARK: layout helpers

    private static func box() -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = Theme.bg.cgColor
        box.layer?.cornerRadius = 16
        box.layer?.borderWidth = 1
        box.layer?.borderColor = NSColor(red: 0xD0 / 255, green: 0xC8 / 255, blue: 0xC0 / 255, alpha: 1).cgColor
        return box
    }

    private static func stack() -> NSStackView {
        let s = NSStackView()
        s.orientation = .vertical
        s.alignment = .centerX
        s.spacing = 8
        s.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    private static func pin(_ v: NSView, in box: NSView) {
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            v.topAnchor.constraint(equalTo: box.topAnchor),
            v.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
    }
}
