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

    private var toStage: [Finding] {
        m.updates.filter { f in
            f.canStage
                && !m.vault.contains {
                    $0.state == "staged" && $0.app.path == f.id && $0.replacement.version == f.release?.version
                }
        }
    }

    private var externalUpdates: [Finding] {
        m.updates.filter { !$0.canStage }
    }

    private var expired: Set<String> {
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
        let c = m.ink
        LazyVStack(alignment: .leading, spacing: 18) {
            if !m.vault.isEmpty || !toStage.isEmpty {
                safetyPipelineStrip
            }

            if !m.vault.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(m.t("已核验的安装包与备份", "Verified packages & backups"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(c.text)
                        Spacer()
                        if !expired.isEmpty {
                            PulseButton(
                                ink: c,
                                title: m.t("清理过期备份", "Review old backups"),
                                icon: "trash",
                                kind: .danger,
                                size: .small
                            ) {
                                cleanup = expired
                                action = "delete"
                            }
                        }
                    }
                    ForEach(m.vault) { b in backupCard(b) }
                }
            }

            if !toStage.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 7) {
                            Text(m.t("可下载核验", "Ready to verify"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(c.text)
                            SemanticPill(
                                text: "\(toStage.count)",
                                foreground: c.verified,
                                background: c.verifiedSoft
                            )
                        }
                        Spacer()
                        PulseButton(
                            ink: c,
                            title: m.t("批量下载核验", "Verify all"),
                            icon: "arrow.down.circle",
                            kind: .primary,
                            size: .small,
                            disabled: m.active != nil || m.installing
                        ) {
                            batch = toStage
                            action = "download"
                        }
                    }
                    ForEach(toStage) { f in transferCard(f) }
                }
            }

            if !externalUpdates.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(m.t("通过原渠道处理", "Use original channel"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(c.text)
                        Spacer()
                        Text(
                            m.t(
                                "App Store、Homebrew 与受管理应用不接管替换",
                                "Managed and store channels stay on their native updater")
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(c.tertiary)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(externalUpdates.enumerated()), id: \.element.id) { index, f in
                            AppRow(f: f)
                            if index < externalUpdates.count - 1 {
                                Rectangle().fill(c.line).frame(height: 1).padding(.leading, 64)
                            }
                        }
                    }
                    .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(c.hairline, lineWidth: 1)
                    )
                    .shadow(color: c.cardShadow, radius: 5, y: 2)
                }
            }

            if m.updates.isEmpty && m.vault.isEmpty {
                EmptyStateView(
                    ink: c,
                    icon: "checkmark.shield",
                    title: m.t("没有待处理更新任务", "No pending tasks"),
                    subtitle: m.t(
                        "完成在线检查后，可核验的独立安装包与历史回滚备份将在此统一调度。",
                        "Verified downloads and rollback backups are managed here after checking.")
                )
            }
        }
        .alert(
            m.t("确认操作", "Confirm"),
            isPresented: Binding(get: { !action.isEmpty }, set: { if !$0 { action = "" } }),
            presenting: action
        ) { kind in
            Button(m.t("取消", "Cancel"), role: .cancel) {}
            Button(m.t("确认", "Confirm"), role: kind == "delete" ? .destructive : nil) {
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
                            "\nDownload and verify only. Installation requires confirmation."
                        )
                )
            } else if kind == "delete" {
                Text(
                    m.t("将删除选中的本地备份，无法撤销。", "Permanently remove selected backups.") + "\n"
                        + m.vault.filter { cleanup.contains($0.id) }.map { $0.app.name + " " + $0.app.version }
                        .joined(separator: "\n")
                )
            } else if let b = selected {
                Text(
                    b.app.path + "\n"
                        + (kind == "restore"
                            ? b.replacement.version + " → " + b.app.version
                            : b.app.version + " → " + b.replacement.version)
                        + m.t(
                            "\n请确认这是未受管理的独立应用。仅交换应用包，无法恢复用户数据或撤销新版数据迁移。",
                            "\nConfirm this is unmanaged. Only the app bundle changes. Data migrations cannot be reversed."
                        )
                )
            }
        }
    }

    private var safetyPipelineStrip: some View {
        let c = m.ink
        return HStack(spacing: 0) {
            pipelineStep(icon: "arrow.down.doc", text: m.t("下载并核验签名", "Download & verify"))
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(
                c.tertiary
            )
            .padding(.horizontal, 10)
            pipelineStep(icon: "power", text: m.t("确认应用正常退出", "Confirm app exit"))
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(
                c.tertiary
            )
            .padding(.horizontal, 10)
            pipelineStep(icon: "arrow.triangle.2.circlepath", text: m.t("留存备份并原子替换", "Backup & atomic swap"))
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(c.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(c.hairline, lineWidth: 1)
        )
    }

    private func pipelineStep(icon: String, text: String) -> some View {
        let c = m.ink
        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(c.accent)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(c.secondary)
        }
    }

    private func remove() {
        guard !m.testing else { return }
        Task {
            do {
                try await Installer.clean(m.home, ids: cleanup)
                m.vault = try await Installer.backups(m.home)
            } catch { m.fail(error) }
        }
    }

    private func transferCard(_ f: Finding) -> some View {
        let c = m.ink
        let isDownloading = m.active == f.id
        let isQueued = m.queue.contains(where: { $0.id == f.id })

        return SurfaceCard(ink: c, padding: 14) {
            HStack(spacing: 12) {
                CleanAppIcon(f: f, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.app.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(c.text)
                    HStack(spacing: 6) {
                        Text(f.app.version)
                            .foregroundStyle(c.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(c.tertiary)
                        Text(f.release?.version ?? "")
                            .foregroundStyle(c.accentText)
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                }

                Spacer()

                if isDownloading || isQueued {
                    HStack(spacing: 6) {
                        PulseButton(ink: c, title: m.t("暂停", "Pause"), kind: .secondary, size: .small) {
                            m.cancel(f.id, pause: true)
                        }
                        PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .ghost, size: .small) {
                            m.cancel(f.id, pause: false)
                        }
                    }
                } else {
                    let buttonLabel =
                        m.paused.contains(f.id)
                        ? m.t("继续", "Resume")
                        : (m.outcomes[f.id] == nil ? m.t("下载核验", "Verify") : m.t("重试", "Retry"))
                    PulseButton(
                        ink: c,
                        title: buttonLabel,
                        icon: m.paused.contains(f.id) ? "play.fill" : "arrow.down.circle",
                        kind: .subtle,
                        size: .regular
                    ) {
                        batch = [f]
                        action = "download"
                    }
                }
            }

            if isDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: m.stageProgress)
                        .progressViewStyle(.linear)
                        .tint(c.accent)
                        .accessibilityLabel(m.t("下载进度", "Download"))
                    HStack {
                        Text(m.t("正在下载并校验安装包…", "Downloading and verifying…"))
                        Spacer()
                        Text("\(Int(m.stageProgress * 100))%")
                            .monospacedDigit()
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.secondary)
                }
            }

            if let text = m.outcomes[f.id] {
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(c.secondary)
            }
        }
    }

    private func backupStateBadge(_ state: String) -> (String, Color, Color) {
        let c = m.ink
        switch state {
        case "staged": return (m.t("已核验 · 待安装", "Verified · Ready"), c.verified, c.verifiedSoft)
        case "installed": return (m.t("已安装 · 可回滚", "Installed · Backup"), c.accentText, c.accentSoft)
        case "restored": return (m.t("已恢复旧包", "Restored"), c.warning, c.warningSoft)
        default: return (state, c.secondary, c.surfaceSubtle)
        }
    }

    private func backupCard(_ b: Backup) -> some View {
        let c = m.ink
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
        let badge = backupStateBadge(b.state)

        return SurfaceCard(ink: c, padding: 14) {
            HStack(alignment: .center, spacing: 12) {
                if let match = m.apps.first(where: { $0.id == b.app.path }) {
                    CleanAppIcon(f: match, size: 36)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(b.app.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(c.text)
                        SemanticPill(text: badge.0, foreground: badge.1, background: badge.2, dot: true)
                    }
                    HStack(spacing: 8) {
                        Text(b.app.version + " → " + b.replacement.version)
                            .monospacedDigit()
                            .foregroundStyle(c.secondary)
                        Text("·").foregroundStyle(c.tertiary)
                        Text(ByteCountFormatter.string(fromByteCount: b.bytes, countStyle: .file))
                            .monospacedDigit()
                            .foregroundStyle(c.secondary)
                        Text("·").foregroundStyle(c.tertiary)
                        Text(DateFormatHelper.stamp(b.when, zh: m.zh))
                            .monospacedDigit()
                            .foregroundStyle(c.tertiary)
                    }
                    .font(.system(size: 12))
                }
                Spacer()
            }

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 8) {
                if ["installed", "staged"].contains(b.state) {
                    if running.isEmpty {
                        let restore = b.state == "installed"
                        PulseButton(
                            ink: c,
                            title: restore ? m.t("恢复旧包", "Restore") : m.t("确认安装", "Install"),
                            icon: restore ? "arrow.uturn.backward" : "checkmark.circle",
                            kind: restore ? .secondary : .primary,
                            size: .small,
                            disabled: m.installing || m.active != nil
                        ) {
                            selected = b
                            action = restore ? "restore" : "apply"
                        }
                        if restore {
                            PulseButton(
                                ink: c,
                                title: m.t("后台启动并检查", "Launch & check"),
                                icon: "play",
                                kind: .subtle,
                                size: .small,
                                disabled: m.installing || m.active != nil
                            ) {
                                m.launch(b)
                            }
                        }
                    } else {
                        SemanticPill(
                            text: m.t("运行中 · 等待退出", "Running · Waiting for exit"),
                            foreground: c.warning,
                            background: c.warningSoft,
                            dot: true
                        )
                        PulseButton(
                            ink: c,
                            title: m.t("请求正常退出", "Request quit"),
                            kind: .secondary,
                            size: .small,
                            disabled: m.installing || m.active != nil
                        ) {
                            if !m.testing {
                                for app in running where app.bundleURL?.path == b.app.path { _ = app.terminate() }
                            }
                        }
                    }
                }
                Spacer()
                if ["installed", "staged", "restored"].contains(b.state) {
                    PulseButton(
                        ink: c,
                        title: m.t("清理", "Remove"),
                        kind: .danger,
                        size: .small,
                        disabled: m.installing || m.active != nil
                    ) {
                        cleanup = [b.id]
                        action = "delete"
                    }
                }
            }
        }
    }
}
