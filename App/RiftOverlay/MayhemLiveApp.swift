import AppKit
import Combine
import SwiftUI

enum AegisRelease {
    static let version = "2.8.6"
    static let build = 43
}

@main enum MayhemCoachApp {
    @MainActor static func main() {
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot-preview"),
           index + 1 < CommandLine.arguments.count {
            let output = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
            do { try MayhemAppDelegate.renderPreviewSnapshots(to: output) }
            catch { fputs("Aegis preview rendering failed.\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        let delegate = MayhemAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class MayhemAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let store = MayhemLiveStore(sessionLogger: .live(), defaults: .standard, debriefArchive: .live)
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var overlayObserver: AnyCancellable?
    private let overlays = MayhemOverlayController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let icon = AegisBrandAssets.appIcon { NSApp.applicationIconImage = icon }
        let menu = NSMenu()
        let appMenu = NSMenu(); let appItem = NSMenuItem(); appItem.submenu = appMenu; menu.addItem(appItem)
        let settings = NSMenuItem(title: "Aegis Settings…", action: #selector(showWindow), keyEquivalent: ",")
        settings.target = self; appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Aegis", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit"); let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: ""); editItem.submenu = edit; menu.addItem(editItem)
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = menu

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        let productName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .map { "Aegis \($0)" } ?? "Aegis"
        window.title = "\(productName) · ARAM Mayhem Companion"
        window.minSize = NSSize(width: 920, height: 660)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: MayhemControlView(store: store).preferredColorScheme(.dark))
        window.center()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = AegisBrandAssets.menuBarIcon
        statusItem.button?.toolTip = "\(productName) · ARAM Mayhem overlay & champ select advisor"
        let tray = NSMenu(); tray.delegate = self
        let open = NSMenuItem(title: "Open Aegis…", action: #selector(showWindow), keyEquivalent: ",")
        open.target = self; tray.addItem(open)
        tray.addItem(.separator())
        let toggle = NSMenuItem(title: "Show Overlay in Game", action: #selector(toggleOverlay(_:)), keyEquivalent: "")
        toggle.target = self; toggle.tag = 1; toggle.state = store.overlayEnabled ? .on : .off; tray.addItem(toggle)
        let toggleItems = NSMenuItem(title: "Show Core Items on Augment Cards", action: #selector(toggleRecommendedItems(_:)), keyEquivalent: "")
        toggleItems.target = self; toggleItems.tag = 6; toggleItems.state = store.showRecommendedItems ? .on : .off; tray.addItem(toggleItems)
        let toggleChampSelect = NSMenuItem(title: "Show Champ Select Pick Advisor", action: #selector(toggleChampSelect(_:)), keyEquivalent: "")
        toggleChampSelect.target = self; toggleChampSelect.tag = 7; toggleChampSelect.state = store.champSelectEnabled ? .on : .off; tray.addItem(toggleChampSelect)
        tray.addItem(.separator())
        let permission = NSMenuItem(title: "Allow Screen Recording for Auto Augments…", action: #selector(allowScreenRecording), keyEquivalent: "")
        permission.target = self; permission.tag = 5; tray.addItem(permission)
        tray.addItem(.separator())
        tray.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = tray

        let preview = CommandLine.arguments.contains("--preview")
        if preview || !UserDefaults.standard.bool(forKey: "mayhemHasShownSetup") {
            UserDefaults.standard.set(true, forKey: "mayhemHasShownSetup")
            showWindow()
        }
        store.start(preview: preview)

        // Drive overlay refresh reactively and run the geometry timer ONLY while Champ Select or a live match is active.
        // Zero CPU wakeups while idle in the menu bar.
        overlayObserver = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.syncOverlayTimer() }
        }
        syncOverlayTimer()
    }

    private var needsLiveOverlayTimer: Bool {
        (store.overlayEnabled && store.isLive) ||
        (store.champSelectEnabled && !store.isLive && store.champSelectAdvice != nil)
    }

    private func syncOverlayTimer() {
        if needsLiveOverlayTimer {
            overlays.update(store)
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: MayhemCadence.overlayInterval, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        if self.needsLiveOverlayTimer {
                            self.overlays.update(self.store)
                        } else {
                            self.syncOverlayTimer()
                        }
                    }
                }
            }
        } else {
            timer?.invalidate()
            timer = nil
            overlays.hideAll()
        }
    }

    @objc func showWindow() { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil) }
    @objc private func toggleOverlay(_ sender: NSMenuItem) { store.overlayEnabled.toggle(); sender.state = store.overlayEnabled ? .on : .off; syncOverlayTimer() }
    @objc private func toggleRecommendedItems(_ sender: NSMenuItem) { store.showRecommendedItems.toggle(); sender.state = store.showRecommendedItems ? .on : .off; overlays.update(store) }
    @objc private func toggleChampSelect(_ sender: NSMenuItem) { store.champSelectEnabled.toggle(); sender.state = store.champSelectEnabled ? .on : .off; store.syncLiveWatchers(); syncOverlayTimer() }
    @objc private func openPairingGuide() { NSWorkspace.shared.open(store.pairingGuideURL) }
    @objc private func showTierImport() { showWindow(); store.showingTierImport = true }
    @objc private func allowScreenRecording() { store.requestPermission() }
    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        store.stop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.autoenablesItems = false
        menu.item(withTag: 1)?.state = store.overlayEnabled ? .on : .off
        menu.item(withTag: 5)?.isHidden = store.permission
        menu.item(withTag: 6)?.state = store.showRecommendedItems ? .on : .off
        menu.item(withTag: 7)?.state = store.champSelectEnabled ? .on : .off
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
}
