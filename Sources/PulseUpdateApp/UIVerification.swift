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
                for row in m.apps where row.app.bundle == Catalog.codex {
                    m.change { $0.policies[row.id, default: Policy()].early = true }
                }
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
            guard m.stars.allSatisfy({ settings.policy($0.id).star }) else { throw Problem("Settings persistence") }

            func shot(_ name: String, _ width: Int = 840, _ height: Int = 620) async throws {
                update()
                window.setFrame(NSRect(x: 0, y: 0, width: width, height: height), display: true)
                window.center()
                try await Task.sleep(for: .milliseconds(300))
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
                    contentRect: NSRect(x: 0, y: 0, width: 332, height: 420),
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
                let height = max(220, min(520, Int(ceil(fitting.height))))
                popWin.setFrame(NSRect(x: 0, y: 0, width: 332, height: height), display: true)
                popWin.order(.below, relativeTo: 0)
                try await Task.sleep(for: .milliseconds(200))
                guard let v = popWin.contentView,
                    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
                else { throw Problem("\(name): cannot capture popover") }
                v.cacheDisplay(in: v.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]), png.count > 4000 else {
                    throw Problem("\(name): empty popover render")
                }
                try png.write(to: dir.appendingPathComponent(name + ".png"))
                popWin.orderOut(nil)
                print("PASS", name, 332, height, png.count)
            }

            // Light Chinese: Library (narrow), Overview (wide 3-pane split + clean list), Popover
            m.go(.all)
            try await shot("Library")

            m.go(.overview)
            try await shot("Overview", 1080, 740)

            let sample = m.updates.first(where: { $0.app.bundle == "notion.id" }) ?? m.updates.first ?? m.apps.first
            if let f = sample {
                m.inspect(f.id)
                try await shot("OverviewSplit", 1080, 740)
            }
            try await shotPopover("PopoverLight")

            // Dark Chinese: Watchlist, Narrow Details, Popover Dark
            m.config.appearance = "dark"
            m.go(.stars)
            try await shot("Stars")

            if let f = m.apps.first(where: { $0.app.bundle == "notion.id" }) ?? m.apps.first {
                m.inspect(f.id)
                try await shot("Details")
            }
            try await shotPopover("PopoverDark")

            // Dark English: Sources & Settings
            m.config.language = "en"
            m.go(.sources)
            try await shot("Sources")
            m.go(.settings)
            try await shot("Settings")

            // Light Chinese: Tasks, History, Onboarding Intro
            m.config.appearance = "light"
            m.config.language = "zh"
            m.go(.tasks)
            try await shot("Tasks")
            m.go(.timeline)
            try await shot("History")
            m.step = 1
            try await shot("Intro")
            m.step = 0

            // Render AppIcon preview for visual inspection
            try Gallery.png(
                RadarMark().padding(23),
                size: CGSize(width: 256, height: 256),
                scale: 2,
                at: dir.appendingPathComponent("AppIconPreview.png")
            )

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
