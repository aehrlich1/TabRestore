import AppKit

// Window server metadata only. An off-screen window can also be on another Space.
func shouldReopen(_ rows: [[String:Any]], pid: pid_t) -> Bool {
    var candidate = false
    for row in rows {
        guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
              row[kCGWindowLayer as String] as? Int == 0,
              let bounds = row[kCGWindowBounds as String] as? [String:Any],
              let width = bounds["Width"] as? Double, width >= 80,
              let height = bounds["Height"] as? Double, height >= 50 else { continue }
        if row[kCGWindowIsOnscreen as String] as? Bool == true { return false }
        candidate = true
    }
    return candidate
}

// A complete switch gesture may select the already active app.
// Never intercept a key. An Escape cancels the gesture until Command is up.
struct SwitchGesture {
    private var armed = false
    private var cancelled = false
    mutating func update(command: Bool, tab: Bool, escape: Bool) -> Bool {
        if command {
            if tab { armed = true }
            if escape && armed { cancelled = true }
            return false
        }
        let completed = armed && !cancelled && !escape
        self = SwitchGesture()
        return completed
    }
}

// Draw a template at the display's scale so macOS can tint it in either appearance.
func drawMenuSymbol(in c: CGContext) {
    c.saveGState()
    defer { c.restoreGState() }
    c.setStrokeColor(gray: 0, alpha: 1)
    c.setFillColor(gray: 0, alpha: 1)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.setLineWidth(1.5)
    let frame = CGRect(x: 1.25, y: 1.75, width: 17.5, height: 14.5)
    c.addPath(CGPath(roundedRect: frame, cornerWidth: 3, cornerHeight: 3, transform: nil))
    c.strokePath()
    for x: CGFloat in [4.5, 6.8, 9.1] {
        c.fillEllipse(in: CGRect(x: x - 0.7, y: 4, width: 1.4, height: 1.4))
    }
    c.setLineWidth(1.65)
    c.move(to: CGPoint(x: 7.7, y: 13.1))
    c.addLine(to: CGPoint(x: 12.1, y: 13.1))
    c.addCurve(to: CGPoint(x: 12.1, y: 8.6),
               control1: CGPoint(x: 15.4, y: 13.1), control2: CGPoint(x: 15.4, y: 8.6))
    c.addLine(to: CGPoint(x: 6.1, y: 8.6))
    c.move(to: CGPoint(x: 8.35, y: 6.65))
    c.addLine(to: CGPoint(x: 6.1, y: 8.6))
    c.addLine(to: CGPoint(x: 8.35, y: 10.55))
    c.strokePath()
}

func menuSymbol() -> NSImage {
    let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        drawMenuSymbol(in: context)
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Tab Restore"
    return image
}

final class Restore: NSObject, NSApplicationDelegate {
    private let workspace = NSWorkspace.shared
    private var item: NSStatusItem!
    private var pending: DispatchWorkItem?
    private var enabled = true
    private var lastAttempt: [pid_t:TimeInterval] = [:]
    private let status = NSMenuItem(title:"Waiting for an app switch", action:nil, keyEquivalent:"")
    private var attempts = 0
    private var gesture = SwitchGesture()
    private var sampler: Timer?
    private var completions = 0
    private let count = NSMenuItem(title:"Command-Tab releases: 0", action:nil, keyEquivalent:"")
    private var releaseCheck: DispatchWorkItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = menuSymbol()
        item.button?.toolTip = "Tab Restore"
        let menu = NSMenu()
        menu.addItem(withTitle:"Tab Restore 1.2", action:nil, keyEquivalent:"")
        menu.addItem(status)
        menu.addItem(count)
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle:"Enabled", action:#selector(toggleEnabled(_:)), keyEquivalent:"")
        toggle.target = self
        toggle.state = .on
        menu.addItem(withTitle:"Quit Tab Restore", action:#selector(NSApplication.terminate(_:)), keyEquivalent:"q").target = NSApp
        item.menu = menu
        watchCommand()
        workspace.notificationCenter.addObserver(self, selector:#selector(switched(_:)),
            name:NSWorkspace.didActivateApplicationNotification, object:nil)
    }
    // Check just the modifier mask while idle. Sample Tab and Escape only
    // while Command is held. There is no event tap or key history.
    private func watchCommand() {
        let timer = Timer(timeInterval:0.025, repeats:true) { [weak self] _ in
            guard let self, self.enabled else { return }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            let command = flags.contains(.maskCommand)
            let tab = command && CGEventSource.keyState(.combinedSessionState, key:48)
            let escape = command && CGEventSource.keyState(.combinedSessionState, key:53)
            self.sample(command:command, tab:tab, escape:escape)
        }
        timer.tolerance = 0.003
        sampler = timer
        RunLoop.main.add(timer, forMode:.common)
    }

