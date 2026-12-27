import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UpdateRadarCore

struct Preferences: View {
    @EnvironmentObject var m: Desk
    @LocalState private var portDraft = ""
    @LocalState private var syncingRules = false
    @LocalState private var clearingCache = false

    var body: some View {
        let c = m.ink
        VStack(alignment: .leading, spacing: 18) {
            PulseSegmentedControl(
                ink: c,
                options: [
                    PulseSegmentOption(value: 0, label: m.t("通用", "General"), icon: "slider.horizontal.3"),
                    PulseSegmentOption(value: 1, label: m.t("检查与通知", "Checks"), icon: "bell"),
                    PulseSegmentOption(value: 2, label: m.t("网络与来源", "Network"), icon: "network"),
                    PulseSegmentOption(value: 3, label: m.t("数据与隐私", "Data"), icon: "lock.shield"),
                ],
                selection: $m.tab,
                expand: true
            )

            switch m.tab {
            case 0:
                general
            case 1:
                checks
            case 2:
                network
                Connections()
            default:
                data
            }
        }
    }

    // MARK: - General

    private var general: some View {
        let c = m.ink
        return VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(ink: c, title: m.t("外观与语言", "Appearance & language")) {
                SettingRow(ink: c, title: m.t("主题外观", "Appearance")) {
                    PulseSegmentedControl(
                        ink: c,
                        options: [
                            PulseSegmentOption(
                                value: "system", label: m.t("跟随系统", "System"), icon: "circle.lefthalf.filled"),
                            PulseSegmentOption(value: "light", label: m.t("浅色", "Light"), icon: "sun.max"),
                            PulseSegmentOption(value: "dark", label: m.t("深色", "Dark"), icon: "moon.stars"),
                        ],
                        selection: m.set(\.appearance),
                        compact: true
                    )
                }

                SettingRow(ink: c, title: m.t("界面语言", "Language"), divider: false) {
                    PulseMenuPicker(
                        ink: c,
                        options: [
                            PulseMenuOption(value: "system", label: m.t("跟随系统", "System")),
                            PulseMenuOption(value: "zh", label: "简体中文"),
                            PulseMenuOption(value: "en", label: "English"),
                        ],
                        selection: m.set(\.language),
                        width: 148
                    )
                }
            }

            SettingsGroup(ink: c, title: m.t("启动与扫描", "Startup & discovery")) {
                SettingRow(
                    ink: c,
                    title: m.t("登录时静默启动", "Launch silently at login"),
                    subtitle: m.t("仅常驻菜单栏，不弹出主窗口", "Starts quietly in the menu bar")
                ) {
                    Toggle(
                        "",
                        isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { m.login($0) })
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("全局快捷键显示或隐藏窗口", "Global shortcut to toggle window"),
                    subtitle: "⌃⌥U"
                ) {
                    Toggle("", isOn: m.set(\.shortcut))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("深入扫描应用目录", "Deep scan application folders"),
                    subtitle: m.t("递归检索最多四层子目录中的应用包", "Scans nested folders up to four levels deep")
                ) {
                    Toggle("", isOn: m.set(\.deep))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("重新扫描本机应用", "Rescan this Mac"),
                    subtitle: m.t("只读更新本机应用清单与签名信息，不联网", "Refresh local metadata without network access"),
                    divider: false
                ) {
                    let scanning = m.busy && !m.scanOnline
                    PulseButton(
                        ink: c,
                        title: scanning ? m.t("扫描中…", "Scanning…") : m.t("重新扫描", "Rescan"),
                        icon: "arrow.triangle.2.circlepath",
                        kind: .secondary,
                        size: .small,
                        disabled: m.busy && !scanning,
                        loading: scanning
                    ) {
                        m.refresh(online: false, notifyOffline: true)
                    }
                }
            }

            SurfaceCard(ink: c, padding: 15) {
                HStack(spacing: 12) {
                    RadarMark()
                        .frame(width: 38, height: 38)
                        .shadow(color: c.accent.opacity(c.dark ? 0.32 : 0.2), radius: 5, y: 2)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("PulseUpdate")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(c.text)
                            SemanticPill(
                                text: "v" + appVersion,
                                foreground: c.accentText,
                                background: c.accentSoft
                            )
                        }
                        Text(m.t("关闭窗口后保留菜单栏常驻，按 ⌘Q 完全退出。", "Closing keeps the menu bar active. Quit with ⌘Q."))
                            .font(.system(size: 12))
                            .foregroundStyle(c.secondary)
                    }
                    Spacer()
                    PulseButton(
                        ink: c,
                        title: m.t("查看引导", "Show setup"),
                        kind: .secondary,
                        size: .small
                    ) {
                        m.step = 1
                    }
                }

