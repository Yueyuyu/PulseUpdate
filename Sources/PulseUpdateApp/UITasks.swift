import AppKit
import SwiftUI
import UpdateRadarCore

extension Desk {
    func startUpgrade(_ f: Finding, autoPrompt: Bool = true) {
        guard !testing else { return }
        if installing {
            message(t("正在安装「\(installingName)」，请稍候…", "Installing \(installingName)…"))
            return
        }
        if quittingAppId != nil {
            message(t("正在等待「\(quittingAppName)」退出…", "Waiting for \(quittingAppName) to quit…"))
            return
        }
        if let staged = stagedBackup(for: f) {
            requestInstall(staged)
            return
        }
        switch f.upgradeMethod {
        case .appStore:
            openAppStoreUpdates()
        case .manual:
            inspect(f.id)
        default:
            let wasBusy = active != nil && active != f.id
            if autoPrompt && f.upgradeMethod.isPackageDownload {
                autoPromptIds.insert(f.id)
            }
            enqueue([f])
            if wasBusy {
                message(t("已将「\(f.app.name)」加入更新队列", "Queued \(f.app.name) for update"))
            }
        }
    }

    func upgradeAllLocal() {
        guard !testing else { return }
        if installing {
            message(t("正在安装「\(installingName)」，请稍候…", "Installing \(installingName)…"))
            return
        }
        if quittingAppId != nil {
            message(t("正在等待「\(quittingAppName)」退出…", "Waiting for \(quittingAppName) to quit…"))
            return
        }
        if active != nil {
            message(t("更新任务正在进行中…", "Updates are already in progress…"))
            return
        }
        let targets = updates.filter { $0.upgradeMethod.isLocalInstall && stagedBackup(for: $0) == nil }
        guard !targets.isEmpty else {
            if let firstStaged = updates.compactMap({ stagedBackup(for: $0) }).first {
                requestInstall(firstStaged)
            }
            return
        }
        enqueue(targets)
        if targets.count > 1 {
            message(t("已开始依次更新 \(targets.count) 个应用", "Started updating \(targets.count) apps"))
        }
    }

