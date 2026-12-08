import AppKit
import SafariServices
import SwiftUI

@main
enum GiroSchede {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct Gesture {
        var steps: Int
        var committed = false
    }

    private let keyboard = ShortcutMonitor()
    private let overlay = SwitcherPanel()
    private let settings = SetupModel()
    private var statusItem: NSStatusItem?
    private var statusLabel: NSMenuItem?
    private var window: NSWindow?
    private var heartbeat: Timer?
    private var activationObserver: NSObjectProtocol?
    private var pointerMonitor: Any?
    private var current: SwitcherSession?
    private var queued: [Gesture] = []
    private var checkingExtension = false
    private var lastExtensionCheck = Date.distantPast
    private var observingSafari = false
    private var safariFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Safari"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        keyboard.canStart = { [weak self] in
            guard let self else { return false }
            return self.settings.extensionEnabled && self.safariFrontmost
        }
        keyboard.onAction = { [weak self] in self?.handle($0) }

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.safariFrontmost { self.cancelAll() }
                self.refresh()
            }
        }
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.overlay.containsPointer else { return }
                if self.current?.committed == false { self.cancelAll() }
            }
        }

        let timer = Timer(timeInterval: 1.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        heartbeat = timer
        RunLoop.main.add(timer, forMode: .common)
        refresh()

        if !UserDefaults.standard.bool(forKey: "hasLaunched") || !settings.showsStatusItem {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        heartbeat?.invalidate()
        keyboard.stop()
        cancelAll()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
    }

    private func refresh() {
        settings.accessibilityGranted = AXIsProcessTrusted()
        if settings.accessibilityGranted {
            keyboard.install()
        } else {
            keyboard.stop()
            if current != nil { cancelAll() }
        }
        settings.shortcutReady = keyboard.installed
        updateMenu()

        if !checkingExtension && Date().timeIntervalSince(lastExtensionCheck) > 2 {
            checkingExtension = true
            lastExtensionCheck = .now
            SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: Bridge.extensionID) { [weak self] state, _ in
                let enabled = state?.isEnabled == true
                Task { @MainActor in
                    guard let self else { return }
                    self.checkingExtension = false
                    self.settings.extensionEnabled = enabled
                    if !enabled { self.cancelAll() }
                    self.updateMenu()
                }
            }
        }

        guard safariFrontmost, settings.extensionEnabled, !observingSafari, current == nil else { return }
        observingSafari = true
        SFSafariApplication.dispatchMessage(withName: Bridge.observe, toExtensionWithIdentifier: Bridge.extensionID,
                                            userInfo: nil) { [weak self] _ in
            Task { @MainActor in self?.observingSafari = false }
        }
    }

    private func handle(_ action: ShortcutAction) {
        switch action {
        case .step(let step):
            if let current, !current.committed {
                current.move(step)
            } else if let last = queued.indices.last, !queued[last].committed {
                queued[last].steps += step
            } else if queued.count < 8 {
                queued.append(Gesture(steps: step))
                startNext()
            }
        case .confirm, .release:
            if let current, !current.committed {
                current.commit()
            } else if let last = queued.indices.last {
                queued[last].committed = true
            }
        case .cancel:
            if current?.committed == false {
                cancelAll()
            } else if queued.last?.committed == false {
                queued.removeLast()
            }
        }
    }

    private func startNext() {
        guard current == nil, !queued.isEmpty, safariFrontmost, settings.extensionEnabled else { return }
        let gesture = queued.removeFirst()
        let session = SwitcherSession(steps: gesture.steps, committed: gesture.committed, overlay: overlay) { [weak self] finished in
            guard let self, self.current === finished else { return }
            self.current = nil
            self.startNext()
        }
        current = session
        session.start()
    }

    private func cancelAll() {
        queued.removeAll()
        keyboard.resetGesture()
        current?.finish()
    }

    private func makeMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "Giro Schede")
        item.button?.toolTip = "Giro Schede"
        let menu = NSMenu(title: "Giro Schede")
        let label = NSMenuItem(title: "Giro Schede", action: nil, keyEquivalent: "")
        statusLabel = label
        menu.addItem(label)
        menu.addItem(.separator())
        let preferences = NSMenuItem(title: "Configurazione…", action: #selector(showSettings), keyEquivalent: ",")
        preferences.target = self
        menu.addItem(preferences)
        let quit = NSMenuItem(title: "Esci da Giro Schede", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        item.menu = menu
        item.isVisible = settings.showsStatusItem
        statusItem = item
    }

    private func setStatusItemVisibility(_ isVisible: Bool) {
        settings.showsStatusItem = isVisible
        statusItem?.isVisible = isVisible
    }

    private func updateMenu() {
        statusLabel?.title = settings.extensionEnabled && settings.shortcutReady
            ? "Giro Schede · ⌃Tab attivo"
            : "Giro Schede · Da configurare"
    }

    @objc private func showSettings() {
        if window == nil {
            let view = SetupView(model: settings, openSafari: openSafariSettings, requestAccess: requestAccess,
                                 setStatusItemVisibility: setStatusItemVisibility)
            let controller = NSHostingController(rootView: view)
            let configuration = NSWindow(contentViewController: controller)
            configuration.styleMask = [.titled, .closable, .fullSizeContentView]
            configuration.title = "Giro Schede"
            configuration.titleVisibility = .hidden
            configuration.titlebarAppearsTransparent = true
            configuration.isReleasedWhenClosed = false
            configuration.center()
            window = configuration
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func openSafariSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: Bridge.extensionID) { [weak self] error in
            Task { @MainActor in
                self?.settings.extensionError = error == nil ? nil
                    : "Apri Safari → Impostazioni → Estensioni. Per la build locale di prova, vedi il LEGGIMI."
            }
        }
    }

    private func requestAccess() {
        if !settings.accessibilityGranted {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options),
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        } else if !settings.shortcutReady {
            _ = CGRequestListenEventAccess()
        }
        refresh()
    }
}
