import AppKit
import Carbon.HIToolbox
import SwiftUI
import UpdateRadarCore
import UserNotifications

@main @MainActor struct Launcher {
    static func main() {
        let args = CommandLine.arguments
        let app = NSApplication.shared
        if (args.count == 3 || args.count == 4) && args[1] == "--icons" {
            app.setActivationPolicy(.prohibited)
            let source = args.count == 4 ? URL(fileURLWithPath: args[3]) : nil
            do { try Gallery.icons(URL(fileURLWithPath: args[2]), source: source) } catch {
                print(error)
                exit(1)
            }
            return
        }
        let qa = args.contains("--self-test") || args.contains("--background-test")
        let data =
            qa
            ? FileManager.default.temporaryDirectory.appendingPathComponent("PulseTest-" + UUID().uuidString) : nil
        let home = Home(data)
        if qa, let index = args.firstIndex(of: "--test-config"), args.indices.contains(index + 1) {
            do { try home.restore(Data(contentsOf: URL(fileURLWithPath: args[index + 1]))) } catch {
                print("Test configuration error")
                exit(1)
            }
        }
        let delegate = WindowController(home, testing: qa)
        do { delegate.instance = try home.lock("instance") } catch {
            if !qa {
                DistributedNotificationCenter.default().postNotificationName(
                    .init("org.pulseupdate.show"), object: nil, userInfo: nil, deliverImmediately: true)
            }
            return
        }
        app.setActivationPolicy(qa ? .accessory : .regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class WindowController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate,
    UNUserNotificationCenterDelegate
{
    let m: Desk
    var instance: Lease?
    var window: NSWindow!
    var item: NSStatusItem?
    var popover: NSPopover?
    var statusMenu: NSMenu?
    var timer: Timer?
    var hotkey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var quitting = false

    init(_ home: Home, testing: Bool) {
        m = Desk(home: home)
        m.testing = testing
        super.init()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let login =
            event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == DescType(keyAELaunchedAsLogInItem)
        let selfTest = m.testing && CommandLine.arguments.contains("--self-test")
        let frame = NSRect(x: 0, y: 0, width: 1080, height: 740)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window =
            selfTest
            ? VerificationWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
            : NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: Dashboard().environmentObject(m).ignoresSafeArea())
        host.sizingOptions = []
        window.contentView = host
        window.delegate = self
        window.title = "PulseUpdate"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 840, height: 620)
        window.center()

        if !m.testing {
            if Bundle.main.bundleIdentifier != nil {
                UNUserNotificationCenter.current().delegate = self
            }
            window.setFrameAutosaveName("PulseUpdateMain")
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(show), name: .init("org.pulseupdate.show"), object: nil)
            setupStatusItem()
            installShortcutHandler()
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(exited(_:)), name: NSWorkspace.didTerminateApplicationNotification,
                object: nil)
        }

        m.changed = { [weak self] in self?.update() }
        update()

        if m.testing {
            window.collectionBehavior = [.transient, .ignoresCycle]
            window.order(.below, relativeTo: 0)
        } else if !login {
            show()
        } else {
            NSApp.setActivationPolicy(.accessory)
        }

