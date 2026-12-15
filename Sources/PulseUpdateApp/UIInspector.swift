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
                SymbolButton(
                    ink: c,
                    sign: "arrow.clockwise",
                    hint: m.t("检查此应用", "Check this app"),
                    size: 26
                ) {
                    m.refresh(online: true, only: f.id)
                }
                .disabled(m.busy)

                SymbolButton(
                    ink: c,
                    sign: m.config.policy(f.id).star ? "star.fill" : "star",
                    hint: m.t("星标", "Star"),
                    active: m.config.policy(f.id).star,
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
        if let r = f.release, r.version != f.app.version && f.status != .unknown && !f.outdated {
            return true
        }
        return false
    }

    private var isWarning: Bool {
        f.outdated || [.failed, .unknown, .conflict, .withdrawn, .incompatible].contains(f.status)
    }

    private var adviceTone: (Color, Color, String) {
        if isWarning { return (c.warning, c.warningSoft, "exclamationmark.triangle.fill") }
        if f.release?.security == true { return (c.danger, c.dangerSoft, "shield.lefthalf.filled") }
        if f.status == .available && f.canStage { return (c.verified, c.verifiedSoft, "checkmark.shield.fill") }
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
        if f.app.owner == .brew {
            return m.t("由 Homebrew 管理，请通过原包管理器升级。", "Use the original Homebrew installation channel.")
        }
        if f.release?.security == true {
            return m.t("厂商标记为重要更新，建议优先查看说明。", "Publisher marked this critical. Review the notes promptly.")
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
        if f.status == .available && f.canStage {
            return m.t("可下载核验。安装前需再次确认目标和签名。", "Eligible for verification. Confirm the target before installing.")
        }
        return m.t("优先使用应用内更新或官方渠道。", "Use the built-in updater or official channel.")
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
                    HStack(spacing: 6) {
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
                        if f.canStage {
                            SemanticPill(
                                text: m.t("可核验", "Verifiable"),
                                foreground: c.verified,
                                background: c.verifiedSoft
                            )
                        }
                    }
                    Text(f.app.bundle + " · " + m.channel(f.app))
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 4)

                if !embedded {
                    SymbolButton(
                        ink: c,
                        sign: p.star ? "star.fill" : "star",
                        hint: m.t("星标", "Star"),
                        active: p.star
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
                }

                if let r = f.release {
                    let compareSymbol =
                        f.status == .unknown || f.status == .conflict
                        ? "arrow.left.arrow.right"
                        : (f.status == .current ? "equal" : "arrow.right")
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
                    }
                }

                Spacer(minLength: 4)

                if let r = f.release, !r.date.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(m.t("发布时间", "Published"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(
                            embedded
                                ? DateFormatHelper.compactPublished(r.date, zh: m.zh)
                                : DateFormatHelper.published(r.date, zh: m.zh)
                        )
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

            // Primary contextual actions
            WrapFlowLayout(spacing: 8, lineSpacing: 8) {
                if f.canStage {
                    PulseButton(
                        ink: c,
                        title: m.t("在任务中心处理", "Manage in Tasks"),
                        icon: "arrow.down.circle",
                        kind: .primary,
                        size: .regular
                    ) {
                        m.go(.tasks)
                    }
                }
                if !f.page.isEmpty && f.app.owner != .managed {
                    PulseButton(
                        ink: c,
                        title: m.t("前往官方渠道", "Official site"),
                        trailingIcon: "arrow.up.right",
                        kind: f.canStage ? .secondary : .subtle,
                        size: .regular
                    ) {
                        m.open(f)
                    }
                }
                if f.app.installed && !embedded {
                    PulseButton(
                        ink: c,
                        title: m.t("在访达中显示", "Reveal"),
                        icon: "folder",
                        kind: .ghost,
                        size: .regular
                    ) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.id)])
                    }
                }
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
                            disabled: m.summarizing || m.testing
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
                    PulseButton(
                        ink: c,
                        title: m.t("重新检查", "Recheck"),
                        icon: "arrow.clockwise",
                        kind: .secondary,
                        size: .small,
                        disabled: m.busy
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

            if f.app.bundle == Catalog.codex || !f.app.feed.isEmpty || !f.app.sparkle.isEmpty
                || !f.app.github.isEmpty
            {
                if f.app.bundle == Catalog.codex || Catalog.builtins[f.app.bundle] == nil {
                    let feedList = [f.app.feed, f.app.sparkle, f.app.github].filter { !$0.isEmpty }.joined(
                        separator: " ")
                    SettingsGroup(
                        ink: c,
                        title: m.t("可选公开源授权", "Optional public feed"),
                        footer: f.app.bundle != Catalog.codex ? feedList : ""
                    ) {
                        SettingRow(
                            ink: c,
                            title: m.t("允许检查公开源", "Allow public feed checks"),
                            subtitle: m.t("可能早于客户端灰度推送", "May appear before in-app rollout"),
                            divider: false
                        ) {
                            Toggle("", isOn: m.policy(f.id, \.early))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Per-App Policy

    private var policySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(ink: c, title: m.t("检查与提醒开关", "Monitoring controls")) {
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

// MARK: - Watchlist Subscriptions Toolbar

struct Subscriptions: View {
    @EnvironmentObject var m: Desk

    var body: some View {
        let c = m.ink
        SettingsGroup(
            ink: c,
            title: m.t("添加独立订阅", "Add watch subscription"),
            footer: m.t(
                "卸载后仍继续追踪发布。已安装应用可在右侧详情中配置独立提醒。", "Keep watching after uninstall. Configure reminders in Inspector."
            )
        ) {
            SettingRow(ink: c, title: m.t("内置软件或工具", "Built-in catalog")) {
                let ids =
                    Catalog.builtins.keys.sorted() + [
                        "npm:@openai/codex",
                        "npm:@anthropic-ai/claude-code",
                        "npm:@google/gemini-cli",
                    ]
                HStack(spacing: 8) {
                    PulseMenuPicker(
                        ink: c,
                        options: [PulseMenuOption(value: "", label: m.t("选择软件或工具", "Select an app or tool"))]
                            + ids.map { PulseMenuOption(value: $0, label: Catalog.watch($0).name) },
                        selection: $m.subscription,
                        width: 196
                    )

                    PulseButton(
                        ink: c,
                        title: m.t("添加", "Add"),
                        icon: "plus",
                        kind: .primary,
                        size: .regular,
                        disabled: m.subscription.isEmpty || m.busy
                    ) {
                        m.watch(m.subscription)
                    }
                }
            }

            SettingRow(ink: c, title: "GitHub Releases", divider: false) {
                HStack(spacing: 8) {
                    PulseTextField(ink: c, placeholder: "owner/repo", text: $m.repo, monospaced: true)
                        .frame(width: 196)

                    PulseButton(
                        ink: c,
                        title: m.t("订阅发布", "Watch"),
                        kind: .secondary,
                        size: .regular,
                        disabled: m.busy || m.repo.trimmed.isEmpty
                    ) {
                        m.watch("gh:" + m.repo.trimmed)
                    }
                }
            }
        }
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
