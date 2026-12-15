import AppKit
import SwiftUI
import UpdateRadarCore

struct Dashboard: View {
    @EnvironmentObject var m: Desk
    var c: Ink { m.ink }

    var body: some View {
        GeometryReader { geometry in
            let wideInspector = geometry.size.width >= 960
            let sidebarWidth: CGFloat = geometry.size.width < 940 ? 192 : 212
            let inspectorWidth: CGFloat = geometry.size.width >= 1120 ? 396 : 368
            let supportsInspector = ![.tasks, .timeline, .settings].contains(m.page)
            let showSplitInspector = wideInspector && supportsInspector && m.current != nil
            let showFullInspector = !showSplitInspector && m.current != nil

            HStack(spacing: 0) {
                sidebar
                    .frame(width: sidebarWidth)

                Rectangle()
                    .fill(c.sidebarLine)
                    .frame(width: 1)

                VStack(spacing: 0) {
                    header(showBack: showFullInspector)
                        .zIndex(10)

                    Rectangle()
                        .fill(c.line)
                        .frame(height: 1)
                        .zIndex(10)

                    HStack(spacing: 0) {
                        ScrollViewReader { proxy in
                            ScrollView {
                                Color.clear.frame(height: 0).id("top")
                                Group {
                                    if showFullInspector, let f = m.current {
                                        Inspector(f: f, embedded: false)
                                    } else {
                                        switch m.page {
                                        case .settings: Preferences()
                                        case .tasks: TaskList()
                                        case .timeline: Timeline()
                                        default: list(compactRow: showSplitInspector)
                                        }
                                    }
                                }
                                .padding(.horizontal, showSplitInspector ? 18 : 24)
                                .padding(.top, 16)
                                .padding(.bottom, 22)
                            }
                            .scrollClipDisabled(false)
                            .clipped()
                            .onChange(of: m.page) { proxy.scrollTo("top", anchor: .top) }
                            .onChange(of: m.selected) {
                                if !showSplitInspector { proxy.scrollTo("top", anchor: .top) }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(c.canvas)
                        .clipped()

                        if showSplitInspector, let f = m.current {
                            Rectangle()
                                .fill(c.line)
                                .frame(width: 1)

                            InspectorPane(f: f)
                                .frame(width: inspectorWidth)
                                .clipped()
                        }
                    }
                    .clipped()
                    .zIndex(1)

                    footer
                        .zIndex(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(c.canvas)
                .clipped()
            }
            .foregroundStyle(c.text)
        }
        .background(c.canvas)
        .overlay(alignment: .top) {
            if !m.toast.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.verified)
                    Text(m.toast)
                        .font(.system(size: 13, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(c.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(c.hairline, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(c.dark ? 0.45 : 0.14), radius: 12, y: 5)
                .foregroundStyle(c.text)
                .padding(.top, 16)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .disabled(m.step > 0)
        .overlay { if m.step > 0 { Intro() } }
        .alert(
            m.t("需要处理", "Attention"),
            isPresented: Binding(get: { !m.alert.isEmpty }, set: { if !$0 { m.clearAlert() } })
        ) {
            if !m.alertActionTitle.isEmpty, let url = m.alertActionURL {
                Button(m.alertActionTitle) {
                    if !m.testing { NSWorkspace.shared.open(url) }
                    m.clearAlert()
                }
                Button(m.t("稍后", "Later"), role: .cancel) { m.clearAlert() }
            } else {
                Button(m.t("知道了", "OK")) { m.clearAlert() }
            }
        } message: {
            Text(m.alert)
        }
        .alert(
            m.t("确认本地安装", "Confirm installation"),
            isPresented: Binding(get: { m.pendingInstall != nil }, set: { if !$0 { m.pendingInstall = nil } }),
            presenting: m.pendingInstall
        ) { b in
            Button(m.t("取消", "Cancel"), role: .cancel) { m.pendingInstall = nil }
            Button(m.t("确认安装", "Install")) {
                let release = m.apps.first { $0.id == b.app.path }
                m.pendingInstall = nil
                m.confirm(b, release, restore: false)
            }
        } message: { b in
            Text(
                b.app.name + "  " + b.app.version + " → " + b.replacement.version + "\n" + b.app.path
                    + m.t(
                        "\n已完成官方签名与公证核验。安装将原子替换应用包，旧版自动保留在「备份与恢复」中（不修改用户数据）。",
                        "\nOfficial signature & notarization verified. The bundle will be swapped atomically and the previous copy kept in Backups."
                    )
            )
        }
        .alert(
            m.t("确认恢复旧版应用包", "Confirm restore"),
            isPresented: Binding(get: { m.pendingRestore != nil }, set: { if !$0 { m.pendingRestore = nil } }),
            presenting: m.pendingRestore
        ) { b in
            Button(m.t("取消", "Cancel"), role: .cancel) { m.pendingRestore = nil }
            Button(m.t("恢复旧包", "Restore")) {
                m.pendingRestore = nil
                m.confirm(b, nil, restore: true)
            }
        } message: { b in
            Text(
                b.app.name + "  " + b.replacement.version + " → " + b.app.version + "\n" + b.app.path
                    + m.t(
                        "\n仅交换应用包，无法撤销新版启动后已执行的用户数据迁移。",
                        "\nOnly the app bundle is restored. Data migrations already performed cannot be reversed."
                    )
            )
        }
        .environment(\.colorScheme, m.night ? .dark : .light)
        .tint(c.accent)
        .font(.system(size: 13))
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Brand lockup aligned below macOS traffic lights
            HStack(spacing: 9) {
                RadarMark()
                    .frame(width: 26, height: 26)
                    .shadow(color: c.accent.opacity(c.dark ? 0.35 : 0.22), radius: 5, y: 2)
                Text("PulseUpdate")
                    .font(.system(size: 15, weight: .bold))
                    .tracking(-0.2)
                    .foregroundStyle(c.text)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.top, 38)
            .padding(.bottom, 16)

            // Main workspace navigation
            ForEach([Page.overview, .stars, .all, .tasks], id: \.self) { p in
                navItem(p)
            }

            Rectangle()
                .fill(c.sidebarLine.opacity(0.8))
                .frame(height: 1)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)

            // Diagnostics & history
            ForEach([Page.timeline, .sources], id: \.self) { p in
                navItem(p)
            }

            // Pinned watchlist shortcuts
            if !m.config.privacy && !m.stars.isEmpty {
                Rectangle()
                    .fill(c.sidebarLine.opacity(0.8))
                    .frame(height: 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)

                Text(m.t("重点关注", "Pinned"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(c.tertiary)
                    .padding(.horizontal, 11)
                    .padding(.bottom, 4)

                ForEach(m.stars.prefix(4)) { f in
                    PinnedRow(f: f)
                }
            }

            Spacer(minLength: 8)

            Rectangle()
                .fill(c.sidebarLine.opacity(0.8))
                .frame(height: 1)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)

            navItem(.settings)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .background {
            ZStack {
                c.sidebarFallback
                VisualEffectBackdrop(material: .sidebar, blendingMode: .behindWindow, dark: c.dark)
                c.sidebarOverlay
            }
        }
    }

    private func navCount(_ p: Page) -> Int {
        switch p {
        case .overview: m.updates.count
        case .stars: m.stars.count
        case .tasks: m.actionableTasksCount
        case .sources: m.issues.count
        default: 0
        }
    }

    private func navItem(_ p: Page) -> some View {
        let selected = m.page == p
        let count = navCount(p)
        return SidebarNavRow(
            ink: c,
            title: m.title(p),
            symbol: p.symbol,
            count: count,
            isWarning: p == .sources,
            isSelected: selected
        ) {
            m.go(p)
        }
        .accessibilityIdentifier(p.rawValue)
    }

    // MARK: - Unified Header

    private func header(showBack: Bool) -> some View {
        HStack(spacing: 12) {
            if showBack {
                Button {
                    m.inspect(nil)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text(m.t("返回", "Back"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(c.text)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(c.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(c.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(Press())
                .keyboardShortcut(.cancelAction)
                .help(m.t("返回", "Back"))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(showBack ? (m.current?.app.name ?? m.title(m.page)) : m.title(m.page))
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(c.text)
                    .lineLimit(1)

                Text(
                    m.lastCheck.map {
                        m.t("上次检查 ", "Checked ") + DateFormatHelper.stamp($0, zh: m.zh)
                    } ?? m.t("尚未联网检查 · 仅本机扫描", "Local scan only · not checked online")
                )
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(c.secondary)
            }

            Spacer(minLength: 10)

            if !showBack && ![.tasks, .settings].contains(m.page) {
                PulseSearchField(ink: c, placeholder: m.t("搜索应用或标识", "Search apps"), text: $m.query)
                    .frame(width: 192)
            }

            PulseButton(
                ink: c,
                title: m.busy ? m.t("停止", "Stop") : m.t("立即检查", "Check now"),
                icon: m.busy ? "stop.fill" : "arrow.clockwise",
                kind: m.busy ? .secondary : .primary,
                size: .regular
            ) {
                if m.busy {
                    m.scanTask?.cancel()
                } else {
                    m.refresh(online: true, only: showBack ? m.selected : nil)
                }
            }
            .keyboardShortcut("r", modifiers: .command)
            .accessibilityIdentifier("check")
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .background(c.surface)
    }

    // MARK: - Bottom Status Bar

    private var footer: some View {
        HStack(spacing: 10) {
            if m.busy {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.78)
                Text(m.t("正在检查官方来源…", "Checking official sources…"))
                    .foregroundStyle(c.accentText)
            } else {
                HStack(spacing: 6) {
                    Circle()
                        .fill(m.issues.isEmpty ? c.verified : c.warning)
                        .frame(width: 6.5, height: 6.5)
                    Text(m.t("已识别 \(m.apps.count) 项", "\(m.apps.count) detected"))
                        .monospacedDigit()
                }
                if !m.issues.isEmpty {
                    Text("·").foregroundStyle(c.tertiary)
                    Button {
                        m.go(.sources)
                    } label: {
                        Text(m.t("\(m.issues.count) 项来源提示", "\(m.issues.count) source notices"))
                            .fontWeight(.medium)
                            .foregroundStyle(c.warning)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            if m.config.privacy {
                HStack(spacing: 4) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 11))
                    Text(m.t("隐私模式", "Privacy"))
                }
                .foregroundStyle(c.secondary)
            }

            Button {
                m.change { $0.focus.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: m.config.focus ? "moon.fill" : "moon")
                        .font(.system(size: 11.5, weight: .medium))
                    Text(m.config.focus ? m.t("仅提醒星标", "Starred only") : m.t("专注模式", "Focus"))
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(m.config.focus ? c.accentText : c.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    m.config.focus ? c.accentSoft : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 12))
        .foregroundStyle(c.secondary)
        .padding(.horizontal, 20)
        .frame(height: 36)
        .background(c.surface)
        .overlay(alignment: .top) { Rectangle().fill(c.line).frame(height: 1) }
        .clipped()
    }

    // MARK: - List View

    private func list(compactRow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if m.page == .overview && (m.lastCheck != nil || !m.updates.isEmpty) {
                overviewSummaryStrip
            }

            if m.page == .stars {
                Subscriptions()
            }

            let filterOptions = pageFilterOptions()
            if !filterOptions.isEmpty {
                HStack(spacing: 10) {
                    PulseSegmentedControl(
                        ink: c,
                        options: filterOptions,
                        selection: $m.filter,
                        compact: compactRow
                    )
                    Spacer(minLength: 8)
                    if m.page == .overview && m.localUpgradeCount > 0 {
                        PulseButton(
                            ink: c,
                            title: m.active != nil ? m.t("更新进行中…", "Updating…") : m.t("全部更新", "Update all"),
                            icon: "arrow.down.circle.fill",
                            kind: .primary,
                            size: .small,
                            disabled: m.active != nil || m.installing
                        ) {
                            m.upgradeAllLocal()
                        }
                    }
                }
            }

            if m.shown.isEmpty {
                emptyContent
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(m.shown.enumerated()), id: \.element.id) { index, f in
                        AppRow(f: f, compact: compactRow)
                        if index < m.shown.count - 1 {
                            Rectangle()
                                .fill(c.line)
                                .frame(height: 1)
                                .padding(.leading, compactRow ? 56 : 64)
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
    }

    private var overviewSummaryStrip: some View {
        HStack(spacing: 10) {
            SummaryMetricTile(
                ink: c,
                title: m.t("待更新", "Updates"),
                value: "\(m.updates.count)",
                accent: c.accent,
                active: m.filter == 0
            ) {
                m.filter = 0
            }
            SummaryMetricTile(
                ink: c,
                title: m.t("可本地一键更新", "Direct local update"),
                value: "\(m.localUpgradeCount)",
                accent: c.verified,
                active: m.filter == 1
            ) {
                m.filter = 1
            }
            SummaryMetricTile(
                ink: c,
                title: m.t("来源提示", "Notices"),
                value: "\(m.issues.count)",
                accent: m.issues.isEmpty ? c.secondary : c.warning,
                active: false
            ) {
                m.go(.sources)
            }
        }
    }

    private func pageFilterOptions() -> [PulseSegmentOption<Int>] {
        switch m.page {
        case .overview:
            [
                PulseSegmentOption(value: 0, label: m.t("全部", "All"), badge: m.updates.count),
                PulseSegmentOption(
                    value: 1, label: m.t("本地直装", "Direct update"), badge: m.localUpgradeCount),
                PulseSegmentOption(
                    value: 2, label: m.t("商店 / 其他", "Store & other"),
                    badge: max(0, m.updates.count - m.localUpgradeCount)
                ),
            ]
        case .all:
            [
                PulseSegmentOption(value: 0, label: m.t("全部", "All")),
                PulseSegmentOption(value: 1, label: m.t("已是最新", "Current")),
                PulseSegmentOption(value: 2, label: m.t("待确认", "Unconfirmed")),
                PulseSegmentOption(value: 3, label: m.t("已暂停或锁定", "On hold")),
            ]
        case .sources:
            [
                PulseSegmentOption(value: 0, label: m.t("需要关注", "Needs attention"), badge: m.issues.count),
                PulseSegmentOption(value: 1, label: m.t("已查询来源", "Checked sources")),
            ]
        default:
            []
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        if m.page == .overview && m.query.isEmpty && m.filter == 0 {
            EmptyStateView(
                ink: c,
                icon: m.lastCheck == nil ? "antenna.radiowaves.left.and.right" : "checkmark.seal",
                title: m.lastCheck == nil
                    ? m.t("开始检查软件更新", "Ready to check updates")
                    : m.t("所有应用均已核对完成", "No confirmed updates"),
                subtitle: m.t(
                    "点击「立即检查」访问各软件官方公开来源，也可以在「全部应用」查看本机版本与签名。",
                    "Check official publisher feeds or browse installed versions in Library."
                ),
                actionTitle: m.busy ? "" : m.t("立即检查", "Check now")
            ) {
                m.refresh(online: true)
            }
        } else {
            EmptyStateView(
                ink: c,
                icon: m.page.symbol,
                title: m.t("没有匹配的项目", "No matching items"),
                subtitle: m.t("尝试切换筛选条件、清空搜索词或添加新的订阅。", "Try another filter, clear search, or add a subscription.")
            )
        }
    }
}

// MARK: - Sidebar Subviews

private struct SidebarNavRow: View {
    let ink: Ink
    let title: String
    let symbol: String
    let count: Int
    let isWarning: Bool
    let isSelected: Bool
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? ink.accent : ink.secondary)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? ink.text : ink.text.opacity(0.88))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(
                            isWarning ? ink.warning : (isSelected ? ink.accentText : ink.secondary)
                        )
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            isWarning
                                ? ink.warningSoft
                                : (isSelected ? ink.surface : ink.surfaceSubtle.opacity(0.9)),
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                isSelected ? ink.accentSoft : (hovered ? ink.hover : .clear),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct PinnedRow: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    @LocalState private var hovered = false

    var body: some View {
        let c = m.ink
        let isSelected = m.selected == f.id
        Button {
            if m.page == .tasks || m.page == .timeline || m.page == .settings {
                m.go(.stars, f.id)
            } else {
                m.inspect(f.id)
            }
        } label: {
            HStack(spacing: 8) {
                CleanAppIcon(f: f, size: 20)
                Text(f.app.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? c.text : c.text.opacity(0.86))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if [.available, .published].contains(f.status) && !f.outdated {
                    Circle()
                        .fill(c.accent)
                        .frame(width: 6.5, height: 6.5)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 29)
            .background(
                isSelected ? c.accentSoft : (hovered ? c.hover : .clear),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct SummaryMetricTile: View {
    let ink: Ink
    let title: String
    let value: String
    let accent: Color
    let active: Bool
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                active
                    ? ink.accentSoft.opacity(ink.dark ? 0.55 : 0.65)
                    : (hovered ? ink.surfaceElevated : ink.surface),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(active ? ink.accentBorder : ink.hairline, lineWidth: 1)
            )
            .shadow(color: ink.cardShadow, radius: 4, y: 1.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onHover { hovered = $0 }
    }
}

// MARK: - Precision App Row

struct AppRow: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var compact: Bool = false
    @LocalState private var hovered = false

    private var hasUpdate: Bool {
        if let r = f.release, r.version != f.app.version && f.status != .unknown && !f.outdated {
            return true
        }
        return false
    }

    private var isWarningStatus: Bool {
        f.outdated || [.failed, .unknown, .conflict, .withdrawn, .incompatible].contains(f.status)
    }

    var body: some View {
        let c = m.ink
        let isSelected = m.selected == f.id
        let isStarred = m.config.policy(f.id).star
        let isActive = m.active == f.id
        let isQueued = m.queue.contains { $0.id == f.id }
        let staged = m.stagedBackup(for: f)
        let outcome = m.outcomes[f.id]

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CleanAppIcon(f: f, size: compact ? 34 : 38)

                VStack(alignment: .leading, spacing: 3.5) {
                    HStack(spacing: 5) {
                        Text(f.app.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(c.text)
                            .lineLimit(1)

                        if f.release?.security == true && hasUpdate {
                            SemanticPill(
                                text: m.t("重要", "Security"),
                                foreground: c.danger,
                                background: c.dangerSoft
                            )
                        }

                        Button {
                            m.star(f.id)
                        } label: {
                            Image(systemName: isStarred ? "star.fill" : "star")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isStarred ? c.star : c.tertiary.opacity(hovered ? 0.9 : 0.38))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .help(m.t("切换星标", "Toggle star"))
                        .accessibilityLabel(m.t("切换星标", "Toggle star"))
                    }

                    // Version transition line
                    HStack(spacing: 6) {
                        if !f.app.version.isEmpty {
                            Text(f.app.version)
                                .foregroundStyle(c.secondary)
                        } else if f.app.installed {
                            Text(m.t("本机版本未知", "Local version unknown"))
                                .foregroundStyle(c.secondary)
                        } else if f.release == nil {
                            Text(m.t("未安装", "Not installed"))
                                .foregroundStyle(c.secondary)
                        }

                        if hasUpdate, let r = f.release {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(c.tertiary)
                            Text(r.version)
                                .foregroundStyle(c.accentText)
                                .fontWeight(.semibold)
                        }

                        if !compact && m.page == .overview {
                            Text("·").foregroundStyle(c.tertiary)
                            Text(m.upgradeMethodLabel(f))
                                .foregroundStyle(f.upgradeMethod.isLocalInstall ? c.verified : c.tertiary)
                                .fontWeight(f.upgradeMethod.isLocalInstall ? .medium : .regular)
                            if let dateStr = f.release?.date, !dateStr.isEmpty {
                                Text("·").foregroundStyle(c.tertiary)
                                Text(DateFormatHelper.compactPublished(dateStr, zh: m.zh))
                                    .foregroundStyle(c.tertiary)
                            }
                        }
                    }
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .lineLimit(1)

                    // Source diagnostic details when in Sources view
                    if m.page == .sources && !f.sources.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(f.sources.indices, id: \.self) { i in
                                let e = f.sources[i]
                                let ok = e.detail.isEmpty
                                HStack(alignment: .top, spacing: 5) {
                                    Circle()
                                        .fill(ok ? c.verified : c.warning)
                                        .frame(width: 5.5, height: 5.5)
                                        .padding(.top, 4.5)
                                    Text(e.host + " · " + (ok ? "HTTP " + e.code : e.detail))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(ok ? c.secondary : c.warning)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                Spacer(minLength: 8)

                trailingColumn(isSelected: isSelected, staged: staged, isActive: isActive, isQueued: isQueued)
            }

            // Inline live progress or status tray directly inside the row
            if isActive {
                VStack(alignment: .leading, spacing: 4) {
                    if f.upgradeMethod.isPackageDownload {
                        if m.stageProgress > 0 {
                            ProgressView(value: min(1.0, m.stageProgress))
                                .progressViewStyle(.linear)
                                .tint(c.accent)
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                                .tint(c.accent)
                        }
                        HStack {
                            Text(m.activeStatus)
                                .lineLimit(1)
                            Spacer()
                            if m.stageProgress > 0 {
                                Text("\(Int(min(100, (m.stageProgress * 100).rounded())))%")
                                    .monospacedDigit()
                            }
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.secondary)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(c.accent)
                        Text(m.activeStatus)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, compact ? 46 : 50)
            } else if let outcome, !outcome.isEmpty, m.page == .overview {
                Text(outcome)
                    .font(.system(size: 11.5))
                    .foregroundStyle(staged != nil ? c.verified : c.warning)
                    .padding(.leading, compact ? 46 : 50)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, compact ? 10 : 12)
        .frame(minHeight: compact ? 58 : 66)
        .background(
            isSelected ? c.accentSoft.opacity(c.dark ? 0.55 : 0.72) : (hovered ? c.hover : .clear)
        )
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(c.accent)
                    .frame(width: 3)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { m.inspect(f.id) }
        .onHover { hovered = $0 }
        .contextMenu {
            if f.upgradeMethod.isLocalInstall {
                Button(m.t("立即本地更新", "Update locally")) { m.startUpgrade(f) }
            }
            Button(m.t("检查此应用", "Check this app")) { m.refresh(online: true, only: f.id) }
            Button(m.t("切换星标", "Toggle star")) { m.star(f.id) }
            if !f.page.isEmpty && f.app.owner != .managed {
                Button(m.t("前往官网", "Official page")) { m.open(f) }
            }
            if f.app.installed {
                Button(m.t("在访达中显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.id)])
                }
            }
        }
    }

    @ViewBuilder
    private func trailingColumn(isSelected: Bool, staged: Backup?, isActive: Bool, isQueued: Bool) -> some View {
        let c = m.ink
        if m.page == .overview || (m.page == .stars && hasUpdate) {
            HStack(spacing: 10) {
                inlineUpgradeAction(staged: staged, isActive: isActive, isQueued: isQueued)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? c.accent : c.tertiary)
                    .frame(width: 10)
            }
        } else if m.canEnableOptionalFeed(f) {
            HStack(spacing: 10) {
                PulseButton(
                    ink: c,
                    title: m.t("启用检测", "Enable"),
                    icon: "antenna.radiowaves.left.and.right",
                    kind: .subtle,
                    size: .small,
                    fixedWidth: compact ? 90 : 98,
                    disabled: m.busy
                ) {
                    m.enableOptionalFeed(f)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? c.accent : c.tertiary)
                    .frame(width: 10)
            }
        } else {
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(
                                isWarningStatus
                                    ? c.warning
                                    : (hasUpdate
                                        ? c.accent : (f.status == .current ? c.verified : c.tertiary))
                            )
                            .frame(width: 6, height: 6)
                        Text(m.status(f))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(
                                isWarningStatus
                                    ? c.warning
                                    : (hasUpdate
                                        ? c.accentText : (f.status == .current ? c.verified : c.secondary))
                            )
                    }
                    Text(m.channel(f.app))
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.tertiary)
                }
                .fixedSize()

                if m.page == .sources && !compact {
                    SymbolButton(
                        ink: c,
                        sign: "arrow.clockwise",
                        hint: m.t("重新检查此应用", "Recheck this app"),
                        size: 26
                    ) {
                        m.refresh(online: true, only: f.id)
                    }
                    .disabled(m.busy)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? c.accent : c.tertiary)
            }
        }
    }

    @ViewBuilder
    private func inlineUpgradeAction(staged: Backup?, isActive: Bool, isQueued: Bool) -> some View {
        let c = m.ink
        let buttonWidth: CGFloat = compact ? 90 : 98
        if isActive {
            HStack(spacing: 5) {
                if f.upgradeMethod.isPackageDownload {
                    PulseButton(ink: c, title: m.t("暂停", "Pause"), kind: .secondary, size: .small) {
                        m.cancel(f.id, pause: true)
                    }
                }
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .ghost, size: .small) {
                    m.cancel(f.id, pause: false)
                }
            }
        } else if isQueued {
            HStack(spacing: 5) {
                SemanticPill(text: m.t("排队中", "Queued"), foreground: c.secondary, background: c.surfaceSubtle)
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .ghost, size: .small) {
                    m.cancel(f.id, pause: false)
                }
            }
        } else if let staged {
            let running = !NSRunningApplication.runningApplications(withBundleIdentifier: f.app.bundle)
                .filter { $0.bundleURL?.path == f.app.path }.isEmpty
            PulseButton(
                ink: c,
                title: running ? m.t("退出并安装", "Quit & install") : m.t("立即安装", "Install"),
                icon: "checkmark.circle.fill",
                kind: .primary,
                size: .small,
                fixedWidth: buttonWidth,
                disabled: m.installing || m.active != nil
            ) {
                m.requestInstall(staged)
            }
        } else {
            switch f.upgradeMethod {
            case .verifiedPackage, .signedDirect, .homebrewCask, .homebrewFormula, .npmGlobal, .masCLI:
                let label =
                    m.paused.contains(f.id)
                    ? m.t("继续", "Resume")
                    : (m.outcomes[f.id] != nil ? m.t("重试", "Retry") : m.t("更新", "Update"))
                PulseButton(
                    ink: c,
                    title: label,
                    icon: m.paused.contains(f.id) ? "play.fill" : "arrow.down.circle",
                    kind: .subtle,
                    size: .small,
                    fixedWidth: buttonWidth,
                    disabled: m.installing
                ) {
                    m.startUpgrade(f)
                }
            case .appStore:
                PulseButton(
                    ink: c,
                    title: m.t("商店更新", "App Store"),
                    icon: "bag",
                    kind: .secondary,
                    size: .small,
                    fixedWidth: buttonWidth
                ) {
                    m.openAppStoreUpdates()
                }
            case .manual:
                PulseButton(
                    ink: c,
                    title: m.t("查看详情", "Details"),
                    kind: .ghost,
                    size: .small,
                    fixedWidth: buttonWidth
                ) {
                    m.inspect(f.id)
                }
            }
        }
    }
}
