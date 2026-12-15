import AppKit
import SwiftUI
import UpdateRadarCore

extension Desk {
    func enqueue(_ list: [Finding]) {
        guard !testing else { return }
        for f in list where f.canStage && active != f.id && !queue.contains(where: { $0.id == f.id }) {
            paused.remove(f.id)
            outcomes[f.id] = nil
            queue.append(f)
        }
        advance()
    }
    func advance() {
        guard active == nil, !installing, !queue.isEmpty else { return }
        let f = queue.removeFirst()
        active = f.id
        stageProgress = 0
        download = Task {
            defer {
                active = nil
                advance()
            }
            await save?.value
            do {
                try Task.checkCancellation()
                let b = try await Installer.prepare(f, home) { [self] progress in
                    Task { @MainActor in
                        if self.active == f.id, progress - self.stageProgress > 0.005 {
                            self.stageProgress = progress
                        }
                    }
                }
                vault.removeAll { $0.id == b.id }
                vault.insert(b, at: 0)
                outcomes[f.id] = t("已核验，等待确认", "Verified. Awaiting confirmation.")
            } catch {
                outcomes[f.id] =
                    Task.isCancelled
                    ? (paused.contains(f.id)
                        ? t("已暂停，继续时重新下载", "Paused. Resume restarts download.") : t("已取消", "Cancelled"))
                    : error.localizedDescription
            }
        }
    }
    func cancel(_ key: String, pause: Bool) {
        if pause { paused.insert(key) } else { paused.remove(key) }
        if key == active { download?.cancel() }
        queue.removeAll { $0.id == key }
    }
    func confirm(_ b: Backup, _ release: Finding? = nil, restore: Bool = false) {
        guard !testing, !installing, active == nil else { return }
        installing = true
        Task {
            defer {
                installing = false
                advance()
            }
            await save?.value
            do {
                try await Installer.apply(b.id, home, release: release, restore: restore)
                outcomes[b.app.path] = nil
                vault = try await Installer.backups(home)
                refresh(online: false)
                message(t("已切换，等待启动验证", "Replaced. Launch not yet verified."))
            } catch {
                fail(error)
                vault = (try? await Installer.backups(home)) ?? vault
            }
        }
    }
    func launch(_ b: Backup) {
        guard !testing else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        Task {
            do {
                let instance = try await NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: b.app.path), configuration: config)
                try await Task.sleep(for: .seconds(6))
                let ok =
                    !instance.isTerminated && instance.bundleURL?.path == b.app.path
                    && instance.bundleIdentifier == b.app.bundle
                message(
                    ok
                        ? t("进程在运行，请确认功能正常", "Process is alive. Verify functionality.")
                        : t("未确认启动，请检查恢复选项", "Launch unconfirmed. Review recovery."))
                try await Radar.saveNote(home, b.app, ok ? "Process alive after 6s" : "Launch unconfirmed")
            } catch { fail(error) }
        }
    }
}