        m.refresh(online: false)
        Task {
            await m.scanTask?.value
            if selfTest {
                await test()
            } else if !m.testing {
                tick()
            }
        }
    }

    private func setupStatusItem() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusMenu = menu

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "waveform.path.ecg", accessibilityDescription: "PulseUpdate")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        item = statusItem

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        let root = MenuBarPopover(
            onOpenMain: { [weak self] in
                self?.closePopover()
                self?.show()
            },
            onSelectApp: { [weak self] id in
                self?.closePopover()
                self?.m.go(.overview, id)
                self?.show()
            },
            onOpenSettings: { [weak self] in
                self?.closePopover()
                self?.preferences()
            },
            onQuit: { [weak self] in
                self?.closePopover()
                NSApp.terminate(nil)
            }
        )
        .environmentObject(m)
        let controller = NSHostingController(rootView: root)
        controller.sizingOptions = .preferredContentSize
        pop.contentViewController = controller
        popover = pop
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp, let menu = statusMenu, let statusItem = item {
            closePopover()
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let pop = popover, let button = item?.button else { return }
        if pop.isShown {
            pop.performClose(nil)
        } else {
            pop.appearance =
                m.config.appearance == "system" ? nil : NSAppearance(named: m.night ? .darkAqua : .aqua)
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            pop.contentViewController?.view.window?.makeKey()
        }
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    @objc func exited(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundle = app.bundleIdentifier
        else { return }
        let rows = m.apps.filter { $0.app.bundle == bundle && m.config.policy($0.id).afterExit }
        if !rows.isEmpty { Task { await m.notify(rows) } }
        m.objectWillChange.send()
    }

    @objc func woke() {
        Task {
            try? await Task.sleep(for: .seconds(Int.random(in: 5...45)))
            tick()
        }
    }

    func tick() {
        guard !m.testing, m.ready, !m.busy else { return }
        if m.config.automatic && !(m.config.lowPower && ProcessInfo.processInfo.isLowPowerModeEnabled) {
            m.refresh(online: true, due: true)
        } else {
            Task { await m.notify(m.apps) }
        }
    }

    @objc func show() {
        closePopover()
        if !m.testing { NSApp.setActivationPolicy(.regular) }
        if !NSScreen.screens.contains(where: {
            $0.visibleFrame.intersection(window.frame).width > 160
                && $0.visibleFrame.intersection(window.frame).height > 100
        }) {
            window.center()
        }
        if m.testing {
            window.order(.below, relativeTo: 0)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    @objc func preferences() {
        m.go(.settings)
        show()
    }

    @objc func check() { m.refresh(online: true) }
    @objc func focus() { m.change { $0.focus.toggle() } }

    @objc func select(_ sender: NSMenuItem) {
        m.go(.overview, sender.representedObject as? String)
        show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return false
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func windowWillClose(_ n: Notification) { if !m.testing && !quitting { NSApp.setActivationPolicy(.accessory) } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        CommandLine.arguments.contains("--background-test")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if m.installing {
            m.message(m.t("正在切换应用，请稍后退出", "Finish installation before quitting"))
            return .terminateCancel
        }
        if m.active != nil {
            m.download?.cancel()
            m.message(m.t("正在停止下载，请稍后退出", "Stopping download. Quit again shortly."))
            return .terminateCancel
        }
        if quitting { return .terminateNow }
        quitting = true
        closePopover()
        timer?.invalidate()
        m.scanTask?.cancel()
        if m.savesPending > 0 {
            do { try m.home.edit { $0 = m.config } } catch {
                m.fail(error)
                quitting = false
                return .terminateCancel
            }
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ n: Notification) {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
        if let item { NSStatusBar.system.removeStatusItem(item) }
        instance?.unlock()
        if m.testing { try? FileManager.default.removeItem(at: m.home.root) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, _ value: String? = nil) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
            i.representedObject = value
        }
        add(m.t("打开 PulseUpdate", "Open PulseUpdate"), #selector(show))
        if !m.config.privacy {
            let rows = m.updates.filter { !m.config.focus || m.config.watched($0.app) }.sorted {
                m.config.watched($0.app) && !m.config.watched($1.app)
            }
            if !rows.isEmpty { menu.addItem(.separator()) }
            for f in rows.prefix(8) {
                add(
                    (m.config.watched(f.app) ? "★  " : "") + f.app.name + "    " + (f.release?.version ?? ""),
                    #selector(select(_:)), f.id)
            }
        }
        menu.addItem(.separator())
        add(m.busy ? m.t("检查中…", "Checking…") : m.t("立即检查", "Check now"), #selector(check))
        add(m.t("专注模式", "Focus"), #selector(focus))
        menu.items.last?.state = m.config.focus ? .on : .off
        add(m.t("设置…", "Settings…"), #selector(preferences))
        menu.addItem(.separator())
        menu.addItem(
            withTitle: m.t("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ).target = NSApp
    }

    func update() {
        let count = m.updates.filter { !m.config.focus || m.config.watched($0.app) }.count
        item?.button?.title = count == 0 || m.config.privacy ? "" : " \(count)"
        let appAppearance = m.config.appearance == "system" ? nil : NSAppearance(named: m.night ? .darkAqua : .aqua)
        window.appearance = appAppearance
        popover?.appearance = appAppearance
        window.appearance?.performAsCurrentDrawingAppearance { window.contentView?.needsDisplay = true }

        let main = NSMenu()
        let app = NSMenu(title: "PulseUpdate")
        app.addItem(withTitle: m.t("设置…", "Settings…"), action: #selector(preferences), keyEquivalent: ",").target =
            self
        app.addItem(
            withTitle: m.t("退出 PulseUpdate", "Quit PulseUpdate"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app

        let edit = NSMenu(title: m.t("编辑", "Edit"))
        for (name, key, action) in [
            (m.t("剪切", "Cut"), "x", #selector(NSText.cut(_:))),
            (m.t("复制", "Copy"), "c", #selector(NSText.copy(_:))),
            (m.t("粘贴", "Paste"), "v", #selector(NSText.paste(_:))),
            (m.t("全选", "Select All"), "a", #selector(NSText.selectAll(_:))),
        ] {
            edit.addItem(withTitle: name, action: action, keyEquivalent: key)
        }
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit

        let win = NSMenu(title: m.t("窗口", "Window"))
        win.addItem(withTitle: m.t("关闭", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: m.t("显示窗口", "Show window"), action: #selector(show), keyEquivalent: "0").target =
            self
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = win
        NSApp.mainMenu = main

        if m.testing { return }
        if m.config.shortcut && hotkey == nil {
            let id = EventHotKeyID(signature: 0x5075_6C73, id: 17)
            let status = RegisterEventHotKey(
                UInt32(kVK_ANSI_U), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotkey)
            if status != noErr {
                m.message(m.t("快捷键注册失败", "Shortcut unavailable"))
                m.change { $0.shortcut = false }
            }
        } else if !m.config.shortcut, let hotkey {
            UnregisterEventHotKey(hotkey)
            self.hotkey = nil
        }
    }

    func installShortcutHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var id = EventHotKeyID()
                guard
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x5075_6C73
                else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in
                    guard let d = NSApp.delegate as? WindowController else { return }
                    if d.window.isKeyWindow { d.window.orderOut(nil) } else { d.show() }
                }
                return noErr
            }, 1, &spec, nil, &handler)
    }
}