                Rectangle().fill(c.line).frame(height: 1)

                SelfCheck()
            }
        }
    }

    // MARK: - Checks & Notifications

    private var checks: some View {
        let c = m.ink
        return VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(
                ink: c,
                title: m.t("后台调度", "Background scheduling"),
                footer: m.t(
                    "普通应用默认每天检查一次，星标应用按上方间隔执行；也可以在单个应用详情内覆盖。",
                    "Regular apps check daily by default. Starred apps use the interval above.")
            ) {
                SettingRow(
                    ink: c,
                    title: m.t("允许后台定期检查官方来源", "Periodically check official sources"),
                    subtitle: m.t("仅查询公开版本元数据，绝不自动安装", "Metadata checks only; nothing installs automatically")
                ) {
                    Toggle("", isOn: m.set(\.automatic))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingRow(ink: c, title: m.t("星标应用检查间隔", "Starred check interval"), divider: false) {
                    PulseSegmentedControl(
                        ink: c,
                        options: [15, 30, 60].map { PulseSegmentOption(value: $0, label: "\($0) min") },
                        selection: m.set(\.starMinutes),
                        compact: true
                    )
                }
            }

            SettingsGroup(ink: c, title: m.t("通知与免打扰", "Notifications & focus")) {
                SettingRow(
                    ink: c,
                    title: m.t("仅监控我的关注列表（专注清单）", "Monitor watchlist only"),
                    subtitle: m.t(
                        "更新中心、自动检查与菜单栏仅跟踪已关注的应用与工具",
                        "Updates tab, background checks, and menu bar only track watched items"
                    )
                ) {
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

                SettingRow(ink: c, title: m.t("系统通知", "System notifications")) {
                    Toggle(
                        "",
                        isOn: Binding(get: { m.config.notifications }, set: { m.permissions($0) })
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("忽略 Mac App Store 应用", "Ignore Mac App Store apps"),
                    subtitle: m.t(
                        "不检查也不提示未星标的商店应用（已星标应用除外）",
                        "Skip unstarred App Store updates; starred apps stay active"
                    )
                ) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { m.config.ignoreAppStore },
                            set: { m.setIgnoreAppStore($0, showToast: false) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("专注模式", "Focus on starred apps"),
                    subtitle: m.t("仅推送星标订阅的新版本提醒", "Only alert for starred apps")
                ) {
                    Toggle("", isOn: m.set(\.focus))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingRow(
                    ink: c,
                    title: m.t("免打扰时段", "Quiet hours"),
                    divider: m.config.quiet
                ) {
                    Toggle("", isOn: m.set(\.quiet))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if m.config.quiet {
                    SettingRow(ink: c, title: m.t("开始时间", "Start hour")) {
                        PrecisionStepper(
                            ink: c,
                            value: m.set(\.quietStart),
                            range: 0...23,
                            display: String(format: "%02d:00", m.config.quietStart)
                        )
                    }
                    SettingRow(ink: c, title: m.t("结束时间", "End hour"), divider: false) {
                        PrecisionStepper(
                            ink: c,
                            value: m.set(\.quietEnd),
                            range: 0...23,
                            display: String(format: "%02d:00", m.config.quietEnd)
                        )
                    }
                }
            }

            SettingsGroup(ink: c, title: m.t("节能与流量保护", "Power & network conservation")) {
                SettingRow(ink: c, title: m.t("低电量模式下暂停后台检查", "Suspend background checks in Low Power Mode")) {
                    Toggle("", isOn: m.set(\.lowPower))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                SettingRow(
                    ink: c,
                    title: m.t("避免在热点或受限网络下载安装包", "Avoid downloads on expensive or constrained networks"),
                    divider: false
                ) {
                    Toggle("", isOn: m.set(\.expensive))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Network & Sources

    private var network: some View {
        let c = m.ink
        return VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(ink: c, title: m.t("区域与代理", "Region & proxy")) {
                SettingRow(ink: c, title: m.t("App Store 地区", "App Store region")) {
                    PulseMenuPicker(
                        ink: c,
                        options: ["cn", "us", "hk", "jp", "gb", "sg"].map {
                            PulseMenuOption(value: $0, label: $0.uppercased())
                        },
                        selection: m.set(\.region),
                        width: 112
                    )
                }

                SettingRow(
                    ink: c,
                    title: m.t("连接方式", "Proxy mode"),
                    subtitle: m.t("仅影响 PulseUpdate 自身请求，不改动系统代理", "Applies only to PulseUpdate requests"),
                    divider: m.config.proxy == "custom"
                ) {
                    PulseSegmentedControl(
                        ink: c,
                        options: [
                            PulseSegmentOption(value: "system", label: m.t("跟随系统", "System")),
                            PulseSegmentOption(value: "direct", label: m.t("直连", "Direct")),
                            PulseSegmentOption(value: "custom", label: m.t("自定义", "Custom")),
                        ],
                        selection: m.set(\.proxy),
                        compact: true
                    )
                }

                if m.config.proxy == "custom" {
                    HStack(spacing: 10) {
                        PulseTextField(
                            ink: c, placeholder: "Host (e.g. 127.0.0.1)", text: m.set(\.proxyHost), monospaced: true
                        )
                        PulseTextField(
                            ink: c,
                            placeholder: "Port",
                            text: $portDraft,
                            monospaced: true
                        )
                        .frame(width: 96)
                        .onAppear { portDraft = String(m.config.proxyPort) }
                        .onChange(of: portDraft) { _, next in
                            if let v = Int(next.trimmed), (1...65535).contains(v), v != m.config.proxyPort {
                                m.change { $0.proxyPort = v }
                            }
                        }
                    }
                    .padding(14)
                }
            }

            SettingsGroup(
                ink: c,
                title: m.t("签名扩展规则", "Signed rule extensions"),
                footer: m.t(
                    "扩展规则仅提供公开版本检测元数据，无法授予任何安装包替换权限。",
                    "Rule extensions supply metadata only and never grant install permissions.")
            ) {
                SettingRow(
                    ink: c,
                    title: m.t("启用签名扩展规则同步", "Enable signed rule updates"),
                    divider: m.config.sync
                ) {
                    Toggle("", isOn: m.set(\.sync))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if m.config.sync {
                    VStack(alignment: .leading, spacing: 10) {
                        PulseTextField(ink: c, placeholder: "HTTPS URL", text: m.set(\.rulesURL), monospaced: true)
                        PulseTextField(
                            ink: c,
                            placeholder: "Ed25519 public key · Base64",
                            text: m.set(\.ruleKey),
                            monospaced: true
                        )
                        HStack {
                            Spacer()
                            PulseButton(
                                ink: c,
                                title: syncingRules ? m.t("同步中…", "Syncing…") : m.t("验证签名并同步", "Verify & sync"),
                                icon: "checkmark.seal",
                                kind: .subtle,
                                size: .small,
                                loading: syncingRules
                            ) {
                                syncingRules = true
                                Task {
                                    defer { syncingRules = false }
                                    do {
                                        try await Rules.sync(m.home, m.config)
                                        m.message(m.t("扩展规则已同步", "Rules synced"))
                                    } catch { m.fail(error) }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    // MARK: - Data & Privacy

    private var data: some View {
        let c = m.ink
        return VStack(alignment: .leading, spacing: 16) {
            if m.configError {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(c.danger)
                    Text(
                        m.t(
                            "当前配置文件无法读取，已保留原文件。可导入备份或恢复默认设置。",
                            "Configuration could not be read. Import a backup or reset.")
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(c.text)
                    Spacer()
                    PulseButton(
                        ink: c,
                        title: m.t("备份并重置", "Back up & reset"),
                        kind: .danger,
                        size: .small
                    ) {
                        do {
                            try m.home.restore(JSONEncoder().encode(Settings()))
                            m.configError = false
                            m.config = Settings()
                            m.refresh(online: false)
                        } catch { m.fail(error) }
                    }
                }
                .padding(14)
                .background(c.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(c.danger.opacity(0.28), lineWidth: 1)
                )
            }

            SettingsGroup(ink: c, title: m.t("隐私与备份保留策略", "Privacy & backup retention")) {
                SettingRow(
                    ink: c,
                    title: m.t("隐私模式", "Privacy mode"),
                    subtitle: m.t(
                        "隐藏侧栏置顶、安装路径与问题备忘，并静音通知", "Hides pinned apps, install paths, issue notes, and mutes alerts")
                ) {
                    Toggle("", isOn: m.set(\.privacy))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                SettingRow(ink: c, title: m.t("旧版应用包备份保留天数", "Keep app backups for")) {
                    PrecisionStepper(
                        ink: c,
                        value: m.set(\.backupDays),
                        range: 1...365,
                        display: m.t("\(m.config.backupDays) 天", "\(m.config.backupDays)d")
                    )
                }

                SettingRow(ink: c, title: m.t("本地备份空间上限", "Backup storage limit"), divider: false) {
                    PrecisionStepper(
                        ink: c,
                        value: m.set(\.backupGB),
                        range: 1...1000,
                        display: "\(m.config.backupGB) GB"
                    )
                }
            }

            SettingsGroup(
                ink: c,
                title: m.t("配置迁移与缓存", "Configuration & cache"),
                footer: m.t(
                    "导入配置前会自动备份原文件；联网授权、代理地址与钥匙串凭据不会随配置导出。",
                    "Imports back up existing settings automatically. Consent, proxy details, and Keychain secrets are excluded."
                )
            ) {
                HStack(spacing: 10) {
                    PulseButton(ink: c, title: m.t("导出设置", "Export"), icon: "square.and.arrow.up", kind: .secondary)
                    {
                        file(false)
                    }
                    PulseButton(
                        ink: c, title: m.t("导入设置", "Import"), icon: "square.and.arrow.down", kind: .secondary
                    ) {
                        file(true)
                    }
                    Spacer()
                    PulseButton(
                        ink: c,
                        title: clearingCache ? m.t("清理中…", "Clearing…") : m.t("清理检查缓存", "Clear cache"),
                        icon: "trash",
                        kind: .danger,
                        disabled: m.busy,
                        loading: clearingCache
                    ) {
                        clearingCache = true
                        let home = m.home
                        Task {
                            defer { clearingCache = false }
                            do {
                                try await Task.detached { try Store(home).clearCache() }.value
                                m.message(m.t("已清理检查缓存", "Cache cleared"))
                            } catch { m.fail(error) }
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private func file(_ importing: Bool) {
        let panel: NSSavePanel = importing ? NSOpenPanel() : NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "PulseUpdate.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let home = m.home
        Task {
            await m.save?.value
            do {
                let settings = try await Task.detached {
                    if importing {
                        try home.restore(Data(contentsOf: url))
                    } else {
                        try home.export().write(to: url, options: .atomic)
                    }
                    return try home.settings()
                }.value
                if importing {
                    m.configError = false
                    m.config = settings
                    m.changed?()
                    m.refresh(online: false)
                }
                m.message(m.t("完成", "Done"))
            } catch { m.fail(error) }
        }
    }
}

// MARK: - Onboarding Modal

struct Intro: View {
    @EnvironmentObject var m: Desk

    var body: some View {
        let c = m.ink
        ZStack {
            c.veil
                .ignoresSafeArea()
                .onTapGesture {}

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    RadarMark()
                        .frame(width: 44, height: 44)
                        .shadow(color: c.accent.opacity(0.28), radius: 8, y: 3)

                    Spacer()

                    // Step indicator dots
                    HStack(spacing: 6) {
                        ForEach(1...3, id: \.self) { index in
                            Capsule()
                                .fill(
                                    index == m.step
                                        ? c.accent : (index < m.step ? c.accent.opacity(0.4) : c.hairline)
                                )
                                .frame(width: index == m.step ? 18 : 6, height: 6)
                        }
                    }
                }

                switch m.step {
                case 1:
                    VStack(alignment: .leading, spacing: 8) {
                        Text(m.t("已识别 \(m.apps.count) 个本机项目", "Found \(m.apps.count) local items"))
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(c.text)
                        Text(
                            m.t(
                                "首次启动仅在本地读取应用元数据。点击「立即检查」后，PulseUpdate 会直连官方公开源核对版本，绝不在后台自动安装任何软件。",
                                "First launch only reads local app metadata. When you run a check, PulseUpdate queries official public feeds directly. Nothing ever installs automatically."
                            )
                        )
                        .font(.system(size: 13))
                        .lineSpacing(3.5)
                        .foregroundStyle(c.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(spacing: 8) {
                        introFact(
                            icon: "checkmark.shield",
                            text: m.t("核对代码签名、团队标识与架构兼容性", "Verifies code signatures, Team IDs & architecture"))
                        introFact(
                            icon: "arrow.uturn.backward.circle",
                            text: m.t("独立安装包先验证并保留备份，安装前逐一确认", "Stages verified packages with rollback backups"))
                    }
                    .padding(12)
                    .background(
                        c.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                case 2:
                    VStack(alignment: .leading, spacing: 6) {
                        Text(m.t("选择重点关注的应用", "Choose your favorites"))
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(c.text)
                        Text(
                            m.t(
                                "星标应用支持更高频的检查节奏与置顶快捷入口，可随时调整。",
                                "Starred apps stay pinned in the sidebar with faster check intervals.")
                        )
                        .font(.system(size: 12.5))
                        .foregroundStyle(c.secondary)
                    }

                    let suggested = m.apps.filter {
                        [
                            Catalog.codex, "com.google.antigravity", "notion.id", "com.microsoft.VSCode",
                            "com.tencent.xinWeChat",
                        ].contains($0.app.bundle)
                    }
                    if !suggested.isEmpty {
                        SettingsGroup(ink: c) {
                            ForEach(Array(suggested.enumerated()), id: \.element.id) { idx, f in
                                HStack(spacing: 10) {
                                    CleanAppIcon(f: f, size: 24)
                                    Text(f.app.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(c.text)
                                    Spacer()
                                    Toggle("", isOn: m.policy(f.id, \.star))
                                        .labelsHidden()
                                        .toggleStyle(.switch)
                                        .controlSize(.small)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                if idx < suggested.count - 1 {
                                    Rectangle().fill(c.line).frame(height: 1).padding(.leading, 46)
                                }
                            }
                        }
                    }

                default:
                    VStack(alignment: .leading, spacing: 6) {
                        Text(m.t("按你的节奏保持更新", "Choose how to stay informed"))
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(c.text)
                        Text(m.t("随时可在设置与菜单栏快速切换专注模式。", "Adjust anytime in Settings or from the menu bar."))
                            .font(.system(size: 12.5))
                            .foregroundStyle(c.secondary)
                    }

                    SettingsGroup(ink: c) {
                        SettingRow(ink: c, title: m.t("允许定期联网检查", "Enable periodic online checks")) {
                            Toggle("", isOn: m.set(\.automatic)).labelsHidden().toggleStyle(.switch).controlSize(
                                .small)
                        }
                        SettingRow(ink: c, title: m.t("发送系统通知", "Allow system notifications")) {
                            Toggle(
                                "",
                                isOn: Binding(get: { m.config.notifications }, set: { m.permissions($0) })
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        SettingRow(ink: c, title: m.t("登录时静默启动", "Start silently at login"), divider: false) {
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { SMAppService.mainApp.status == .enabled }, set: { m.login($0) })
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                    }
                }

                HStack {
                    PulseButton(ink: c, title: m.t("跳过", "Skip"), kind: .ghost, size: .regular) {
                        finish()
                    }
                    Spacer()
                    if m.step > 1 {
                        PulseButton(ink: c, title: m.t("上一步", "Back"), kind: .secondary, size: .regular) {
                            m.step -= 1
                        }
                    }
                    PulseButton(
                        ink: c,
                        title: m.step == 3 ? m.t("开始使用", "Get started") : m.t("继续", "Continue"),
                        trailingIcon: m.step == 3 ? "checkmark" : "arrow.right",
                        kind: .primary,
                        size: .regular
                    ) {
                        if m.step < 3 { m.step += 1 } else { finish() }
                    }
                }
                .padding(.top, 6)
            }
            .frame(width: 432)
            .padding(26)
            .background(c.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(c.hairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(c.dark ? 0.55 : 0.18), radius: 30, y: 12)
        }
    }

    private func introFact(icon: String, text: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(m.ink.accent)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(m.ink.text)
            Spacer()
        }
    }

    private func finish() {
        m.step = 0
        m.change { $0.onboarded = true }
        m.go(.all)
        if m.config.automatic { m.refresh(online: true, due: true) }
    }
}