struct TaskList: View {
    @EnvironmentObject var m: Desk
    @LocalState private var action = ""
    @LocalState private var selected: Backup?
    @LocalState private var cleanup = Set<String>()
    @LocalState private var batch = [Finding]()
    var toStage: [Finding] {
        m.updates.filter { f in
            f.canStage
                && !m.vault.contains {
                    $0.state == "staged" && $0.app.path == f.id && $0.replacement.version == f.release?.version
                }
        }
    }
    var expired: Set<String> {
        var used: Int64 = 0
        var ids = Set<String>()
        for b in m.vault.sorted(by: { $0.when > $1.when }) where ["installed", "restored"].contains(b.state) {
            used += b.bytes
            if Date().timeIntervalSince(b.when) > Double(m.config.backupDays) * 86400
                || used > Int64(m.config.backupGB) * 1_000_000_000
            {
                ids.insert(b.id)
            }
        }
        return ids
    }
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 13) {
            if !m.vault.isEmpty {
                HStack {
                    Text(m.t("已验证的包与备份", "Verified packages & backups")).font(.headline)
                    Spacer()
                    if !expired.isEmpty {
                        Button(m.t("审核过期备份", "Review old backups")) {
                            cleanup = expired
                            action = "delete"
                        }
                    }
                }
                ForEach(m.vault) { b in backup(b) }
            }
            if !toStage.isEmpty {
                HStack {
                    Text(m.t("等待下载验证", "Ready to verify")).font(.headline)
                    Spacer()
                    Button(m.t("批量下载验证", "Verify all")) {
                        batch = toStage
                        action = "download"
                    }.disabled(m.active != nil || m.installing)
                }
                ForEach(toStage) { f in transfer(f) }
            }
            if m.updates.contains(where: { !$0.canStage }) {
                Text(m.t("通过原渠道处理", "Use original channel")).font(.headline).padding(.top, 6)
            }
            ForEach(m.updates.filter { !$0.canStage }) { f in
                AppRow(f: f)
                Divider()
            }
            if m.updates.isEmpty && m.vault.isEmpty {
                Empty(
                    icon: "checkmark.circle", title: m.t("没有待处理任务", "No pending tasks"),
                    sub: m.t("检查后在此管理更新。", "Check for updates to begin."))
            }
        }.padding(.top, 12)
            .alert(
                m.t("确认操作", "Confirm"),
                isPresented: Binding(get: { !action.isEmpty }, set: { if !$0 { action = "" } }), presenting: action
            ) { kind in
                Button(m.t("取消", "Cancel"), role: .cancel) {}
                Button(m.t("确认", "Confirm")) {
                    if kind == "download" { m.enqueue(batch) }
                    if kind == "delete" { remove() }
                    if let b = selected, kind == "apply" || kind == "restore" {
                        m.confirm(b, m.apps.first { $0.id == b.app.path }, restore: kind == "restore")
                    }
                }
            } message: { kind in
                if kind == "download" {
                    Text(
                        batch.map { $0.app.name + "  " + ($0.release?.version ?? "") }.joined(separator: "\n")
                            + m.t(
                                "\n仅下载并验证，替换前将单独确认。",
                                "\nDownload and verify only. Installation requires confirmation."))
                } else if kind == "delete" {
                    Text(
                        m.t("将删除选中的本地备份，无法撤销。", "Permanently remove selected backups.") + "\n"
                            + m.vault.filter { cleanup.contains($0.id) }.map { $0.app.name + " " + $0.app.version }
                            .joined(separator: "\n"))
                } else if let b = selected {
                    Text(
                        b.app.path + "\n"
                            + (kind == "restore"
                                ? b.replacement.version + " → " + b.app.version
                                : b.app.version + " → " + b.replacement.version)
                            + m.t(
                                "\n请确认这是未受管理的独立应用。仅交换应用包，无法恢复用户数据或撤销新版数据迁移。",
                                "\nConfirm this is unmanaged. Only the app bundle changes. Data migrations cannot be reversed."
                            ))
                }
            }
    }
    func remove() {
        guard !m.testing else { return }
        Task {
            do {
                try await Installer.clean(m.home, ids: cleanup)
                m.vault = try await Installer.backups(m.home)
            } catch { m.fail(error) }
        }
    }
    func transfer(_ f: Finding) -> some View {
        Surface {
            HStack {
                Glyph(f: f, size: 34)
                Text(f.app.name).bold()
                Text(f.release?.version ?? "").foregroundStyle(m.ink.green)
                Spacer()
                if m.active == f.id || m.queue.contains(where: { $0.id == f.id }) {
                    Button(m.t("暂停", "Pause")) { m.cancel(f.id, pause: true) }
                    Button(m.t("取消", "Cancel")) { m.cancel(f.id, pause: false) }
                } else {
                    Button(
                        m.paused.contains(f.id)
                            ? m.t("继续", "Resume")
                            : m.outcomes[f.id] == nil ? m.t("下载验证", "Verify") : m.t("重试", "Retry")
                    ) {
                        batch = [f]
                        action = "download"
                    }
                }
            }
            if m.active == f.id { ProgressView(value: m.stageProgress).accessibilityLabel(m.t("下载进度", "Download")) }
            if let text = m.outcomes[f.id] { Text(text).font(.callout).foregroundStyle(m.ink.secondary) }
        }
    }
    func backup(_ b: Backup) -> some View {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
        return Surface {
            HStack {
                Text(b.app.name + "  " + b.app.version + " → " + b.replacement.version).bold()
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: b.bytes, countStyle: .file)).foregroundStyle(
                    m.ink.secondary)
            }
            Text(b.when.formatted() + "   ·   " + b.state).foregroundStyle(m.ink.secondary)
            HStack {
                if ["installed", "staged"].contains(b.state) {
                    if running.isEmpty {
                        let restore = b.state == "installed"
                        Button(restore ? m.t("恢复旧包", "Restore") : m.t("确认安装", "Install")) {
                            selected = b
                            action = restore ? "restore" : "apply"
                        }
                        if restore { Button(m.t("后台启动并检查", "Launch and check")) { m.launch(b) } }
                    } else {
                        Text(m.t("等待退出", "Waiting for exit"))
                        Button(m.t("请求正常退出", "Request quit")) {
                            if !m.testing {
                                for app in running where app.bundleURL?.path == b.app.path { _ = app.terminate() }
                            }
                        }
                    }
                }
                Spacer()
                if ["installed", "staged", "restored"].contains(b.state) {
                    Button(m.t("清理", "Remove")) {
                        cleanup = [b.id]
                        action = "delete"
                    }
                }
            }.disabled(m.installing || m.active != nil)
        }
    }
}