    private func sample(command:Bool, tab:Bool, escape:Bool) {
        guard enabled, gesture.update(command:command, tab:tab, escape:escape) else {return}
        completions += 1
        count.title = "Command-Tab releases: \(completions)"
        releaseCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.enabled,
                  !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand),
                  let selected = self.workspace.frontmostApplication else {return}
            self.reopenIfNeeded(selected, fromShortcut:true)
        }
        releaseCheck = check
        // Resolve the target after the switcher finishes, even if the
        // workspace did not send any new activation notification.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.22, execute:check)
    }

    @objc func toggleEnabled(_ sender:NSMenuItem) {
        enabled.toggle()
        sender.state = enabled ? .on : .off
        item.button?.appearsDisabled = !enabled
        sampler?.invalidate()
        sampler = nil
        gesture = SwitchGesture()
        releaseCheck?.cancel()
        if enabled { watchCommand() }
        pending?.cancel()
    }
    @objc func switched(_ notification:Notification) {
        pending?.cancel()
        guard enabled, let target = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:.leftMouseDown) >= 0.30 else {return}
        let task = DispatchWorkItem { [weak self] in self?.reopenIfNeeded(target, fromShortcut:false) }
        pending = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.20, execute:task)
    }

    private func reopenIfNeeded(_ target:NSRunningApplication, fromShortcut:Bool) {
        let pid = target.processIdentifier
        guard enabled, target.activationPolicy == .regular, pid != getpid(),
              target.isFinishedLaunching, target.isActive, !target.isTerminated, !target.isHidden,
              workspace.frontmostApplication?.processIdentifier == pid,
              let url = target.bundleURL, url.pathExtension == "app" else {return}
        let now = ProcessInfo.processInfo.systemUptime
        lastAttempt = lastAttempt.filter { now - $0.value < 1.0 }
        // Coalesce the activation and release paths, but allow a fresh
        // shortcut to restore a window that was quickly minimized again.
        if let previous = lastAttempt[pid], !fromShortcut || now - previous < 0.25 {return}
        guard let rows = CGWindowListCopyWindowInfo([.optionAll,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]],
              shouldReopen(rows, pid:pid), target.isActive,
              workspace.frontmostApplication?.processIdentifier == pid else {return}
        lastAttempt[pid] = now
        attempts += 1
        status.title = "Reopen requests this session: \(attempts)"
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = false
        config.promptsUserIfNeeded = false
        workspace.openApplication(at:url, configuration:config) { [weak self] _, error in
            if error != nil { DispatchQueue.main.async { self?.status.title = "Last reopen request failed" } }
        }
    }
}

if CommandLine.arguments.contains("--test") {
    func window(_ on:Bool=false, _ pid:Int32=32, _ layer:Int=0, _ width:Double=800) -> [String:Any] {
        ["kCGWindowOwnerPID":NSNumber(value:pid),"kCGWindowLayer":layer,
         "kCGWindowBounds":["Width":NSNumber(value:width),"Height":NSNumber(value:500)],
         "kCGWindowIsOnscreen":on]
    }
    var off = window()
    off.removeValue(forKey:"kCGWindowIsOnscreen")
    precondition(shouldReopen([off],pid:32))
    precondition(shouldReopen([window(),window(true,33)],pid:32))
    precondition(!shouldReopen([],pid:32))
    precondition(!shouldReopen([window(true),off],pid:32))
    precondition(!shouldReopen([window(false,32,1),window(false,32,0,20)],pid:32))
    precondition(!shouldReopen([window(false,33)],pid:32))
    var gesture = SwitchGesture()
    func sample(_ cmd:Bool, _ tab:Bool = false, _ esc:Bool = false) -> Bool {
        gesture.update(command:cmd, tab:tab, escape:esc)
    }
    precondition(!sample(true) && !sample(false))
    precondition(!sample(false,true) && !sample(false))
    precondition(!sample(true,true) && !sample(true) && sample(false))
    precondition(!sample(false))
    precondition(!sample(true,true) && !sample(true) && !sample(true,true) && sample(false))
    precondition(!sample(true,true) && !sample(true,false,true) && !sample(false))
    precondition(!sample(true,true) && sample(false))
    print("6 window checks and 7 shortcut checks passed")
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = Restore()
    app.delegate = delegate
    app.run()
}