    func requestInstall(_ b: Backup) {
        guard !testing else { return }
        if installing {
            message(t("正在安装「\(installingName)」，请稍候…", "Installing \(installingName)…"))
            return
        }
        if quittingAppId != nil {
            message(t("正在等待「\(quittingAppName)」退出…", "Waiting for \(quittingAppName) to quit…"))
            return
        }
        if active != nil {
            message(t("请等待当前更新任务完成后再安装", "Wait for the current update to finish before installing"))
            return
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
            .filter { $0.bundleURL?.path == b.app.path }
        if running.isEmpty {
            pendingInstall = b
        } else {
            quittingAppId = b.app.path
            quittingAppName = b.app.name
            Task {
                defer {
                    quittingAppId = nil
                    quittingAppName = ""
                }
                for app in running { _ = app.terminate() }
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(200))
                    let alive = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
                        .contains { $0.bundleURL?.path == b.app.path && !$0.isTerminated }
                    if !alive {
                        pendingInstall = b
                        return
                    }
                }
                message(
                    t(
                        "「\(b.app.name)」未能自动退出，请手动关闭后再点击立即安装",
                        "Quit \(b.app.name) manually, then click Install"))
            }
        }
    }

    func enqueue(_ list: [Finding]) {
        guard !testing else { return }
        for f in list
        where f.upgradeMethod.canEnqueue && active != f.id && !queue.contains(where: { $0.id == f.id }) {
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
        activeStatus =
            f.upgradeMethod.isPackageDownload
            ? (f.upgradeMethod == .officialDirect
                ? t("正在从官方发布页下载并核验…", "Downloading & verifying official release…")
                : t("正在从官方渠道下载并校验签名…", "Downloading & verifying official package…"))
            : t("正在本地执行官方包管理器更新…", "Running local package manager update…")
        download = Task {
            defer {
                active = nil
                activeStatus = ""
                advance()
            }
            await save?.value
            do {
                try Task.checkCancellation()
                if f.upgradeMethod.isPackageDownload {
                    let b = try await Installer.prepare(
                        f, home, allowSignedDirect: true, allowOfficialDirect: true,
                        progress: { [self] progress in
                            Task { @MainActor in
                                if self.active == f.id,
                                    progress <= 0 || progress >= 1 || abs(progress - self.stageProgress) >= 0.004
                                {
                                    self.stageProgress = progress * 0.85
                                }
                            }
                        },
                        status: { [self] line in
                            Task { @MainActor in
                                if self.active == f.id { self.activeStatus = line }
                            }
                        }
                    )
                    vault.removeAll { $0.id == b.id }
                    vault.insert(b, at: 0)
                    autoPromptIds.remove(f.id)
                    let running = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
                        .contains { $0.bundleURL?.path == b.app.path }
                    if !running {
                        activeStatus = t("已通过核验，正在自动备份旧版并安装…", "Verified. Backing up & installing…")
                        stageProgress = 0.85
                        try await Installer.apply(
                            b.id, home, release: f, restore: false,
                            progress: { [self] value in
                                Task { @MainActor in
                                    if self.active == f.id {
                                        self.stageProgress = 0.85 + value * 0.15
                                    }
                                }
                            },
                            status: { [self] line in
                                Task { @MainActor in
                                    if self.active == f.id { self.activeStatus = line }
                                }
                            }
                        )
                        outcomes[f.id] = nil
                        vault = try await Installer.backups(home)
                        await refreshAfterLocalMutation()
                        message(
                            t(
                                "「\(f.app.name)」已自动安装新版，旧包保留在「备份与恢复」",
                                "Installed \(f.app.name). Previous copy kept in Backups."
                            )
                        )
                    } else {
                        outcomes[f.id] =
                            b.replacement.team.isEmpty
                            ? t("已核验官方发布源与完整性，请退出应用后安装", "Official release verified. Quit app to install.")
                            : t("已通过官方签名核验，请退出应用后安装", "Verified via Apple signature. Quit app to install.")
                        message(
                            t("\(f.app.name) 已核验就绪，请点击「退出并安装」", "\(f.app.name) verified. Click Quit & Install.")
                        )
                    }
                } else {
                    try await Installer.upgradePackageManager(f, home) { [self] line in
                        Task { @MainActor in
                            if self.active == f.id { self.activeStatus = line }
                        }
                    }
                    outcomes[f.id] = nil
                    await refreshAfterLocalMutation()
                    message(
                        t(
                            "\(f.app.name) 已本地更新完成",
                            "\(f.app.name) updated locally"
                        )
                    )
                }
            } catch {
                autoPromptIds.remove(f.id)
                if Task.isCancelled {
                    outcomes[f.id] =
                        paused.contains(f.id)
                        ? t("已暂停，继续时重新下载", "Paused. Resume restarts download.") : t("已取消", "Cancelled")
                } else {
                    let detail = describe(error)
                    outcomes[f.id] = detail
                    message(
                        t("\(f.app.name) 更新失败：\(detail)", "\(f.app.name) update failed: \(detail)"),
                        tone: .error
                    )
                }
            }
        }
    }

    func cancel(_ key: String, pause: Bool) {
        autoPromptIds.remove(key)
        if pause { paused.insert(key) } else { paused.remove(key) }
        if key == active { download?.cancel() }
        queue.removeAll { $0.id == key }
    }

    func confirm(_ b: Backup, _ release: Finding? = nil, restore: Bool = false) {
        guard !testing, !installing, active == nil else { return }
        installing = true
        installingId = b.app.path
        installingBackupId = b.id
        installingName = b.app.name
        installingRestore = restore
        installingProgress = 0.04
        installingStatus =
            restore
            ? t("正在准备恢复旧版应用包…", "Preparing to restore previous bundle…")
            : t("正在校验应用包并准备安装…", "Verifying bundle and preparing installation…")
        Task {
            defer {
                installing = false
                installingId = nil
                installingBackupId = nil
                installingName = ""
                installingStatus = ""
                installingProgress = 0
                installingRestore = false
                advance()
            }
            await save?.value
            do {
                try await Installer.apply(
                    b.id, home, release: release, restore: restore,
                    progress: { [self] value in
                        Task { @MainActor in
                            guard self.installingBackupId == b.id else { return }
                            self.installingProgress = value
                        }
                    },
                    status: { [self] line in
                        Task { @MainActor in
                            guard self.installingBackupId == b.id else { return }
                            self.installingStatus = line
                        }
                    }
                )
                outcomes[b.app.path] = nil
                vault = try await Installer.backups(home)
                await refreshAfterLocalMutation()
                message(
                    restore
                        ? t("已恢复「\(b.app.name)」旧版应用包", "Restored previous \(b.app.name) bundle")
                        : t(
                            "「\(b.app.name)」已安装新版，旧包保留在「备份与恢复」",
                            "Installed \(b.app.name). Previous copy kept in Backups.")
                )
            } catch {
                fail(error)
                vault = (try? await Installer.backups(home)) ?? vault
            }
        }
    }

    func deleteBackups(_ backups: [Backup]) {
        guard !testing, !deletingBackups, !backups.isEmpty else { return }
        let ids = Set(backups.map(\.id))
        deletingBackups = true
        Task {
            defer { deletingBackups = false }
            do {
                try await Installer.clean(home, ids: ids)
                vault = try await Installer.backups(home)
                message(
                    backups.count == 1
                        ? t("已清理「\(backups[0].app.name)」本地备份", "Removed backup for \(backups[0].app.name)")
                        : t("已清理 \(backups.count) 项本地备份", "Removed \(backups.count) local backups")
                )
            } catch { fail(error) }
        }
    }

    func launch(_ b: Backup) {
        guard !testing, launchingBackupId == nil else { return }
        launchingBackupId = b.id
        message(t("正在后台启动 \(b.app.name) 并验证运行状态…", "Launching \(b.app.name) in background to verify…"))
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        Task {
            defer { launchingBackupId = nil }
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
                        : t("未确认启动，请检查恢复选项", "Launch unconfirmed. Review recovery."),
                    tone: ok ? .success : .warning
                )
                try await Radar.saveNote(home, b.app, ok ? "Process alive after 6s" : "Launch unconfirmed")
            } catch { fail(error) }
        }
    }
}

