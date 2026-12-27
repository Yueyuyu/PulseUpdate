import AppKit
import SwiftUI
import UpdateRadarCore

// MARK: - Wide-Window Right Inspector Pane

struct InspectorPane: View {
    @EnvironmentObject var m: Desk
    let f: Finding

    var body: some View {
        let c = m.ink
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(m.t("应用详情", "Inspector"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(c.secondary)
                Spacer()
                let isCheckingThis = m.busy && (m.checkingAppId == nil || m.checkingAppId == f.id)
                SymbolButton(
                    ink: c,
                    sign: "arrow.clockwise",
                    hint: m.t("检查此应用", "Check this app"),
                    size: 26,
                    loading: isCheckingThis
                ) {
                    m.refresh(online: true, only: f.id)
                }
                .disabled(m.busy && !isCheckingThis)

                SymbolButton(
                    ink: c,
                    sign: m.config.watched(f.app) ? "star.fill" : "star",
                    hint: m.t("关注", "Watch"),
                    active: m.config.watched(f.app),
                    size: 26
                ) {
                    m.star(f.id)
                }

                SymbolButton(
                    ink: c,
                    sign: "xmark",
                    hint: m.t("关闭详情", "Close inspector"),
                    size: 26
                ) {
                    m.inspect(nil)
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .background(c.inspectorGround)
            .overlay(alignment: .bottom) { Rectangle().fill(c.line).frame(height: 1) }
            .zIndex(10)

            ScrollView {
                Inspector(f: f, embedded: true)
                    .padding(16)
            }
            .scrollClipDisabled(false)
            .clipped()
            .background(c.inspectorGround)
            .zIndex(1)
        }
        .clipped()
    }
}

// MARK: - Inspector Detail Content

struct Inspector: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var embedded: Bool = false

    private var p: Policy { m.config.policy(f.id) }
    private var c: Ink { m.ink }

    private var hasUpdate: Bool {
        !m.isHeldOrPaused(f) && [.available, .published].contains(f.status) && !f.outdated && f.release != nil
    }

    private var isWarning: Bool {
        f.outdated || [.failed, .unknown, .conflict, .withdrawn, .incompatible].contains(f.status)
    }

    private var adviceTone: (Color, Color, String) {
        if isWarning { return (c.warning, c.warningSoft, "exclamationmark.triangle.fill") }
        if f.release?.security == true { return (c.danger, c.dangerSoft, "shield.lefthalf.filled") }
        if f.upgradeMethod.isLocalInstall { return (c.verified, c.verifiedSoft, "checkmark.shield.fill") }
        return (c.accentText, c.accentSoft, "info.circle.fill")
    }

    private var advice: String {
        if f.status == .failed {
            return m.t("检查未成功。请查看下方来源记录，旧缓存不会作为安装依据。", "Check failed. Review the sources before updating.")
        }
        if f.status == .unknown {
            return m.t(
                "本机与官网版本格式不同，无法判断先后。请打开应用内的关于页面核对。",
                "Version schemes differ. Confirm in the app's About panel."
            )
        }
        if f.status == .incompatible {
            return m.t("系统或架构不兼容。保留当前版本。", "Incompatible OS or architecture. Keep your copy.")
        }
        if f.status == .newerLocal {
            return m.t("本机版本高于此来源，请核对发布渠道。不会降级。", "The local version is ahead. Check the channel.")
        }
        if [.withdrawn, .conflict].contains(f.status) {
            return m.t("发布记录存在差异，请等待厂商确认。", "Sources disagree. Wait for publisher confirmation.")
        }
        if f.app.owner == .managed {
            return m.t("检测到管理策略线索，请联系管理员。", "Management policy detected. Contact your administrator.")
        }
        if f.release?.security == true {
            return m.t(
                "厂商标记为重要更新，建议优先查看说明并及时更新。", "Publisher marked this critical. Review the notes and update promptly.")
        }
        if f.app.bundle == Catalog.codex {
            return m.t(
                "公开清单不能证明本机灰度资格或模型权限。内置 CLI 只显示本机实测值。",
                "A public release does not establish rollout eligibility or model access. CLI version is local."
            )
        }
        if f.status == .available && p.afterExit {
            return m.t("将在应用退出后提醒。", "Reminder scheduled after exit.")
        }
        switch f.upgradeMethod {
        case .verifiedPackage:
            return m.t(
                "支持应用内直接下载官方包并校验散列与签名，替换前自动留存旧版备份。",
                "Download and verify hash & signature directly in-app with automatic rollback backup.")
        case .signedDirect:
            return m.t(
                "支持从官方直链下载并核验苹果开发者签名、Team ID 与公证后本地原子替换，旧包自动备份。",
                "Downloads official package directly, verifies Apple Team ID & notarization, and swaps atomically with backup."
            )
        case .homebrewCask(let cask):
            return m.t(
                "由 Homebrew Cask（\(cask)）管理，可直接点击上方按钮在本地完成升级。",
                "Managed by Homebrew Cask (\(cask)). Click above to upgrade locally.")
        case .homebrewFormula(let formula):
            return m.t(
                "由 Homebrew Formula（\(formula)）管理，可直接点击上方按钮在本地完成升级。",
                "Managed by Homebrew Formula (\(formula)). Click above to upgrade locally.")
        case .npmGlobal(let pkg):
            return m.t(
                "由 npm 全局管理（\(pkg)），可直接点击上方按钮在本地完成升级。",
                "Managed globally by npm (\(pkg)). Click above to upgrade locally.")
        case .selfUpdateCLI(let tool):
            return m.t(
                "支持应用内直接运行官方自更新（\(tool)），自动走当前代理完成原地升级。",
                "Supports in-app official self-update (\(tool)) using your active proxy.")
        case .downloadInstaller:
            return m.t(
                "来自公开渠道但未包含 Apple 正式公证签名，不自动静默替换；点击上方「下载安装包」将走代理下载至「下载」文件夹并在访达中定位，供你双击安装。",
                "Unsigned open-source package; will not swap silently. Click Download to fetch it via your proxy into Downloads and reveal in Finder."
            )
        case .masCLI:
            return m.t(
                "已检测到本机 mas CLI，可直接点击上方按钮触发本地 App Store 升级。",
                "Local mas CLI detected. Click above to upgrade via App Store locally.")
        case .appStore:
            return m.t(
                "由 Mac App Store 签名托管，点击上方按钮将直达系统商店更新面板。",
                "Managed by Mac App Store. Click above to open the native App Store Updates panel.")
        case .manual:
            if f.app.bundle == "com.trycua.driver" && f.status == .available {
                return m.t(
                    "未在 PATH 中检测到 cua-driver，可在终端执行 cua-driver update --apply && cua-driver skills update 完成升级。",
                    "cua-driver not found in PATH. Run `cua-driver update --apply && cua-driver skills update` in Terminal."
                )
            }
            if f.app.bundle == "tool:uv" && f.status == .available {
                return m.t(
                    "可在终端执行 uv self update 完成原地升级。",
                    "Run `uv self update` in Terminal to upgrade in place."
                )
            }
            return m.t("当前已是最新或无可用直链安装包。", "Up to date or no direct installer package available.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            heroCard

            PulseSegmentedControl(
                ink: c,
                options: [
                    PulseSegmentOption(value: 0, label: m.t("概览与日志", "Overview")),
                    PulseSegmentOption(
                        value: 1,
                        label: m.t("检测依据", "Sources"),
                        badge: f.sources.count
                    ),
                    PulseSegmentOption(value: 2, label: m.t("更新策略", "Policy")),
                ],
                selection: $m.inspectorTab,
                expand: true,
                compact: embedded
            )

            switch m.inspectorTab {
            case 1:
                sourcesSection
            case 2:
                policySection
            default:
                overviewSection
            }
        }
    }

    // MARK: - Hero Version Card

    private var heroCard: some View {
        SurfaceCard(ink: c, padding: 15) {
            HStack(alignment: .top, spacing: 12) {
                CleanAppIcon(f: f, size: embedded ? 46 : 52)

                VStack(alignment: .leading, spacing: 4) {
                    if embedded {
                        Text(f.app.name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(c.text)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        SemanticPill(
                            text: m.status(f),
                            foreground: isWarning
                                ? c.warning
                                : (hasUpdate ? c.accentText : (f.status == .current ? c.verified : c.secondary)),
                            background: isWarning
                                ? c.warningSoft
                                : (hasUpdate
                                    ? c.accentSoft : (f.status == .current ? c.verifiedSoft : c.surfaceSubtle)),
                            dot: true
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        if f.isFromGitHub {
                            SemanticPill(
                                text: "GitHub",
                                foreground: c.secondary,
                                background: c.surfaceSubtle
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            .help(f.githubRepo ?? "GitHub Releases")
                        }
                        if f.upgradeMethod.isLocalInstall {
                            SemanticPill(
                                text: m.upgradeMethodLabel(f),
                                foreground: c.verified,
                                background: c.verifiedSoft
                            )
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    Text(f.app.bundle + " · " + m.channelLabel(f))
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 4)

                if !embedded {
                    SymbolButton(
                        ink: c,
                        sign: m.config.watched(f.app) ? "star.fill" : "star",
                        hint: m.t("关注", "Watch"),
                        active: m.config.watched(f.app)
                    ) {
                        m.star(f.id)
                    }
                }
            }

            // Prominent Version Comparison Strip
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.t("本机版本", "Installed"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(c.tertiary)
                    Text(
                        f.app.installed
                            ? (f.app.version.isEmpty ? "—" : f.app.version) : m.t("未安装", "Not installed")
                    )
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(c.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                }

                if let r = f.release {
                    let compareSymbol =
                        f.status == .unknown || f.status == .conflict
                        ? "arrow.left.arrow.right"
                        : (f.status == .current
                            ? "equal"
                            : (f.status == .newerLocal ? "greaterthan" : "arrow.right"))
                    let publishedColor: Color =
                        isWarning
                        ? c.warning
                        : (hasUpdate ? c.accentText : (f.status == .current ? c.verified : c.secondary))

                    Image(systemName: compareSymbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isWarning ? c.warning : (hasUpdate ? c.accent : c.tertiary))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.t("公开版本", "Published"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(r.version)
                            .font(.system(size: 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(publishedColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }

                Spacer(minLength: 4)

                if !embedded, let r = f.release, !r.date.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(m.t("发布时间", "Published"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(DateFormatHelper.published(r.date, zh: m.zh))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                            .multilineTextAlignment(.trailing)
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(c.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            // Primary contextual local upgrade actions
            let staged = m.stagedBackup(for: f)
            let isActive = m.active == f.id
            let isInstalling = m.installingId == f.id
            let isQuitting = m.quittingAppId == f.id
            let isChecking = m.busy && m.checkingAppId == f.id
            let isQueued = m.queue.contains { $0.id == f.id }

            WrapFlowLayout(spacing: 8, lineSpacing: 8) {
                if isInstalling {
                    PulseButton(
                        ink: c,
                        title: m.installingRestore ? m.t("正在恢复…", "Restoring…") : m.t("正在安装…", "Installing…"),
                        kind: .ready,
                        size: .regular,
                        loading: true
                    ) {}
                } else if isQuitting {
                    PulseButton(
                        ink: c,
                        title: m.t("正在退出应用…", "Quitting app…"),
                        kind: .secondary,
                        size: .regular,
                        loading: true
                    ) {}
                } else if isActive {
                    if f.upgradeMethod.isPackageDownload || f.upgradeMethod.isDownloadOnly {
                        PulseButton(ink: c, title: m.t("暂停", "Pause"), kind: .secondary, size: .regular) {
                            m.cancel(f.id, pause: true)
                        }
                    }
                    PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .ghost, size: .regular) {
                        m.cancel(f.id, pause: false)
                    }
                } else if isQueued {
                    PulseButton(ink: c, title: m.t("取消排队", "Cancel queue"), kind: .secondary, size: .regular) {
                        m.cancel(f.id, pause: false)
                    }
                } else if let staged {
                    let running = !NSRunningApplication.runningApplications(withBundleIdentifier: f.app.bundle)
                        .filter { $0.bundleURL?.path == f.app.path }.isEmpty
                    PulseButton(
                        ink: c,
                        title: running ? m.t("退出并安装", "Quit & install") : m.t("立即安装", "Install now"),
                        icon: "checkmark.circle.fill",
                        kind: .ready,
                        size: .regular,
                        disabled: m.installing || m.active != nil || m.quittingAppId != nil
                    ) {
                        m.requestInstall(staged)
                    }
                } else if f.upgradeMethod.isLocalInstall {
                    PulseButton(
                        ink: c,
                        title: m.t("立即下载并更新", "Download & update"),
                        icon: "arrow.down.circle.fill",
                        kind: .primary,
                        size: .regular,
                        disabled: m.installing || m.quittingAppId != nil
                    ) {
                        m.startUpgrade(f)
                    }
                } else if f.upgradeMethod.isDownloadOnly {
                    PulseButton(
                        ink: c,
                        title: m.t("下载安装包", "Download installer"),
                        icon: "arrow.down.doc.fill",
                        kind: .primary,
                        size: .regular,
                        disabled: m.installing || m.quittingAppId != nil
                    ) {
                        m.startUpgrade(f)
                    }
                } else if f.upgradeMethod == .appStore {
                    PulseButton(
                        ink: c,
                        title: m.t("在 Mac App Store 更新", "Update in App Store"),
                        icon: "bag",
                        kind: .primary,
                        size: .regular
                    ) {
                        m.openAppStoreUpdates()
                    }
                } else if m.canEnableOptionalFeed(f) {
                    PulseButton(
                        ink: c,
                        title: isChecking ? m.t("正在检查…", "Checking…") : m.t("启用公开源检测", "Enable feed check"),
                        icon: "antenna.radiowaves.left.and.right",
                        kind: .primary,
                        size: .regular,
                        disabled: m.busy && !isChecking,
                        loading: isChecking
                    ) {
                        m.enableOptionalFeed(f)
                    }
                }

                if f.app.installed {
                    PulseButton(
                        ink: c,
                        title: m.t("在访达中显示", "Reveal"),
                        icon: "folder",
                        kind: .secondary,
                        size: .regular
                    ) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.id)])
                    }
                }
            }

            if isInstalling {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(
                        ink: c,
                        value: m.installingProgress > 0 ? m.installingProgress : nil,
                        tint: c.verifiedSolid,
                        height: 4
                    )
                    HStack {
                        Text(m.installingStatus).lineLimit(1)
                        Spacer()
                        if m.installingProgress > 0 {
                            Text("\(Int(min(100, (m.installingProgress * 100).rounded())))%").monospacedDigit()
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.verified)
                }
            } else if isQuitting {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 4)
                    Text(
                        m.t(
                            "正在请求退出 \(f.app.name)，完成后将弹出安装确认…",
                            "Quitting \(f.app.name) before install confirmation…")
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.accentText)
                    .lineLimit(1)
                }
            } else if isActive {
                VStack(alignment: .leading, spacing: 5) {
                    if f.upgradeMethod.isPackageDownload || f.upgradeMethod.isDownloadOnly {
                        ActivityProgressBar(
                            ink: c,
                            value: m.stageProgress > 0 ? m.stageProgress : nil,
                            tint: c.accent,
                            height: 4
                        )
                        HStack {
                            Text(m.activeStatus).lineLimit(1)
                            Spacer()
                            if m.stageProgress > 0 {
                                Text("\(Int(min(100, (m.stageProgress * 100).rounded())))%").monospacedDigit()
                            }
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.secondary)
                    } else {
                        ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 4)
                        Text(m.activeStatus)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                    }
                }
            } else if isChecking {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 3.5)
                    Text(m.scanStatus.isEmpty ? m.t("正在检查官方来源…", "Checking official source…") : m.scanStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.accentText)
                        .lineLimit(1)
                }
            } else if let text = m.outcomes[f.id], !text.isEmpty {
                let saved = text.hasPrefix("已保存") || text.hasPrefix("Saved to Downloads")
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle((staged != nil || saved) ? c.verified : c.warning)
            }
        }
    }

    // MARK: - Tab 0: Overview & Release Notes

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Advice callout
            let tone = adviceTone
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: tone.2)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(tone.0)
                    .padding(.top, 1)
                Text(advice)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(c.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(tone.1, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(tone.0.opacity(0.22), lineWidth: 1)
            )

            // Metadata card
            SettingsGroup(ink: c, title: m.t("版本与签名元数据", "Metadata & signing")) {
                metaRow(
                    m.t("本机版本", "Installed"),
                    !f.app.installed
                        ? m.t("未安装", "Not installed")
                        : f.app.version
                            + (f.app.build.isEmpty || f.app.build == f.app.version ? "" : " (\(f.app.build))"),
                    mono: false
                )
                if !f.app.component.isEmpty {
                    metaRow(m.t("内置组件", "Component"), f.app.component, mono: true)
                }
                if let r = f.release {
                    metaRow(m.t("公开版本", "Published"), r.key, mono: false)
                    if !r.date.isEmpty {
                        metaRow(
                            m.t("发布时间", "Published on"), DateFormatHelper.published(r.date, zh: m.zh), mono: false)
                    }
                    if !r.minOS.isEmpty {
                        metaRow(m.t("最低系统", "Minimum OS"), "macOS " + r.minOS, mono: false)
                    }
                    if let time = f.checked {
                        metaRow(m.t("检查时间", "Last checked"), DateFormatHelper.stamp(time, zh: m.zh), mono: false)
                    }
                }
                if let repo = f.githubRepo {
                    metaRow(m.t("GitHub 仓库", "GitHub repo"), repo, mono: true)
                }
                if f.app.installed {
                    metaRow(m.t("系统架构", "Architecture"), f.app.arch, mono: true)
                    metaRow(
                        m.t("签名团队", "Signing team"),
                        f.app.team.isEmpty ? "—" : f.app.team,
                        mono: true,
                        divider: !m.config.privacy
                    )
                    if !m.config.privacy {
                        metaRow(m.t("安装位置", "Location"), f.app.path, mono: true, divider: false)
                    }
                }
            }

            // Release Notes Card
            SurfaceCard(ink: c, padding: 14) {
                HStack(spacing: 8) {
                    Text(m.t("更新说明", "Release notes"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(c.text)
                    Spacer()
                    if let url = Catalog.changelogs[f.app.bundle].flatMap(URL.init(string:)) {
                        Link(m.t("官方日志 ↗", "Changelog ↗"), destination: url)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(c.accentText)
                    }
                    if let page = URL(string: f.page), page.host == "github.com", page.path.hasSuffix("/releases") {
                        Link(
                            m.t("安全公告 ↗", "Security ↗"),
                            destination: page.deletingLastPathComponent().appendingPathComponent(
                                "security/advisories")
                        )
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(c.accentText)
                    }
                }

                if let r = f.release, !r.notes.isEmpty {
                    if m.config.ai && !m.config.privacy {
                        PulseButton(
                            ink: c,
                            title: m.summarizing
                                ? m.t("正在生成中文摘要…", "Summarizing…")
                                : m.t("发送至已配置模型生成中文摘要", "Generate Chinese summary"),
                            icon: "sparkles",
                            kind: .subtle,
                            size: .small,
                            disabled: m.testing,
                            loading: m.summarizing
                        ) {
                            m.summarizing = true
                            let id = f.id
                            Task {
                                defer { m.summarizing = false }
                                do {
                                    let summary = try await Integrations.summarize(r.notes, m.config)
                                    if m.selected == id { m.summary = summary }
                                } catch { m.fail(error) }
                            }
                        }

                        if !m.summary.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(m.t("AI 摘要 · 请核对原文", "AI summary · verify with original"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(c.accentText)
                                Text(m.summary)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(c.text)
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                            .background(
                                c.accentSoft.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    Text(r.notes)
                        .font(.system(size: 12.5))
                        .foregroundStyle(c.text.opacity(0.92))
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(m.t("来源未提供更新说明。", "No release notes supplied by this source."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(c.secondary)
                }
            }

            // Issue log input
            if f.app.installed {
                SurfaceCard(ink: c, padding: 12) {
                    Text(m.t("记录本地备忘", "Log local note"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(c.secondary)
                    HStack(spacing: 8) {
                        PulseTextField(
                            ink: c,
                            placeholder: m.t("记录兼容性或遇到的问题（勿含敏感信息）", "Record an issue without sensitive details"),
                            text: $m.note
                        )
                        PulseButton(
                            ink: c,
                            title: m.t("记录", "Log"),
                            kind: .secondary,
                            size: .regular,
                            disabled: m.note.trimmed.isEmpty
                        ) {
                            Task {
                                do {
                                    try await Radar.saveNote(m.home, f.app, m.note)
                                    m.history = try await Radar.history(m.home)
                                    m.note = ""
                                    m.message(m.t("已记录", "Saved"))
                                } catch { m.fail(error) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func metaRow(_ label: String, _ value: String, mono: Bool, divider: Bool = true) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(.system(size: 12.5))
                    .foregroundStyle(c.secondary)
                    .frame(width: 82, alignment: .leading)
                Text(value.isEmpty ? "—" : value)
                    .font(.system(size: 12.5, weight: .medium, design: mono ? .monospaced : .default))
                    .monospacedDigit()
                    .foregroundStyle(c.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8.5)
            if divider {
                Rectangle().fill(c.line).frame(height: 1).padding(.leading, 14)
            }
        }
    }

    // MARK: - Tab 1: Source Evidence

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SurfaceCard(ink: c, padding: 14) {
                HStack {
                    Text(m.t("公开来源探测记录", "Source probe records"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    let isCheckingThis = m.busy && (m.checkingAppId == nil || m.checkingAppId == f.id)
                    PulseButton(
                        ink: c,
                        title: isCheckingThis ? m.t("检查中…", "Checking…") : m.t("重新检查", "Recheck"),
                        icon: "arrow.clockwise",
                        kind: .secondary,
                        size: .small,
                        disabled: m.busy && !isCheckingThis,
                        loading: isCheckingThis
                    ) {
                        m.refresh(online: true, only: f.id)
                    }
                }

                if f.sources.isEmpty {
                    Text(m.t("尚无可用的检测记录。点击右上角重新检查以访问公开源。", "No source records yet. Recheck to query public feeds."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(c.secondary)
                } else {
                    VStack(spacing: 8) {
                        ForEach(f.sources.indices, id: \.self) { i in
                            let e = f.sources[i]
                            let ok = e.detail.isEmpty
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(e.origin)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(c.text)
                                    Text(e.host)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(c.secondary)
                                        .lineLimit(1)
                                        .textSelection(.enabled)
                                    Spacer()
                                    SemanticPill(
                                        text: ok ? "HTTP " + e.code : m.t("异常", "Notice"),
                                        foreground: ok ? c.verified : c.warning,
                                        background: ok ? c.verifiedSoft : c.warningSoft
                                    )
                                }
                                Text(
                                    ok
                                        ? (e.version.isEmpty ? "OK" : m.t("解析版本 ", "Version ") + e.version)
                                        : e.detail
                                )
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(ok ? c.verified : c.warning)
                                .fixedSize(horizontal: false, vertical: true)
                                if let d = e.lastOK {
                                    Text(m.t("上次成功 ", "Last success ") + DateFormatHelper.stamp(d, zh: m.zh))
                                        .font(.system(size: 11.5))
                                        .monospacedDigit()
                                        .foregroundStyle(c.tertiary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(
                                c.surfaceSubtle.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            if m.hasOptionalFeed(f) {
                let feedList = [f.app.feed, f.app.sparkle, f.app.github].filter { !$0.isEmpty }.joined(
                    separator: "\n")
                SettingsGroup(
                    ink: c,
                    title: m.t("应用内发现的可选公开源", "Discovered optional public feed"),
                    footer: feedList
                ) {
                    SettingRow(
                        ink: c,
                        title: m.t("允许检查公开源", "Allow public feed checks"),
                        subtitle: m.t("授权后将查询上述应用自带源地址", "Query the embedded publisher feed listed below"),
                        divider: false
                    ) {
                        Toggle("", isOn: optionalFeedBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
            }

            if f.app.installed && f.app.owner != .managed {
                CustomSourceBinder(f: f)
            }
        }
    }

    private var optionalFeedBinding: Binding<Bool> {
        Binding(
            get: { m.config.policy(f.id).early },
            set: { enabled in
                if enabled {
                    m.enableOptionalFeed(f)
                } else {
                    m.change { $0.policies[f.id, default: Policy()].early = false }
                    m.refresh(online: false, only: f.id)
                }
            }
        )
    }

    // MARK: - Tab 2: Per-App Policy

    private var policySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if m.config.ignoreAppStore && f.app.owner == .store && !p.star {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.secondary)
                        .padding(.top, 1)
                    Text(
                        m.t(
                            "已全局忽略未星标的 Mac App Store 应用。点击右上角星标可单独关注，或在「设置 → 检查与提醒」恢复。",
                            "Unstarred Mac App Store apps are globally ignored. Star this app to keep tracking, or re-enable in Settings."
                        )
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(c.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(c.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            SettingsGroup(ink: c, title: m.t("检查与提醒开关", "Monitoring controls")) {
                if m.hasOptionalFeed(f) {
                    SettingRow(
                        ink: c,
                        title: m.t("允许检查公开源", "Allow public feed checks"),
                        subtitle: m.t("启用应用包内自带的第三方更新源", "Enable embedded third-party update feed")
                    ) {
                        Toggle("", isOn: optionalFeedBinding).labelsHidden().toggleStyle(.switch).controlSize(
                            .small)
                    }
                }
                SettingRow(ink: c, title: m.t("暂停检查", "Pause checks")) {
                    Toggle("", isOn: m.policy(f.id, \.paused)).labelsHidden().toggleStyle(.switch).controlSize(
                        .small)
                }
                SettingRow(
                    ink: c,
                    title: m.t("锁定当前版本", "Hold current version"),
                    subtitle: m.t("仅在本工具内忽略新版本提示", "Suppresses alerts in PulseUpdate only")
                ) {
                    Toggle("", isOn: m.policy(f.id, \.locked)).labelsHidden().toggleStyle(.switch).controlSize(
                        .small)
                }
                SettingRow(ink: c, title: m.t("退出应用后提醒", "Notify after exit")) {
                    Toggle("", isOn: m.policy(f.id, \.afterExit)).labelsHidden().toggleStyle(.switch).controlSize(
                        .small)
                }
                SettingRow(
                    ink: c,
                    title: m.t("跟踪预发布版本", "Track prereleases"),
                    subtitle: m.t("仅在官方来源支持时生效", "When supported by the source"),
                    divider: false
                ) {
                    Toggle("", isOn: m.policy(f.id, \.prerelease))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            SettingsGroup(ink: c, title: m.t("节奏与通知过滤", "Schedule & filtering")) {
                SettingRow(ink: c, title: m.t("检查频率", "Check frequency")) {
                    PulseMenuPicker(
                        ink: c,
                        options: [PulseMenuOption(value: 0, label: m.t("跟随星标策略", "Automatic"))]
                            + [15, 30, 60, 360, 1440].map { i in
                                PulseMenuOption(value: i, label: i == 1440 ? m.t("每天", "Daily") : "\(i) min")
                            },
                        selection: m.policy(f.id, \.frequency),
                        width: 136
                    )
                }
                SettingRow(ink: c, title: m.t("通知级别", "Notification level")) {
                    PulseMenuPicker(
                        ink: c,
                        options: [
                            PulseMenuOption(value: "all", label: m.t("所有更新", "All")),
                            PulseMenuOption(value: "major", label: m.t("仅大版本", "Major")),
                            PulseMenuOption(value: "security", label: m.t("安全 / 重要", "Security")),
                            PulseMenuOption(value: "off", label: m.t("不提醒", "Off")),
                        ],
                        selection: m.policy(f.id, \.notify),
                        width: 136
                    )
                }
                SettingRow(ink: c, title: m.t("提醒时段", "Reminder window")) {
                    PulseMenuPicker(
                        ink: c,
                        options: [PulseMenuOption(value: -1, label: m.t("检查后立即", "After check"))]
                            + (0..<24).map { hour in
                                PulseMenuOption(
                                    value: hour,
                                    label: String(format: "%02d:00 – %02d:59", hour, hour)
                                )
                            },
                        selection: m.policy(f.id, \.remindHour),
                        width: 136
                    )
                }
                SettingRow(
                    ink: c,
                    title: m.t("发现后延迟提醒", "Delay reminder"),
                    divider: false
                ) {
                    PrecisionStepper(
                        ink: c,
                        value: m.policy(f.id, \.delayDays),
                        range: 0...365,
                        display: m.t("\(p.delayDays) 天", "\(p.delayDays)d")
                    )
                }
            }

            // Quick snooze / skip / subscription controls
            SurfaceCard(ink: c, padding: 13) {
                Text(m.t("临时处理与订阅", "Quick actions"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(c.secondary)

                WrapFlowLayout(spacing: 7, lineSpacing: 7) {
                    if let r = f.release {
                        PulseButton(
                            ink: c,
                            title: p.skip == r.key ? m.t("取消跳过", "Unskip") : m.t("跳过此版本", "Skip version"),
                            kind: p.skip == r.key ? .subtle : .secondary,
                            size: .small
                        ) {
                            let skip = p.skip == r.key ? "" : r.key
                            m.change { $0.policies[f.id, default: Policy()].skip = skip }
                            m.refresh(online: true, only: f.id)
                        }
                    }
                    PulseButton(ink: c, title: m.t("1 小时后提醒", "Snooze 1h"), kind: .secondary, size: .small) {
                        m.change { $0.policies[f.id, default: Policy()].snooze = Date().addingTimeInterval(3600) }
                        m.message(m.t("已延后一小时", "Snoozed for one hour"))
                    }
                    PulseButton(ink: c, title: m.t("明天提醒", "Tomorrow"), kind: .secondary, size: .small) {
                        m.change {
                            $0.policies[f.id, default: Policy()].snooze = Calendar.current.startOfDay(
                                for: Date().addingTimeInterval(86400))
                        }
                        m.message(m.t("已延后至明天", "Snoozed until tomorrow"))
                    }
                    if p.snooze != nil {
                        PulseButton(ink: c, title: m.t("取消延后", "Clear snooze"), kind: .ghost, size: .small) {
                            m.change { $0.policies[f.id, default: Policy()].snooze = nil }
                        }
                    }
                }

                let watching = m.config.watches.contains(f.app.bundle)
                if watching || Catalog.validWatch(f.app.bundle) {
                    Rectangle().fill(c.line).frame(height: 1)
                    HStack {
                        Text(
                            watching
                                ? m.t("已开启独立订阅，卸载后仍追踪发布", "Independent subscription active")
                                : m.t("即使卸载也继续追踪此软件发布", "Keep watching after uninstall")
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        Spacer()
                        PulseButton(
                            ink: c,
                            title: watching ? m.t("取消订阅", "Unsubscribe") : m.t("保留订阅", "Watch"),
                            kind: watching ? .danger : .subtle,
                            size: .small
                        ) {
                            if watching {
                                m.change { $0.watches.removeAll { $0 == f.app.bundle } }
                                m.inspect(nil)
                                m.refresh(online: false)
                            } else {
                                m.watch(f.app.bundle)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Modern Searchable Icon Watchlist Subscriptions

struct Subscriptions: View {
    @EnvironmentObject var m: Desk
    @LocalState private var pickerOpen = false

    var body: some View {
        let c = m.ink
        SurfaceCard(ink: c, padding: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(c.accentSoft)
                        .frame(width: 36, height: 36)
                    Image(systemName: "star.square.on.square.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(c.accent)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 7) {
                        Text(m.t("我的关注列表", "My Watchlist"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(c.text)
                        SemanticPill(
                            text: m.t("\(m.stars.count) 项", "\(m.stars.count)"),
                            foreground: c.accentText,
                            background: c.accentSoft
                        )
                    }
                    Text(
                        m.t(
                            "支持本机应用、Homebrew/npm 工具及 GitHub 仓库（含标签前缀）。",
                            "Track local apps, Homebrew/npm tools, or GitHub repos (including tag prefixes)."
                        )
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(c.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                PulseButton(
                    ink: c,
                    title: m.t("添加关注", "Add watch"),
                    icon: "plus",
                    kind: .primary,
                    size: .regular,
                    disabled: m.busy
                ) {
                    pickerOpen.toggle()
                }
                .popover(isPresented: $pickerOpen, arrowEdge: .bottom) {
                    SubscriptionCatalogPopover(onClose: { pickerOpen = false })
                        .environmentObject(m)
                }
            }

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.t("仅监控与展示我的关注列表", "Monitor watchlist only"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(c.text)
                    Text(
                        m.t(
                            "开启后，更新中心、自动检查与菜单栏只跟踪此列表中的项目",
                            "Updates tab, background checks, and menu bar only track items in this list"
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.secondary)
                }
                Spacer(minLength: 8)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { m.config.watchlistOnly },
                        set: { m.setWatchlistOnly($0, showToast: false) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }
}

private struct CustomSourceBinder: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    @LocalState private var sourceInput = ""
    @LocalState private var prefixInput = ""

    private var existing: Recipe? { m.customRecipes[f.app.bundle] }

    var body: some View {
        let c = m.ink
        SurfaceCard(ink: c, padding: 14) {
            HStack {
                Text(m.t("自定义更新源", "Custom update source"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(c.text)
                Spacer()
                if existing != nil {
                    SemanticPill(
                        text: m.t("已绑定", "Bound"),
                        foreground: c.verified,
                        background: c.verifiedSoft,
                        dot: true
                    )
                }
            }

            Text(
                m.t(
                    "为本机应用绑定 GitHub 仓库（如 trycua/cua）或 Homebrew Cask（如 cask:termius）；Monorepo 仓库可填标签前缀（如 cua-driver-rs-v）。",
                    "Bind this app to a GitHub repo (owner/repo) or Homebrew Cask (cask:name), with an optional tag prefix for monorepos."
                )
            )
            .font(.system(size: 12))
            .foregroundStyle(c.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if let existing {
                Text(
                    existing.source + ((existing.field ?? "").isEmpty ? "" : " · prefix: " + (existing.field ?? ""))
                )
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(c.accentText)
                .textSelection(.enabled)
            }

            HStack(spacing: 8) {
                PulseTextField(
                    ink: c,
                    placeholder: m.t("owner/repo 或 cask:名", "owner/repo or cask:"),
                    text: $sourceInput,
                    monospaced: true
                )
                PulseTextField(
                    ink: c,
                    placeholder: m.t("标签前缀（选填）", "Prefix (opt)"),
                    text: $prefixInput,
                    monospaced: true
                )
                .frame(width: 118)
            }

            HStack(spacing: 8) {
                PulseButton(
                    ink: c,
                    title: m.t("保存并检查", "Save & check"),
                    icon: "checkmark.circle",
                    kind: .primary,
                    size: .small,
                    disabled: sourceInput.trimmed.isEmpty || m.busy
                ) {
                    m.saveCustomSource(for: f, target: sourceInput, prefix: prefixInput)
                    sourceInput = ""
                    prefixInput = ""
                }
                if existing != nil {
                    PulseButton(
                        ink: c,
                        title: m.t("清除绑定", "Remove"),
                        kind: .danger,
                        size: .small,
                        disabled: m.busy
                    ) {
                        m.removeCustomSource(for: f)
                    }
                }
            }
        }
    }
}

struct SubscriptionCatalogPopover: View {
    @EnvironmentObject var m: Desk
    let onClose: () -> Void
    @LocalState private var search = ""

    private struct CatalogEntry: Identifiable {
        let id: String
        let name: String
        let isCLI: Bool
        let installedFinding: Finding?
    }

    private var entries: [CatalogEntry] {
        var map = [String: CatalogEntry]()
        for f in m.apps where f.app.installed {
            let isCLI =
                f.app.owner == .tool || f.app.bundle.hasPrefix("tool:") || f.app.bundle.hasPrefix("npm:")
                || f.app.bundle.hasPrefix("brew:")
            map[f.app.bundle] = CatalogEntry(id: f.app.bundle, name: f.app.name, isCLI: isCLI, installedFinding: f)
        }
        let builtinIds =
            Array(Catalog.builtins.keys) + [
                "npm:@openai/codex", "npm:@anthropic-ai/claude-code", "npm:@google/gemini-cli",
                "npm:chrome-devtools-mcp", "npm:cf", "brew:gh",
            ]
        for id in builtinIds where map[id] == nil {
            let isCLI = id.hasPrefix("tool:") || id.hasPrefix("npm:") || id.hasPrefix("brew:")
            map[id] = CatalogEntry(
                id: id,
                name: Catalog.watch(id).name,
                isCLI: isCLI,
                installedFinding: m.apps.first { $0.app.bundle == id && $0.app.installed }
            )
        }
        let all = map.values.sorted { lhs, rhs in
            if (lhs.installedFinding != nil) != (rhs.installedFinding != nil) {
                return lhs.installedFinding != nil
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        let q = search.trimmed
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.id.localizedCaseInsensitiveContains(q)
        }
    }

    private var customWatchCandidate: (key: String, title: String, subtitle: String)? {
        let q = search.trimmed
        guard !q.isEmpty else { return nil }
        if q.hasPrefix("npm:"), Catalog.validWatch(q) {
            return (q, q, m.t("订阅 npm 包最新版本", "Watch npm package"))
        }
        if q.hasPrefix("brew:"), Catalog.validWatch(q) {
            return (q, q, m.t("订阅 Homebrew Formula 最新版本", "Watch Homebrew formula"))
        }
        if q.hasPrefix("gh:"), Catalog.validWatch(q) {
            return (q, String(q.dropFirst(3)), m.t("订阅 GitHub 发布 / 标签前缀", "Watch GitHub releases / tag prefix"))
        }
        if Catalog.parseGitHubWatch(q) != nil {
            return (
                "gh:" + q,
                q,
                q.contains("#")
                    ? m.t("订阅 GitHub Monorepo 定向标签前缀", "Watch GitHub monorepo tag prefix")
                    : m.t("订阅 GitHub Releases 发布动态", "Watch GitHub Releases")
            )
        }
        return nil
    }

    private func isWatched(_ entry: CatalogEntry) -> Bool {
        if m.config.watches.contains(entry.id) { return true }
        if let f = entry.installedFinding, m.config.watched(f.app) { return true }
        return false
    }

    var body: some View {
        let c = m.ink
        let desktop = entries.filter { !$0.isCLI }
        let cli = entries.filter(\.isCLI)

        VStack(spacing: 0) {
            VStack(spacing: 8) {
                PulseSearchField(
                    ink: c,
                    placeholder: m.t(
                        "搜应用 / owner/repo[#前缀] / npm: / brew:", "Search app, owner/repo[#prefix], npm:, brew:"),
                    text: $search
                )
            }
            .padding(12)
            .background(c.surface)

            Rectangle().fill(c.line).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let custom = customWatchCandidate {
                        Button {
                            m.watch(custom.key)
                            search = ""
                            onClose()
                        } label: {
                            HStack(spacing: 10) {
                                CatalogIconBadge(id: custom.key, size: 28, ink: c)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(custom.title)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(c.text)
                                    Text(custom.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(c.accentText)
                                }
                                Spacer()
                                SemanticPill(text: m.t("添加", "Add"), foreground: c.onAccent, background: c.accent)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                c.accentSoft.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 4)
                    }

                    if !desktop.isEmpty {
                        sectionTitle(m.t("桌面应用", "Desktop apps"))
                        ForEach(desktop) { entry in
                            CatalogPickerRow(
                                entryName: entry.name,
                                entryId: entry.id,
                                installed: entry.installedFinding,
                                watched: isWatched(entry)
                            ) {
                                if let f = entry.installedFinding {
                                    if !m.config.watched(f.app) { m.star(f.id) }
                                } else {
                                    m.watch(entry.id)
                                }
                                onClose()
                            }
                        }
                    }

                    if !cli.isEmpty {
                        sectionTitle(m.t("命令行与开发工具", "Developer CLIs"))
                            .padding(.top, desktop.isEmpty ? 0 : 6)
                        ForEach(cli) { entry in
                            CatalogPickerRow(
                                entryName: entry.name,
                                entryId: entry.id,
                                installed: entry.installedFinding,
                                watched: isWatched(entry)
                            ) {
                                if let f = entry.installedFinding, !Catalog.validWatch(entry.id) {
                                    if !m.config.watched(f.app) { m.star(f.id) }
                                } else {
                                    m.watch(entry.id)
                                }
                                onClose()
                            }
                        }
                    }

                    if desktop.isEmpty && cli.isEmpty && customWatchCandidate == nil {
                        VStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 18))
                                .foregroundStyle(c.tertiary)
                            Text(m.t("没有匹配的条目", "No matches"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(c.secondary)
                            Text(
                                m.t(
                                    "可输入 owner/repo、owner/repo#前缀、npm:包名 或 brew:公式名",
                                    "Type owner/repo, owner/repo#prefix, npm:pkg, or brew:formula"
                                )
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(c.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    }
                }
                .padding(10)
            }
            .scrollClipDisabled(false)
            .clipped()

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(c.accent)
                Text(
                    m.t("支持 owner/repo[#前缀]、npm:包名、brew:公式名", "Supports owner/repo[#prefix], npm:pkg, brew:formula")
                )
                .font(.system(size: 11.5))
                .foregroundStyle(c.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(c.surface)
        }
        .frame(width: 384, height: 440)
        .background(c.canvas)
        .foregroundStyle(c.text)
        .environment(\.colorScheme, m.night ? .dark : .light)
        .tint(c.accent)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(m.ink.tertiary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
    }
}

private struct CatalogPickerRow: View {
    @EnvironmentObject var m: Desk
    let entryName: String
    let entryId: String
    let installed: Finding?
    let watched: Bool
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        let c = m.ink
        Button(action: action) {
            HStack(spacing: 10) {
                if let f = installed, let img = m.icons[f.id] {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .shadow(color: Color.black.opacity(c.dark ? 0.3 : 0.1), radius: 2, y: 1)
                } else {
                    CatalogIconBadge(id: entryId, size: 28, ink: c)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entryName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.text)
                        .lineLimit(1)
                    if let f = installed {
                        Text(
                            m.t("已安装", "Installed")
                                + (f.app.version.isEmpty ? "" : " · " + f.app.version)
                        )
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(c.secondary)
                    } else {
                        Text(m.t("未安装 · 追踪发布", "Not installed · Watch"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(c.tertiary)
                    }
                }

                Spacer(minLength: 6)

                if watched {
                    SemanticPill(
                        text: m.t("已关注", "Watching"),
                        foreground: c.verified,
                        background: c.verifiedSoft,
                        dot: true
                    )
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(hovered ? c.accent : c.tertiary.opacity(0.65))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(hovered ? c.surface : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hovered ? c.hairline : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct CatalogIconBadge: View {
    let id: String
    let size: CGFloat
    let ink: Ink

    private var spec: (String, Color) {
        if id.hasPrefix("gh:") { return ("shippingbox.fill", Color(rgb: 0x475569)) }
        if id.hasPrefix("npm:") || id.hasPrefix("tool:") { return ("terminal.fill", Color(rgb: 0x334155)) }
        if id.contains("jetbrains") { return ("hammer.fill", Color(rgb: 0x7C3AED)) }
        if id.contains("VSCode") { return ("chevron.left.forwardslash.chevron.right", Color(rgb: 0x2563EB)) }
        if id.contains("Chrome") { return ("globe", Color(rgb: 0x0284C7)) }
        if id.contains("WeChat") || id.contains(".qq") || id.contains("lark") {
            return ("bubble.left.and.bubble.right.fill", Color(rgb: 0x059669))
        }
        if id.contains("meeting") { return ("video.fill", Color(rgb: 0x2563EB)) }
        if id.contains("QQMusic") { return ("music.note", Color(rgb: 0xE11D48)) }
        if id.contains("wps") || id.contains("notion") { return ("doc.text.fill", Color(rgb: 0x4F46E5)) }
        if id.contains("clash") { return ("network", Color(rgb: 0x0891B2)) }
        if id.contains("dbx") { return ("cylinder.split.1x2.fill", Color(rgb: 0x2563EB)) }
        if id.contains("codex") || id.contains("antigravity") { return ("sparkles", Color(rgb: 0x1D4ED8)) }
        return ("app.fill", ink.accent)
    }

    var body: some View {
        let info = spec
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [info.1.opacity(0.92), info.1],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: info.0)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: info.1.opacity(0.24), radius: 2.5, y: 1)
    }
}

// MARK: - Version History Timeline

struct Timeline: View {
    @EnvironmentObject var m: Desk

    private func kindLabel(_ event: Event) -> String {
        let map = [
            "first": "首次记录",
            "observed": "检测到本机变化",
            "found": "发现新发布",
            "component": "内置组件变化",
            "identity": "签名身份变化",
            "issue": "问题备忘",
            "withdrawn": "疑似撤回",
            "source": "切换来源",
            "install": "更新操作",
            "restore": "应用包恢复",
        ]
        return m.zh ? (map[event.kind] ?? event.kind) : event.kind.capitalized
    }

    private func kindTone(_ kind: String, ink: Ink) -> (Color, Color) {
        switch kind {
        case "found": (ink.accentText, ink.accentSoft)
        case "install", "restore": (ink.verified, ink.verifiedSoft)
        case "issue", "withdrawn", "identity": (ink.warning, ink.warningSoft)
        default: (ink.secondary, ink.surfaceSubtle)
        }
    }

    var body: some View {
        let c = m.ink
        let filtered = m.history.filter {
            m.query.isEmpty || $0.name.localizedCaseInsensitiveContains(m.query)
                || $0.message.localizedCaseInsensitiveContains(m.query)
        }

        if filtered.isEmpty {
            EmptyStateView(
                ink: c,
                icon: "clock.arrow.circlepath",
                title: m.t("暂无版本历史记录", "No history yet"),
                subtitle: m.t(
                    "扫描本机、检查更新或记录问题后，变更时间线将按时间倒序汇总在这里。",
                    "Version observations, updates, and notes appear here chronologically.")
            )
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, e in
                    let tone = kindTone(e.kind, ink: c)
                    HStack(alignment: .top, spacing: 14) {
                        // Continuous vertical timeline rail
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(idx == 0 ? .clear : c.line)
                                .frame(width: 1.5, height: 14)
                            Circle()
                                .fill(tone.0)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().stroke(c.surface, lineWidth: 2))
                            Rectangle()
                                .fill(idx == filtered.count - 1 ? .clear : c.line)
                                .frame(width: 1.5)
                                .frame(maxHeight: .infinity)
                        }
                        .frame(width: 12)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(e.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(c.text)
                                SemanticPill(text: kindLabel(e), foreground: tone.0, background: tone.1)
                                Spacer()
                                Text(DateFormatHelper.stamp(e.at, zh: m.zh))
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .foregroundStyle(c.tertiary)
                            }
                            if !(m.config.privacy && e.kind == "issue"), !e.message.isEmpty {
                                Text(e.message)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(c.secondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .padding(.horizontal, 16)
                    if idx < filtered.count - 1 {
                        Rectangle()
                            .fill(c.line.opacity(0.65))
                            .frame(height: 1)
                            .padding(.leading, 42)
                    }
                }
            }
            .background(c.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(c.hairline, lineWidth: 1)
            )
            .shadow(color: c.cardShadow, radius: 5, y: 2)
        }
    }
}
