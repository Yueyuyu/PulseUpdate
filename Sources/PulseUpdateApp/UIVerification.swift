import AppKit
import SwiftUI
import UpdateRadarCore

// Keep the requested test viewport even when the runner's visible screen is shorter.
final class VerificationWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

extension WindowController {
    func test() async {
        do {
            let args = CommandLine.arguments
            let output = args.firstIndex(of: "--output").flatMap {
                args.indices.contains($0 + 1) ? args[$0 + 1] : nil
            }
            let dir = output.map { URL(fileURLWithPath: $0) } ?? m.home.root
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == appVersion
            else { throw Problem("Version mismatch") }
            let online = args.contains("--online")
            if online {
                m.refresh(online: true)
                await m.scanTask?.value
            }
            guard m.alert.isEmpty else { throw Problem(m.alert) }
            m.toast = ""
            m.config.language = "zh"
            m.config.appearance = "light"
            for row in m.apps where [Catalog.codex, "notion.id", "com.google.antigravity"].contains(row.app.bundle)
            { m.star(row.id) }
            await m.save?.value
            let settings = try m.home.settings()
            guard m.stars.allSatisfy({ settings.watched($0.app) }) else { throw Problem("Settings persistence") }

            func shot(_ name: String, _ width: Int = 840, _ height: Int = 620) async throws {
                update()
                window.setFrame(NSRect(x: 0, y: 0, width: width, height: height), display: true)
                window.center()
                try await Task.sleep(for: .milliseconds(280))
                guard let v = window.contentView else { throw Problem("\(name): missing content view") }
                guard v.bounds.size == CGSize(width: width, height: height) else {
                    throw Problem("\(name): expected \(width)x\(height), measured \(v.bounds.size)")
                }
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else {
                    throw Problem("\(name): cannot capture \(v.bounds.size)")
                }
                v.cacheDisplay(in: v.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]), png.count > 7000 else {
                    throw Problem("Empty render")
                }
                try png.write(to: dir.appendingPathComponent(name + ".png"))
                print("PASS", name, width, height, png.count)
            }

            func shotPopover(_ name: String) async throws {
                let popWin = VerificationWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 356, height: 420),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                let root = MenuBarPopover(
                    onOpenMain: {}, onSelectApp: { _ in }, onOpenSettings: {}, onQuit: {}
                ).environmentObject(m)
                let host = NSHostingView(rootView: root)
                popWin.contentView = host
                popWin.appearance = NSAppearance(named: m.night ? .darkAqua : .aqua)
                let fitting = host.fittingSize
                let height = max(180, min(520, Int(ceil(fitting.height))))
                popWin.setFrame(NSRect(x: 0, y: 0, width: 356, height: height), display: true)
                popWin.order(.below, relativeTo: 0)
                try await Task.sleep(for: .milliseconds(180))
                guard let v = popWin.contentView,
                    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
                else { throw Problem("\(name): cannot capture popover") }
                v.cacheDisplay(in: v.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]), png.count > 4000 else {
                    throw Problem("\(name): empty popover render")
                }
                try png.write(to: dir.appendingPathComponent(name + ".png"))
                popWin.orderOut(nil)
                print("PASS", name, 356, height, png.count)
            }

            // 1. Library (narrow + wide split with non-comparable/warning app if present)
            m.go(.all)
            try await shot("Library")
            if let warnApp = m.apps.first(where: { $0.status == .unknown }) ?? m.apps.first {
                m.inspect(warnApp.id)
                try await shot("LibrarySplit", 1080, 740)
            }

            // 2. Overview + 3-pane split + Inspector all 3 tabs
            m.go(.overview)
            try await shot("Overview", 1080, 740)

            let sample = m.updates.first(where: { $0.app.bundle == "notion.id" }) ?? m.updates.first ?? m.apps.first
            if let f = sample {
                m.inspect(f.id)
                try await shot("OverviewSplit", 1080, 740)
                m.inspectorTab = 1
                try await shot("InspectorSources", 1080, 740)
                m.config.appearance = "dark"
                m.inspectorTab = 2
                try await shot("InspectorPolicy", 1080, 740)
                m.config.appearance = "light"
                m.inspectorTab = 0
            }
            try await shotPopover("PopoverLight")

            // 3. Dark Chinese: Watchlist, Narrow Details, Popover Dark & Privacy
            m.config.appearance = "dark"
            m.go(.stars)
            try await shot("Stars")

            if let f = m.apps.first(where: { $0.app.bundle == "notion.id" }) ?? m.apps.first {
                m.inspect(f.id)
                try await shot("Details")
            }
            try await shotPopover("PopoverDark")

            m.config.privacy = true
            try await shotPopover("PopoverPrivacy")
            m.config.privacy = false

            // 4. Dark English: Sources & Settings General
            m.config.language = "en"
            m.go(.sources)
            try await shot("Sources")
            m.go(.settings)
            m.tab = 0
            try await shot("Settings")

            // 5. All Settings tabs: Checks (expanded quiet hours), Network (custom proxy + sync), Data
            m.config.appearance = "light"
            m.config.language = "zh"
            m.go(.settings)
            m.tab = 1
            m.config.quiet = true
            try await shot("SettingsChecks")
            m.config.quiet = false

            m.tab = 2
            m.config.proxy = "custom"
            m.config.sync = true
            try await shot("SettingsNetwork")
            m.config.proxy = "system"
            m.config.sync = false

            m.config.appearance = "dark"
            m.tab = 3
            try await shot("SettingsData")

            // 6. Light Chinese: Tasks, History, Onboarding all 3 steps
            m.config.appearance = "light"
            m.go(.tasks)
            try await shot("Tasks")
            m.go(.timeline)
            try await shot("History")

            m.step = 1
            try await shot("Intro")
            m.step = 2
            try await shot("IntroStep2")
            m.step = 3
            try await shot("IntroStep3")
            m.step = 0

            // 6b. Custom Modals (Install Confirm Light/Dark, Restore Confirm, Delete Backups, Attention) & Live Progress States
            m.config.appearance = "light"
            m.config.language = "zh"
            m.go(.overview)
            let modalBase =
                m.updates.first(where: { $0.app.bundle == Catalog.codex })
                ?? m.updates.first
                ?? m.apps.first
            if let f = modalBase {
                var repl = f.app
                repl.version = f.release?.version ?? "26.1212.41233"
                let mockBackup = Backup(
                    id: UUID().uuidString, app: f.app, replacement: repl, when: Date(), bytes: 258_420_000,
                    state: "staged")

                // Checking live progress banner
                m.busy = true
                m.scanOnline = true
                m.scanCompleted = 14
                m.scanTotal = 38
                m.scanStatus = "正在核对 Visual Studio Code…"
                try await shot("CheckingProgress", 1080, 740)
                m.busy = false
                m.scanOnline = false
                m.scanCompleted = 0
                m.scanTotal = 0
                m.scanStatus = ""

                // Installing live progress banner + inline row progress
                m.installing = true
                m.installingId = f.id
                m.installingBackupId = mockBackup.id
                m.installingName = f.app.name
                m.installingProgress = 0.54
                m.installingStatus = "正在核验 Apple 签名与公证…"
                try await shot("InstallingProgress", 1080, 740)
                m.installing = false
                m.installingId = nil
                m.installingBackupId = nil
                m.installingName = ""
                m.installingProgress = 0
                m.installingStatus = ""

                // Install confirm modal (Light & Dark)
                m.pendingInstall = mockBackup
                try await shot("InstallConfirmLight", 1080, 740)
                m.config.appearance = "dark"
                try await shot("InstallConfirmDark", 1080, 740)
                m.pendingInstall = nil

                // Restore confirm modal (Light)
                m.config.appearance = "light"
                m.pendingRestore = mockBackup
                try await shot("RestoreConfirmLight", 1080, 740)
                m.pendingRestore = nil

                // Delete backups modal (Light)
                m.pendingDeleteBackups = [mockBackup]
                try await shot("DeleteBackupsLight", 1080, 740)
                m.pendingDeleteBackups = nil

                // Attention modal (Light)
                m.prompt(
                    "系统通知此前已被关闭。请在「系统设置 → 通知 → PulseUpdate」中手动开启。",
                    actionTitle: "打开通知设置",
                    url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                )
                try await shot("AttentionModalLight", 1080, 740)
                m.clearAlert()
            }

            // 7. Subscription Catalog Picker preview (Light & Dark)
            func shotPicker(_ name: String) async throws {
                let win = VerificationWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 368, height: 420),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                let host = NSHostingView(
                    rootView: SubscriptionCatalogPopover(onClose: {}).environmentObject(m))
                win.contentView = host
                win.appearance = NSAppearance(named: m.night ? .darkAqua : .aqua)
                win.setFrame(NSRect(x: 0, y: 0, width: 368, height: 420), display: true)
                win.order(.below, relativeTo: 0)
                try await Task.sleep(for: .milliseconds(200))
                guard let v = win.contentView,
                    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
                else { throw Problem("\(name): cannot capture picker") }
                v.cacheDisplay(in: v.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]), png.count > 4000 else {
                    throw Problem("\(name): empty picker render")
                }
                try png.write(to: dir.appendingPathComponent(name + ".png"))
                win.orderOut(nil)
                print("PASS", name, 368, 420, png.count)
            }
            m.config.appearance = "light"
            try await shotPicker("SubscriptionPickerLight")
            m.config.appearance = "dark"
            try await shotPicker("SubscriptionPickerDark")
            m.config.appearance = "light"

            // 8. AppIcon previews (hero 512px + multi-size contact sheet on light/dark)
            try Gallery.png(
                RadarMark().padding(23),
                size: CGSize(width: 256, height: 256),
                scale: 2,
                at: dir.appendingPathComponent("AppIconPreview.png")
            )
            let sheet = HStack(spacing: 0) {
                HStack(spacing: 16) {
                    RadarMark().frame(width: 96, height: 96)
                    RadarMark().frame(width: 48, height: 48)
                    RadarMark().frame(width: 28, height: 28)
                    RadarMark().frame(width: 16, height: 16)
                }
                .padding(24)
                .background(Color(rgb: 0xF7F8FB))
                HStack(spacing: 16) {
                    RadarMark().frame(width: 96, height: 96)
                    RadarMark().frame(width: 48, height: 48)
                    RadarMark().frame(width: 28, height: 28)
                    RadarMark().frame(width: 16, height: 16)
                }
                .padding(24)
                .background(Color(rgb: 0x12151A))
            }
            try Gallery.png(
                sheet,
                size: CGSize(width: 570, height: 144),
                scale: 2,
                at: dir.appendingPathComponent("AppIconSizes.png")
            )

            guard Desk.inferToastTone("CuaDriver 更新失败：Could not reach cua.ai") == .error,
                Desk.inferToastTone("CuaDriver update failed: Connection refused") == .error,
                Desk.inferToastTone("未确认启动，请检查恢复选项") == .warning,
                Desk.inferToastTone("正在安装「CuaDriver」，请稍候…") == .info,
                Desk.inferToastTone("CuaDriver 已本地更新完成") == .success
            else { throw Problem("Toast tone inference mismatch") }
            m.config.appearance = "light"
            m.go(.overview)
            m.toastTone = .error
            m.toast =
                "CuaDriver 更新失败：连接上游更新源被拒绝（Could not check for updates: Could not reach cua.ai: io: Connection refused. Check your network, DNS, proxy or TLS settings and try again.），请检查当前代理节点状态后重试。"
            try await shot("ErrorToast", 1080, 740)
            m.toast = ""

            window.performClose(nil)
            guard !window.isVisible else { throw Problem("Close failed") }
            let menu = NSMenu()
            menuNeedsUpdate(menu)
            menu.performActionForItem(at: 0)
            guard window.isVisible else { throw Problem("Reopen failed") }
            print("PASS reopen, settings, menu, metadata")
            NSApp.terminate(nil)
        } catch {
            print("FAIL", error)
            try? FileManager.default.removeItem(at: m.home.root)
            exit(1)
        }
    }
}