// MARK: - Backups & Recovery Vault View (Zero overlap with Updates Center)

struct TaskList: View {
    @EnvironmentObject var m: Desk

    private var stagedVault: [Backup] { m.vault.filter { $0.state == "staged" } }
    private var historyVault: [Backup] { m.vault.filter { $0.state != "staged" } }
    private var totalBytes: Int64 { m.vault.reduce(0) { $0 + $1.bytes } }
    private var staleStaged: [Backup] {
        stagedVault.filter { b in
            m.apps.first(where: { $0.id == b.app.path }).map { !b.matchesStaged($0) } == true
        }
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
            safetyPipelineStrip

            // Live active download/upgrade card if running
            if let activeId = m.active, let activeFinding = m.apps.first(where: { $0.id == activeId }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(m.t("正在进行", "In progress"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(c.text)
                    activeCard(activeFinding)
                }
            }

            // Staged verified packages awaiting confirmation
            if !stagedVault.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 7) {
                            Text(m.t("已核验 · 待安装", "Verified & ready to install"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(c.text)
                            SemanticPill(
                                text: "\(stagedVault.count)", foreground: c.verified, background: c.verifiedSoft)
                        }
                        Spacer()
                        if !staleStaged.isEmpty {
                            PulseButton(
                                ink: c,
                                title: m.deletingBackups
                                    ? m.t("清理中…", "Cleaning…")
                                    : m.t(
                                        "清理过期暂存包 (\(staleStaged.count))",
                                        "Clean outdated (\(staleStaged.count))"
                                    ),
                                icon: "trash",
                                kind: .danger,
                                size: .small,
                                disabled: m.installing || m.active != nil || m.deletingBackups,
                                loading: m.deletingBackups
                            ) {
                                m.pendingDeleteBackups = staleStaged
                            }
                        }
                    }
                    ForEach(stagedVault) { b in backupCard(b) }
                }
            }

