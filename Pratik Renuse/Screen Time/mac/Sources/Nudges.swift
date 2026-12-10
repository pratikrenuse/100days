import Foundation
import UserNotifications

/// Insight nudges, shown as native Mac notifications by this app. Nothing is scheduled outside the Mac.
///   Morning: once a day, the first time the Mac is in use after 7 AM, a summary of yesterday.
///   Evening: once a day, the first time the Mac is in use after 9 PM, a summary of today.
///   Wasted time: every time today's wasted time crosses another 30 minutes.
///   Every minute (Dec 2026): 1 minute on LinkedIn, Facebook, YouTube, Netflix, any other feed, video, news or shopping
///   site, or any time sink the backend found this week, plays a video. While you stay on time wasters it plays again
///   1 minute after each clip closes. Hopping between time wasters keeps the clock running; going back to work resets it.
/// Each nudge plays a short video (VideoNudge). If it cannot (a call, no clips), a plain notification is shown.
final class Nudges {
    static let shared = Nudges()
    private var timer: Timer?
    private(set) var notificationsAllowed = true
    private var fastTimer: Timer?
    /// When the current unbroken stretch on time wasters began; nil while you are on real work.
    private var wasteSince: Date?
    /// Seconds on time wasters before a video plays, and again after each clip closes.
    static let videoEvery: TimeInterval = 60

    private let distracting = try! NSRegularExpression(
        pattern: "(youtube|youtu\\.be|netflix|primevideo|hotstar|jiocinema|sonyliv|zee5|twitch|instagram|facebook|\\bfb\\.com|twitter|\\bx\\.com|reddit|threads\\.net|pinterest|tiktok|quora|9gag|amazon\\.|flipkart|myntra|swiggy|zomato|ajio|meesho|nykaa|news|cricbuzz|espncricinfo|moneycontrol|inshorts|dailyhunt|linkedin)",
        options: [.caseInsensitive])
    /// Counted as wasted but not distracting enough for the 20 minute rule: chat, mail and calendar.
    private let chatter = try! NSRegularExpression(
        pattern: "(whatsapp|mail\\.google|calendar\\.google|outlook\\.live|telegram|messenger)",
        options: [.caseInsensitive])
    /// Ad tools and business pages on Facebook are work, never a distraction.
    private let workPages = try! NSRegularExpression(
        pattern: "(adsmanager|business\\.facebook|facebook\\.com/(ads|business)/|ads\\.google)",
        options: [.caseInsensitive])

