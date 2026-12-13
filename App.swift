import AppKit
import ServiceManagement
import SwiftUI

struct AwakeCountdown: Equatable {
    let duration: TimeInterval
    let deadline: Date

    func remaining(at date: Date) -> TimeInterval {
        min(duration, max(0, deadline.timeIntervalSince(date)))
    }
}

struct AwakeStatus: Equatable {
    let active: Bool
    let countdown: AwakeCountdown?
}

@MainActor
final class AwakeApp: NSObject, NSApplicationDelegate, ObservableObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let statusLine = NSMenuItem()
    private let toggleItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private var assertion = IdleAssertion()
    private var closedLid = ClosedLidSession()
    let closedLidAvailable = ClosedLidSession.hasPermission()
    private var expiry: Timer?
    private var timerPanel: NSPanel?
    @Published private(set) var status = AwakeStatus(active: false, countdown: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        toggleItem.target = self
        toggleItem.action = #selector(toggle)
        menu.addItem(toggleItem)
        let timerItem = NSMenuItem(title: "Set Timer…", action: #selector(showTimer), keyEquivalent: "")
        timerItem.target = self
        menu.addItem(timerItem)
        menu.addItem(.separator())
        loginItem.title = "Open at Login"
        loginItem.target = self
        loginItem.action = #selector(toggleLoginItem)
        menu.addItem(loginItem)
        enableLoginItemOnFirstLaunch()

        let quit = NSMenuItem(title: "Quit Keep Mac Awake", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        statusItem.autosaveName = appName
        statusItem.menu = menu
        refreshStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? setAwake(false)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try setAwake(false)
            return .terminateNow
        } catch {
            showError(error)
            return .terminateCancel
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.absoluteString == "keepmacawake://timer" }) {
            showTimer()
        } else if urls.contains(where: { $0.absoluteString == "keepmacawake://toggle" }) {
            toggle()
        }
    }

    func setAwake(_ active: Bool, duration: TimeInterval? = nil) throws {
        if let duration, !duration.isFinite || duration <= 0 {
            throw AwakeError.message("Enter a duration longer than zero.")
        }

        if active != assertion.isActive {
            if active {
                try assertion.setActive(true)
                do {
                    if closedLidAvailable { try closedLid.start() }
                } catch {
                    try? assertion.setActive(false)
                    throw error
                }
            } else {
                try closedLid.stop()
                try assertion.setActive(false)
            }
        }

        expiry?.invalidate()
        expiry = nil
        let countdown = active ? duration.map {
            AwakeCountdown(duration: $0, deadline: Date().addingTimeInterval($0))
        } : nil
        status = AwakeStatus(active: assertion.isActive, countdown: countdown)
        if let countdown { scheduleExpiry(countdown.deadline, at: countdown.deadline) }
        refreshStatus()
    }

    private func scheduleExpiry(_ deadline: Date, at fireDate: Date) {
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.expireTimer(deadline) }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
        expiry = timer
    }

    private func expireTimer(_ deadline: Date) {
        guard status.countdown?.deadline == deadline else { return }
        do {
            try setAwake(false)
        } catch {
            scheduleExpiry(deadline, at: Date().addingTimeInterval(10))
        }
    }

    private func refreshStatus() {
        let active = assertion.isActive
        let symbol = active ? "bolt.circle.fill" : "bolt.circle"
        if let countdown = status.countdown {
            statusLine.title = "Keep Mac Awake · On until " + countdown.deadline.formatted(date: .omitted, time: .shortened)
        } else if closedLid.isActive {
            statusLine.title = "Keep Mac Awake · On (Lid Open or Closed)"
        } else {
            statusLine.title = active ? "Keep Mac Awake · On" : "Keep Mac Awake · Off"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: statusLine.title)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.setAccessibilityLabel(statusLine.title)
        statusItem.button?.toolTip = statusLine.title
        toggleItem.title = active ? "Turn Off" : onTitle
        toggleItem.state = active ? .on : .off
    }

    @objc private func showTimer() {
        if timerPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 382, height: 424),
                styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false
            )
            panel.title = appName
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.contentViewController = NSHostingController(rootView: AwakeTimerView(app: self))
            panel.center()
            timerPanel = panel
        }
        NSApp.activate()
        timerPanel?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggle() {
        do {
            try setAwake(!assertion.isActive)
        } catch {
            showError(error)
        }
    }

    // turn it on once; after that the menu item (or login items in settings) decides
    private func enableLoginItemOnFirstLaunch() {
        let key = "loginItemConfigured"
        if !UserDefaults.standard.bool(forKey: key) {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: key)
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showError(error)
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private var onTitle: String {
        closedLidAvailable ? "Turn On (Even With Lid Closed)" : "Turn On (Lid Open)"
    }

    func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = appName
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    func selfTest() throws {
        let notification = Notification(name: NSApplication.didFinishLaunchingNotification)
        applicationDidFinishLaunching(notification)
        guard statusItem.isVisible, statusItem.button?.image != nil,
              statusLine.title.hasSuffix("Off"), try !systemShowsAwakeSession() else {
            throw AwakeError.message("The inactive menu-bar state failed its check.")
        }

        try setAwake(true)
        defer { try? setAwake(false) }
        guard toggleItem.title == "Turn Off", try systemShowsAwakeSession(),
              try systemSleepIsDisabled() == closedLidAvailable else {
            throw AwakeError.message("The active menu-bar state or power assertion is missing.")
        }

        try setAwake(false)
        guard statusLine.title.hasSuffix("Off"), toggleItem.title == onTitle,
              try !systemShowsAwakeSession(), try !systemSleepIsDisabled() else {
            throw AwakeError.message("The test session did not release its power assertion.")
        }

        try setAwake(true, duration: 0.5)
        try setAwake(true, duration: 1.5)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        guard status.active, try systemShowsAwakeSession() else {
            throw AwakeError.message("Replacing the timer did not cancel its old deadline.")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        guard !status.active, status.countdown == nil,
              try !systemShowsAwakeSession(), try !systemSleepIsDisabled() else {
            throw AwakeError.message("The timer did not restore normal sleep.")
        }
    }
}

@main enum Entry {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst() == ["--closed-lid-session"] {
            exit(ClosedLidSession.serve())
        }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AwakeApp()
        if CommandLine.arguments.dropFirst() == ["--self-test"] {
            do {
                try delegate.selfTest()
                print("Verified on/off, timer replacement, and automatic sleep restoration.")
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(EXIT_FAILURE)
            }
            return
        }
        do {
            try ClosedLidSession.recover()
        } catch {
            delegate.showError(error)
        }
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