            // Installed / Restored rollback backups
            if !historyVault.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 8) {
                            Text(m.t("可回滚的旧版应用包", "Rollback backups"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(c.text)
                            Text(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(c.secondary)
                        }
                        Spacer()
                        if !expired.isEmpty {
                            PulseButton(
                                ink: c,
                                title: m.deletingBackups
                                    ? m.t("清理中…", "Cleaning…") : m.t("清理过期备份", "Clean expired"),
                                icon: "trash",
                                kind: .danger,
                                size: .small,
                                loading: m.deletingBackups
                            ) {
                                m.pendingDeleteBackups = m.vault.filter { expired.contains($0.id) }
                            }
                        }
                    }
                    ForEach(historyVault) { b in backupCard(b) }
                }
            }

            if m.vault.isEmpty && m.active == nil && m.queue.isEmpty {
                EmptyStateView(
                    ink: c,
                    icon: "archivebox",
                    title: m.t("尚无暂存包或旧版备份", "No staged packages or backups"),
                    subtitle: m.t(
                        "在「更新中心」点击更新后，已通过签名核验的新包和替换留存的旧版应用包将统一托管在这里，随时可一键回滚或清理空间。",
                        "Verified downloads and rollback copies created from Updates appear here for one-click restore or cleanup."
                    ),
                    actionTitle: m.t("前往更新中心", "Go to Updates"),
                    actionIcon: "arrow.down.circle"
                ) {
                    m.go(.overview)
                }
            }
        }
    }

    private var safetyPipelineStrip: some View {
        let c = m.ink
        return HStack(spacing: 0) {
            pipelineStep(icon: "checkmark.shield", text: m.t("官方直链与苹果签名核验", "Official download & signature check"))
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(
                c.tertiary
            )
            .padding(.horizontal, 10)
            pipelineStep(icon: "power", text: m.t("退出旧版应用", "Quit running app"))
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(
                c.tertiary
            )
            .padding(.horizontal, 10)
            pipelineStep(
                icon: "arrow.uturn.backward.circle", text: m.t("原子替换并留存旧包回滚", "Atomic swap with rollback vault"))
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

    private func activeCard(_ f: Finding) -> some View {
        let c = m.ink
        return SurfaceCard(ink: c, padding: 14) {
            HStack(spacing: 12) {
                CleanAppIcon(f: f, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.app.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(c.text)
                    Text(m.activeStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if f.upgradeMethod.isPackageDownload {
                    PulseButton(ink: c, title: m.t("暂停", "Pause"), kind: .secondary, size: .small) {
                        m.cancel(f.id, pause: true)
                    }
                }
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .ghost, size: .small) {
                    m.cancel(f.id, pause: false)
                }
            }
            ActivityProgressBar(
                ink: c,
                value: f.upgradeMethod.isPackageDownload && m.stageProgress > 0 ? m.stageProgress : nil,
                tint: c.accent,
                height: 4
            )
        }
    }

    private func backupStateBadge(_ state: String) -> (String, Color, Color) {
        let c = m.ink
        switch state {
        case "staged": return (m.t("已核验 · 待安装", "Verified · Ready"), c.verified, c.verifiedSoft)
        case "installed": return (m.t("已安装 · 可回滚", "Installed · Rollback"), c.accentText, c.accentSoft)
        case "restored": return (m.t("已恢复旧包", "Restored"), c.warning, c.warningSoft)
        default: return (state, c.secondary, c.surfaceSubtle)
        }
    }

    private func backupCard(_ b: Backup) -> some View {
        let c = m.ink
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: b.app.bundle)
            .filter { $0.bundleURL?.path == b.app.path }
        let matchedFinding = m.apps.first(where: { $0.id == b.app.path })
        let isStaleStaged = b.state == "staged" && matchedFinding.map { !b.matchesStaged($0) } == true
        let badge = backupStateBadge(b.state)
        let isInstallingThis = m.installingBackupId == b.id
        let isQuittingThis = m.quittingAppId == b.app.path && b.state == "staged"
        let isLaunchingThis = m.launchingBackupId == b.id

        return SurfaceCard(ink: c, padding: 14) {
            HStack(alignment: .center, spacing: 12) {
                if let match = matchedFinding {
                    CleanAppIcon(f: match, size: 36)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(b.app.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(c.text)
                        if isInstallingThis {
                            SemanticPill(
                                text: m.installingRestore ? m.t("正在恢复", "Restoring") : m.t("正在安装", "Installing"),
                                foreground: c.verified,
                                background: c.verifiedSoft,
                                dot: true
                            )
                        } else if isQuittingThis {
                            SemanticPill(
                                text: m.t("正在退出应用", "Quitting app"),
                                foreground: c.accentText,
                                background: c.accentSoft,
                                dot: true
                            )
                        } else if isStaleStaged {
                            SemanticPill(
                                text: m.t("暂存包已过期", "Staged package outdated"),
                                foreground: c.warning,
                                background: c.warningSoft,
                                dot: true
                            )
                        } else {
                            SemanticPill(text: badge.0, foreground: badge.1, background: badge.2, dot: true)
                        }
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

            if isInstallingThis {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(
                        ink: c,
                        value: m.installingProgress > 0 ? m.installingProgress : nil,
                        tint: c.verifiedSolid,
                        height: 4
                    )
                    HStack {
                        Text(m.installingStatus)
                            .lineLimit(1)
                        Spacer()
                        if m.installingProgress > 0 {
                            Text("\(Int(min(100, (m.installingProgress * 100).rounded())))%")
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.secondary)
                }
            } else if isQuittingThis {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 4)
                    Text(m.t("正在请求退出 \(b.app.name)，退出后将弹出安装确认…", "Quitting \(b.app.name) before confirmation…"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                }
            }

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 8) {
                if b.state == "staged" {
                    if isStaleStaged {
                        if let match = matchedFinding, match.upgradeMethod.isLocalInstall {
                            PulseButton(
                                ink: c,
                                title: m.t("重新下载新版", "Download latest"),
                                icon: "arrow.down.circle",
                                kind: .subtle,
                                size: .small,
                                disabled: m.installing || m.active != nil || m.quittingAppId != nil
                            ) {
                                m.startUpgrade(match)
                            }
                        }
                        if let latest = matchedFinding?.release?.version, !latest.isEmpty {
                            Text(m.t("官方已发布 \(latest)", "Latest is \(latest)"))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(c.secondary)
                        }
                    } else {
                        PulseButton(
                            ink: c,
                            title: isInstallingThis
                                ? m.t("安装中…", "Installing…")
                                : (isQuittingThis
                                    ? m.t("退出中…", "Quitting…")
                                    : (running.isEmpty
                                        ? m.t("立即安装", "Install now") : m.t("退出并安装", "Quit & install"))),
                            icon: "checkmark.circle.fill",
                            kind: .ready,
                            size: .small,
                            disabled: (m.installing && !isInstallingThis) || m.active != nil
                                || (m.quittingAppId != nil && !isQuittingThis),
                            loading: isInstallingThis || isQuittingThis
                        ) {
                            m.requestInstall(b)
                        }
                    }
                } else if b.state == "installed" {
                    if running.isEmpty {
                        PulseButton(
                            ink: c,
                            title: isInstallingThis ? m.t("恢复中…", "Restoring…") : m.t("恢复旧包", "Restore"),
                            icon: "arrow.uturn.backward",
                            kind: .secondary,
                            size: .small,
                            disabled: (m.installing && !isInstallingThis) || m.active != nil,
                            loading: isInstallingThis
                        ) {
                            m.pendingRestore = b
                        }
                        PulseButton(
                            ink: c,
                            title: isLaunchingThis ? m.t("启动检测中…", "Verifying…") : m.t("后台启动并检查", "Launch & check"),
                            icon: "play",
                            kind: .subtle,
                            size: .small,
                            disabled: m.installing || m.active != nil
                                || (m.launchingBackupId != nil && !isLaunchingThis),
                            loading: isLaunchingThis
                        ) {
                            m.launch(b)
                        }
                    } else {
                        SemanticPill(
                            text: m.t("运行中 · 退出后可回滚", "Running · Quit to restore"),
                            foreground: c.warning,
                            background: c.warningSoft,
                            dot: true
                        )
                    }
                }
                Spacer()
                if ["installed", "staged", "restored"].contains(b.state) {
                    PulseButton(
                        ink: c,
                        title: m.t("清理", "Remove"),
                        kind: .danger,
                        size: .small,
                        disabled: m.installing || m.active != nil || m.deletingBackups
                    ) {
                        m.pendingDeleteBackups = [b]
                    }
                }
            }
        }
    }
}