    private func matches(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Facebook plus the time sinks the backend found in the last 7 days.
    private var fastTargets: [String] {
        let sinks = (Api.shared.feed?["sinks"] as? [String]) ?? []
        return Array(Set(["facebook.com"] + sinks.map { $0.lowercased() }))
    }

    private func fastTarget(_ s: Session) -> String? {
        let hay = "\(s.domain ?? "") \(s.url ?? "")"
        if matches(workPages, hay) { return nil }
        let d = (s.domain ?? s.appName).lowercased()
        return fastTargets.first { d == $0 || d.hasSuffix("." + $0) }
    }

    /// Anything that counts as wasted time right now: feeds, video, shopping, chat, mail, calendar, and this week's sinks.
    func isWasteful(_ s: Session) -> Bool {
        let hay = "\(s.domain ?? "") \(s.appId) \(s.appName)"
        if matches(workPages, "\(hay) \(s.url ?? "")") { return false }
        return matches(distracting, hay) || matches(chatter, hay) || fastTarget(s) != nil
    }

    /// Plays a video; falls back to a plain notification when a video cannot play.
    private func nudge(target: String, item: String, used: Int, title: String, body: String, id: String) {
        if VideoNudge.shared.isSnoozed(target) { return }
        if !VideoNudge.shared.show(target: target, item: item, usedMinutes: used) {
            if VideoNudge.shared.isSnoozed(target) { return }
            Notifier.send(title: title, body: body, id: id)
        }
    }

    func start() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in self.checkPermission() }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // The one-minute video rule is checked every 2 seconds, so the clip plays right when the minute is up.
        let f = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.checkMinute() }
        RunLoop.main.add(f, forMode: .common)
        fastTimer = f
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.check() }
        // One confirmation per new build, so it is obvious straight away that nudges reach the screen.
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        let stamp = "\(build)-\((try? FileManager.default.attributesOfItem(atPath: Bundle.main.executablePath ?? "")[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        if UserDefaults.standard.string(forKey: "nudge_welcome") != stamp {
            UserDefaults.standard.set(stamp, forKey: "nudge_welcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                Notifier.send(title: "Video nudges are on",
                              body: "One minute on LinkedIn, Facebook, YouTube, Netflix or any other time waster now plays a clip, and again every minute you stay.",
                              id: "welcome")
            }
        }
    }

    func checkPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async {
                self.notificationsAllowed = (s.authorizationStatus == .authorized || s.authorizationStatus == .provisional) && s.alertStyle != .none
            }
        }
    }

    private static func dayKey(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private var inFlight = Set<String>()

    /// Sends a day summary once per day; if the Mac is offline it tries again on the next check.
    private func dailyBrief(_ name: String, which: String, fallback: String) {
        let key = "nudge2_\(name)_\(Nudges.dayKey())"
        guard !UserDefaults.standard.bool(forKey: key), !inFlight.contains(key) else { return }
        inFlight.insert(key)
        Api.shared.brief(which) { b in
            self.inFlight.remove(key)
            guard let b else { return }
            UserDefaults.standard.set(true, forKey: key)
            if (b["empty"] as? Bool) == true { return }
            Notifier.send(title: b["title"] as? String ?? fallback, body: b["body"] as? String ?? "", id: "brief-\(name)")
        }
    }

    private func check() {
        checkPermission()
        // Only nudge while the Mac is actually in use.
        guard let current = Tracker.shared.current else { return }
        let wasteful = isWasteful(current)
        if !wasteful { VideoNudge.shared.noteWork(current) }
        let hour = Calendar.current.component(.hour, from: Date())

        if hour >= 7 { dailyBrief("morning", which: "yesterday", fallback: "Yesterday") }
        if hour >= 21 { dailyBrief("evening", which: "today", fallback: "Today") }

        // Wasted time, in steps of 30 minutes.
        if let st = Api.shared.status, (st["day"] as? String) == Nudges.dayKey(),
           let tiers = st["tiers_today"] as? [[String: Any]] {
            let wasted = tiers.first { ($0["tier"] as? String) == "chill" }.flatMap { ($0["seconds"] as? NSNumber)?.doubleValue } ?? 0
            let k1 = tiers.first { ($0["tier"] as? String) == "k1" }.flatMap { ($0["seconds"] as? NSNumber)?.doubleValue } ?? 0
            let step = Int(wasted / 1800)
            let key = "nudge_wasted_\(Nudges.dayKey())"
            if step > UserDefaults.standard.integer(forKey: key) {
                UserDefaults.standard.set(step, forKey: key)
                let top = (st["top_today"] as? [[String: Any]] ?? [])
                    .filter { ($0["tier"] as? String) == "chill" }
                    .prefix(3)
                    .map { "\($0["label"] as? String ?? "") \(AppDelegate.fmt(($0["seconds"] as? NSNumber)?.doubleValue ?? 0))" }
                var body = top.isEmpty ? "" : "Mostly \(top.joined(separator: ", ")). "
                body += "Real work so far: \(AppDelegate.fmt(k1))."
                // A video only when you are on a time waster right now; while you work, a quiet notification is enough.
                let what = current.domain ?? current.appName
                if wasteful {
                    nudge(target: what.lowercased(), item: what, used: Int(wasted / 60), title: "\(AppDelegate.fmt(wasted)) wasted today", body: body, id: "wasted-\(step)")
                } else {
                    Notifier.send(title: "\(AppDelegate.fmt(wasted)) wasted today", body: body, id: "wasted-\(step)")
                }
            }
        }

    }

    /// Time wasters for the video rule: feeds, video, news, shopping, LinkedIn and this week's sinks.
    /// Mail, calendar and chat still count as wasted in the reports but do not play a video.
    private func isVideoTarget(_ s: Session) -> Bool {
        let hay = "\(s.domain ?? "") \(s.appId) \(s.appName)"
        if matches(workPages, "\(hay) \(s.url ?? "")") { return false }
        return matches(distracting, hay) || fastTarget(s) != nil
    }

    /// The one-minute rule. Runs every 2 seconds.
    private func checkMinute() {
        guard let current = Tracker.shared.current else { wasteSince = nil; return }
        if current.appId == Bundle.main.bundleIdentifier { return }   // our own video panel in front
        guard isVideoTarget(current) else { wasteSince = nil; return }
        if wasteSince == nil { wasteSince = current.start }
        if VideoNudge.shared.isShowing { return }
        // Count from whichever is later: the start of this stretch, or the moment the last clip closed.
        let anchor = max(wasteSince!, VideoNudge.shared.lastClosed)
        let secs = Date().timeIntervalSince(anchor)
        guard secs >= Nudges.videoEvery else { return }
        let what = current.domain ?? current.appName
        let mins = max(1, Int(Date().timeIntervalSince(wasteSince!) / 60))
        let shown = VideoNudge.shared.show(target: what.lowercased(), item: what, usedMinutes: mins)
        if !shown && !VideoNudge.shared.inCall {
            // No clips on this Mac: fall back to a notification, at most once a minute.
            VideoNudge.shared.markClosed()
            Notifier.send(title: "\(mins) min on \(what)", body: "Close it and pick up one real task now.",
                          id: "minute-\(Int(Date().timeIntervalSince1970))")
        }
    }
}
