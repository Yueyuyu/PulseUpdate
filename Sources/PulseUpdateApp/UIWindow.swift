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

                    if m.hasLiveActivity {
                        liveActivityBanner
                            .zIndex(9)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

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
                            .onChange(of: m.filter) { proxy.scrollTo("top", anchor: .top) }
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
        .overlay(alignment: .bottom) {
            if !m.toast.isEmpty {
                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(c.verified)
                        Text(m.toast)
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    if !m.toastActionTitle.isEmpty {
                        Rectangle()
                            .fill(c.line)
                            .frame(width: 1, height: 13)
                        Button {
                            m.triggerToastAction()
                        } label: {
                            Text(m.toastActionTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(c.accentText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(c.surfaceElevated, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(c.hairline, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(c.dark ? 0.45 : 0.14), radius: 12, y: 4)
                .foregroundStyle(c.text)
                .padding(.bottom, 46)
                .allowsHitTesting(!m.toastActionTitle.isEmpty)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .disabled(m.hasModalOverlay)
        .overlay {
            ZStack {
                if m.step > 0 {
                    Intro()
                }
                if let b = m.pendingInstall {
                    InstallConfirmModal(
                        backup: b,
                        onCancel: { m.pendingInstall = nil },
                        onConfirm: {
                            let release = m.apps.first { $0.id == b.app.path }
                            m.pendingInstall = nil
                            m.confirm(b, release, restore: false)
                        }
                    )
                }
                if let b = m.pendingRestore {
                    RestoreConfirmModal(
                        backup: b,
                        onCancel: { m.pendingRestore = nil },
                        onConfirm: {
                            m.pendingRestore = nil
                            m.confirm(b, nil, restore: true)
                        }
                    )
                }
                if let list = m.pendingDeleteBackups, !list.isEmpty {
                    DeleteBackupsModal(
                        backups: list,
                        onCancel: { m.pendingDeleteBackups = nil },
                        onConfirm: {
                            m.pendingDeleteBackups = nil
                            m.deleteBackups(list)
                        }
                    )
                }
                if !m.alert.isEmpty {
                    AttentionModal(
                        message: m.alert,
                        actionTitle: m.alertActionTitle,
                        actionURL: m.alertActionURL,
                        onDismiss: { m.clearAlert() },
                        onAction: {
                            if let url = m.alertActionURL, !m.testing {
                                NSWorkspace.shared.open(url)
                            }
                            m.clearAlert()
                        }
                    )
                }
            }
            .animation(.easeOut(duration: 0.16), value: m.hasModalOverlay)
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

    private func navIndicator(_ p: Page) -> SidebarBadge {
        switch p {
        case .overview:
            return m.updates.count > 0 ? .count(m.updates.count) : .none
        case .tasks:
            return m.activeTaskCount > 0 ? .dot(c.verified) : .none
        case .sources:
            return m.issues.count > 0 ? .dot(c.warning) : .none
        default:
            return .none
        }
    }

    private func navItem(_ p: Page) -> some View {
        let selected = m.page == p
        return SidebarNavRow(
            ink: c,
            title: m.title(p),
            symbol: p.symbol,
            badge: navIndicator(p),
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
                    .font(.system(size: 19, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(c.text)
                    .lineLimit(1)

                Text(
                    m.lastCheck.map {
                        m.t("上次检查 ", "Checked ") + DateFormatHelper.stamp($0, zh: m.zh)
                    } ?? m.t("尚未联网检查 · 仅本机扫描", "Local scan only · not checked online")
                )
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(c.tertiary)
                .lineLimit(1)
            }

            Spacer(minLength: 10)

            if !showBack && ![.tasks, .settings].contains(m.page) {
                PulseSearchField(ink: c, placeholder: m.t("搜索应用或标识", "Search apps"), text: $m.query)
                    .frame(width: 186)
            }

            PulseButton(
                ink: c,
                title: m.busy ? m.t("停止检查", "Stop") : m.t("检查更新", "Check"),
                icon: m.busy ? "stop.fill" : "arrow.clockwise",
                kind: m.busy ? .subtle : .secondary,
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
        .padding(.top, 16)
        .padding(.bottom, 13)
        .background(c.surface)
    }

    // MARK: - Live Activity Banner

    @ViewBuilder
    private var liveActivityBanner: some View {
        let isInstall = m.installing
        let isQuitting = !isInstall && m.quittingAppId != nil
        let isActiveUpdate = !isInstall && !isQuitting && m.active != nil

        let tint: Color = isInstall ? c.verifiedSolid : c.accent
        let bg: Color =
            isInstall ? c.verifiedSoft.opacity(c.dark ? 0.55 : 0.78) : c.accentSoft.opacity(c.dark ? 0.48 : 0.72)

        let title: String = {
            if isInstall {
                return m.installingRestore
                    ? m.t("正在恢复 \(m.installingName)", "Restoring \(m.installingName)")
                    : m.t("正在安装 \(m.installingName)", "Installing \(m.installingName)")
            }
            if isQuitting {
                return m.t("正在退出 \(m.quittingAppName)", "Quitting \(m.quittingAppName)")
            }
            if isActiveUpdate {
                let name = m.activeAppName
                return name.isEmpty ? m.t("正在更新", "Updating") : m.t("正在更新 \(name)", "Updating \(name)")
            }
            return m.scanOnline ? m.t("正在检查更新", "Checking updates") : m.t("正在扫描本机", "Scanning Mac")
        }()

        let detail: String = {
            if isInstall { return m.installingStatus }
            if isQuitting { return m.t("退出完成后将弹出安装确认…", "Install confirmation will appear once exited…") }
            if isActiveUpdate { return m.activeStatus }
            return m.scanStatus
        }()

        let progressValue: Double? = {
            if isInstall { return m.installingProgress > 0 ? m.installingProgress : nil }
            if isQuitting { return nil }
            if isActiveUpdate { return m.stageProgress > 0 ? m.stageProgress : nil }
            return m.scanProgressFraction
        }()

        let metricText: String = {
            if isInstall, m.installingProgress > 0 {
                return "\(Int(min(100, (m.installingProgress * 100).rounded())))%"
            }
            if isActiveUpdate, m.stageProgress > 0 {
                return "\(Int(min(100, (m.stageProgress * 100).rounded())))%"
            }
            if !isInstall && !isQuitting && !isActiveUpdate && m.scanTotal > 1 {
                return "\(m.scanCompleted) / \(m.scanTotal)"
            }
            return ""
        }()

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                PulseSpinner(color: isInstall ? c.verified : c.accent, size: 12.5, lineWidth: 1.8)

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isInstall ? c.verified : c.accentText)
                    .lineLimit(1)

                if !detail.isEmpty {
                    Text("·")
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.tertiary)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 8)

                if isActiveUpdate && !m.queue.isEmpty {
                    SemanticPill(
                        text: m.t("另 \(m.queue.count) 项排队", "+\(m.queue.count) queued"),
                        foreground: c.secondary,
                        background: c.surface
                    )
                }

                if !metricText.isEmpty {
                    Text(metricText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isInstall ? c.verified : c.accentText)
                }

                if isActiveUpdate, let activeId = m.active {
                    Button {
                        m.cancel(activeId, pause: false)
                    } label: {
                        Text(m.t("取消", "Cancel"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(c.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(c.surface, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(c.line, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(bg)

            ActivityProgressBar(ink: c, value: progressValue, tint: tint, height: 2.5, rounded: false)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(c.line).frame(height: 1) }
    }

    // MARK: - Bottom Status Bar

    private var footer: some View {
        HStack(spacing: 10) {
            if m.installing {
                PulseSpinner(color: c.verified, size: 11.5, lineWidth: 1.7)
                Text(
                    m.installingStatus.isEmpty
                        ? m.t("正在安装 \(m.installingName)…", "Installing \(m.installingName)…")
                        : m.installingStatus
                )
                .foregroundStyle(c.verified)
                .lineLimit(1)
            } else if m.quittingAppId != nil {
                PulseSpinner(color: c.accent, size: 11.5, lineWidth: 1.7)
                Text(m.t("正在等待 \(m.quittingAppName) 退出…", "Waiting for \(m.quittingAppName) to quit…"))
                    .foregroundStyle(c.accentText)
                    .lineLimit(1)
            } else if m.active != nil {
                PulseSpinner(color: c.accent, size: 11.5, lineWidth: 1.7)
                Text(
                    m.activeStatus.isEmpty
                        ? m.t("正在更新 \(m.activeAppName)…", "Updating \(m.activeAppName)…")
                        : m.activeStatus
                )
                .foregroundStyle(c.accentText)
                .lineLimit(1)
            } else if m.busy {
                PulseSpinner(color: c.accent, size: 11.5, lineWidth: 1.7)
                Text(
                    (m.scanStatus.isEmpty ? m.t("正在检查官方来源…", "Checking official sources…") : m.scanStatus)
                        + (m.scanTotal > 1 ? " (\(m.scanCompleted)/\(m.scanTotal))" : "")
                )
                .monospacedDigit()
                .foregroundStyle(c.accentText)
                .lineLimit(1)
            } else {
                Text(m.t("已识别 \(m.apps.count) 个应用", "\(m.apps.count) apps"))
                    .monospacedDigit()
                    .foregroundStyle(c.tertiary)
                if !m.issues.isEmpty {
                    Text("·").foregroundStyle(c.tertiary.opacity(0.6))
                    Button {
                        m.go(.sources)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(c.warning)
                                .frame(width: 5.5, height: 5.5)
                            Text(m.t("\(m.issues.count) 项来源待查", "\(m.issues.count) source notices"))
                                .foregroundStyle(c.secondary)
                        }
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
                        .font(.system(size: 11, weight: .medium))
                    Text(m.config.focus ? m.t("仅提醒星标", "Starred only") : m.t("专注模式", "Focus"))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(m.config.focus ? c.accentText : c.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    m.config.focus ? c.accentSoft : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(c.secondary)
        .padding(.horizontal, 20)
        .frame(height: 33)
        .background(c.surface)
        .overlay(alignment: .top) { Rectangle().fill(c.line).frame(height: 1) }
        .clipped()
    }

    // MARK: - List View

    private func list(compactRow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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
                        let pendingDownloads = m.pendingLocalDownloadCount
                        let isReadyOnly = pendingDownloads == 0 && m.stagedReadyCount > 0
                        let isWorking = m.active != nil || m.installing || m.quittingAppId != nil
                        let ctaTitle: String = {
                            if m.installing { return m.t("正在安装…", "Installing…") }
                            if m.quittingAppId != nil { return m.t("正在退出应用…", "Quitting app…") }
                            if m.active != nil { return m.t("更新进行中…", "Updating…") }
                            if isReadyOnly { return m.t("安装已就绪", "Install ready") }
                            return m.t("一键更新 \(pendingDownloads) 项", "Update \(pendingDownloads)")
                        }()
                        PulseButton(
                            ink: c,
                            title: ctaTitle,
                            icon: isReadyOnly ? "checkmark.circle.fill" : "arrow.down.circle.fill",
                            kind: isReadyOnly ? .ready : .primary,
                            size: .small,
                            loading: isWorking
                        ) {
                            m.upgradeAllLocal()
                        }
                    }
                }
            }

            if m.page == .all && m.filter == 3 && m.config.ignoreAppStore {
                HStack(spacing: 10) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.secondary)
                    Text(
                        m.t(
                            "已全局忽略未星标的 Mac App Store 应用更新",
                            "Unstarred Mac App Store apps are globally muted"
                        )
                    )
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(c.secondary)
                    Spacer(minLength: 8)
                    PulseButton(
                        ink: c,
                        title: m.t("恢复商店检测", "Resume App Store"),
                        kind: .subtle,
                        size: .small
                    ) {
                        m.setIgnoreAppStore(false)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(c.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(c.line, lineWidth: 1)
                )
            }

            if m.shown.isEmpty {
                emptyContent
            } else if m.page == .overview && m.filter == 0 {
                groupedOverviewList(compactRow: compactRow)
            } else {
                if m.page == .overview && m.filter == 2 {
                    let hasUnstarredStore = m.shown.contains {
                        $0.app.owner == .store && !m.config.policy($0.id).star
                    }
                    if hasUnstarredStore {
                        HStack(spacing: 8) {
                            Spacer()
                            ignoreAppStoreButton(compactRow: compactRow)
                        }
                        .padding(.horizontal, 4)
                    }
                }
                appCard(items: m.shown, compactRow: compactRow)
            }
        }
    }

    @ViewBuilder
    private func groupedOverviewList(compactRow: Bool) -> some View {
        let directItems = m.shown.filter { $0.upgradeMethod.isLocalInstall }
        let externalItems = m.shown.filter { !$0.upgradeMethod.isLocalInstall }
        let hasAppStoreItems = externalItems.contains { $0.upgradeMethod == .appStore }
        let hasUnstarredStore = externalItems.contains {
            $0.app.owner == .store && !m.config.policy($0.id).star
        }

        VStack(alignment: .leading, spacing: 16) {
            if !directItems.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Text(m.t("可直接更新", "Ready to update"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(c.secondary)
                        Text("\(directItems.count)")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(c.accentText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(c.accentSoft, in: Capsule())
                        Spacer(minLength: 8)
                        Text(m.t("官方签名核验 · 自动备份回滚", "Signature verified · Auto rollback"))
                            .font(.system(size: 11))
                            .foregroundStyle(c.tertiary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 4)

                    appCard(items: directItems, compactRow: compactRow)
                }
            }

            if !externalItems.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Text(m.t("商店与官网渠道", "App Store & manual"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(c.secondary)
                        Text("\(externalItems.count)")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(c.tertiary)
                        Spacer(minLength: 8)
                        if hasUnstarredStore {
                            ignoreAppStoreButton(compactRow: compactRow)
                        }
                        if hasUnstarredStore && hasAppStoreItems {
                            Text("·")
                                .font(.system(size: 11.5))
                                .foregroundStyle(c.tertiary)
                        }
                        if hasAppStoreItems {
                            Button {
                                m.openAppStoreUpdates()
                            } label: {
                                HStack(spacing: 3) {
                                    Text(m.t("打开 App Store", "Open App Store"))
                                        .font(.system(size: 11.5, weight: .medium))
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(c.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4)

                    appCard(items: externalItems, compactRow: compactRow)
                }
            }
        }
    }

    private func ignoreAppStoreButton(compactRow: Bool) -> some View {
        Button {
            m.setIgnoreAppStore(true)
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10, weight: .semibold))
                Text(
                    compactRow
                        ? m.t("屏蔽商店", "Mute Store")
                        : m.t("忽略商店应用", "Ignore App Store")
                )
                .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(c.secondary)
        }
        .buttonStyle(.plain)
        .help(
            m.t(
                "忽略未星标的 Mac App Store 应用更新，可随时在设置或「已暂停或锁定」恢复",
                "Ignore unstarred Mac App Store apps; restore anytime in Settings or On hold"
            )
        )
    }

    private func appCard(items: [Finding], compactRow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, f in
                AppRow(f: f, compact: compactRow)
                if index < items.count - 1 {
                    Rectangle()
                        .fill(c.line.opacity(0.85))
                        .frame(height: 1)
                        .padding(.leading, compactRow ? 56 : 62)
                }
            }
        }
        .background(c.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(c.line, lineWidth: 1)
        )
        .shadow(color: c.cardShadow, radius: 4, y: 1.5)
    }

    private func pageFilterOptions() -> [PulseSegmentOption<Int>] {
        switch m.page {
        case .overview:
            [
                PulseSegmentOption(value: 0, label: m.t("全部", "All"), badge: m.updates.count),
                PulseSegmentOption(
                    value: 1, label: m.t("可直接更新", "Direct"), badge: m.localUpgradeCount),
                PulseSegmentOption(
                    value: 2, label: m.t("商店与官网", "Store & other"),
                    badge: max(0, m.updates.count - m.localUpgradeCount)
                ),
            ]
        case .all:
            [
                PulseSegmentOption(value: 0, label: m.t("全部", "All")),
                PulseSegmentOption(value: 1, label: m.t("已是最新", "Current")),
                PulseSegmentOption(value: 2, label: m.t("待确认", "Unconfirmed")),
                PulseSegmentOption(
                    value: 3,
                    label: m.t("已暂停或锁定", "On hold"),
                    badge: m.heldOrPausedCount
                ),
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
                actionTitle: m.busy ? m.t("正在检查更新…", "Checking…") : m.t("立即检查", "Check now"),
                actionLoading: m.busy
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

private enum SidebarBadge {
    case none
    case count(Int)
    case dot(Color)
}

private struct SidebarNavRow: View {
    let ink: Ink
    let title: String
    let symbol: String
    let badge: SidebarBadge
    let isSelected: Bool
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? ink.accent : ink.secondary)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? ink.text : ink.text.opacity(0.86))
                    .lineLimit(1)

                Spacer(minLength: 4)

                switch badge {
                case .none:
                    EmptyView()
                case .count(let n) where n > 0:
                    Text("\(n)")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? ink.accentText : ink.secondary)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? ink.surface : ink.surfaceSubtle.opacity(0.95),
                            in: Capsule()
                        )
                case .dot(let color):
                    Circle()
                        .fill(color)
                        .frame(width: 6.5, height: 6.5)
                        .padding(.trailing, 3)
                default:
                    EmptyView()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 31)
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
                CleanAppIcon(f: f, size: 19)
                Text(f.app.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? c.text : c.text.opacity(0.84))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if [.available, .published].contains(f.status) && !f.outdated {
                    Circle()
                        .fill(m.stagedBackup(for: f) != nil ? c.verified : c.accent)
                        .frame(width: 5.5, height: 5.5)
                        .padding(.trailing, 3)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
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

// MARK: - Precision App Row

struct AppRow: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var compact: Bool = false
    @LocalState private var hovered = false

    private var hasUpdate: Bool {
        !m.isHeldOrPaused(f) && [.available, .published].contains(f.status) && !f.outdated && f.release != nil
    }

    private var isWarningStatus: Bool {
        f.outdated || [.failed, .unknown, .conflict, .withdrawn, .incompatible].contains(f.status)
    }

    var body: some View {
        let c = m.ink
        let isSelected = m.selected == f.id
        let isStarred = m.config.policy(f.id).star
        let isActive = m.active == f.id
        let isInstalling = m.installingId == f.id
        let isQuitting = m.quittingAppId == f.id
        let isChecking = m.busy && m.checkingAppId == f.id
        let isQueued = m.queue.contains { $0.id == f.id }
        let staged = m.stagedBackup(for: f)
        let outcome = m.outcomes[f.id]

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CleanAppIcon(f: f, size: compact ? 34 : 36)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(f.app.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(c.text)
                            .lineLimit(1)

                        if f.release?.security == true && hasUpdate {
                            SemanticPill(
                                text: m.t("安全", "Security"),
                                foreground: c.danger,
                                background: c.dangerSoft
                            )
                        }

                        if isStarred || hovered {
                            Button {
                                m.star(f.id)
                            } label: {
                                Image(systemName: isStarred ? "star.fill" : "star")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(isStarred ? c.star : c.tertiary.opacity(0.75))
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help(m.t("切换星标", "Toggle star"))
                            .accessibilityLabel(m.t("切换星标", "Toggle star"))
                        }
                    }

                    // Clean version transition line (timestamps stay inside Inspector)
                    HStack(spacing: 5.5) {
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
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(c.tertiary)
                            Text(r.version)
                                .foregroundStyle(c.accentText)
                                .fontWeight(.semibold)
                        }

                        if !compact && m.page == .overview {
                            Text("·").foregroundStyle(c.tertiary.opacity(0.65))
                            if staged != nil {
                                Text(m.t("已核验 · 待安装", "Verified · Ready"))
                                    .foregroundStyle(c.verified)
                                    .fontWeight(.medium)
                            } else {
                                Text(m.upgradeMethodLabel(f))
                                    .foregroundStyle(c.tertiary)
                            }
                        }
                    }
                    .font(.system(size: 12))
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

                trailingColumn(
                    isSelected: isSelected, staged: staged, isActive: isActive, isQueued: isQueued,
                    isInstalling: isInstalling, isQuitting: isQuitting, isChecking: isChecking)
            }

            // Inline live progress or status tray directly inside the row
            if isInstalling {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(
                        ink: c,
                        value: m.installingProgress > 0 ? m.installingProgress : nil,
                        tint: c.verifiedSolid,
                        height: 3.5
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
                    .foregroundStyle(c.verified)
                }
                .padding(.leading, compact ? 46 : 50)
            } else if isQuitting {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 3.5)
                    Text(
                        m.t(
                            "正在请求退出 \(f.app.name)，完成后将弹出安装确认…",
                            "Quitting \(f.app.name) before install confirmation…")
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.accentText)
                    .lineLimit(1)
                }
                .padding(.leading, compact ? 46 : 50)
            } else if isActive {
                VStack(alignment: .leading, spacing: 5) {
                    if f.upgradeMethod.isPackageDownload {
                        ActivityProgressBar(
                            ink: c,
                            value: m.stageProgress > 0 ? m.stageProgress : nil,
                            tint: c.accent,
                            height: 3.5
                        )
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
                        ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 3.5)
                        Text(m.activeStatus)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, compact ? 46 : 50)
            } else if isChecking {
                VStack(alignment: .leading, spacing: 5) {
                    ActivityProgressBar(ink: c, value: nil, tint: c.accent, height: 3)
                    Text(m.scanStatus.isEmpty ? m.t("正在检查官方来源…", "Checking official source…") : m.scanStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(c.accentText)
                        .lineLimit(1)
                }
                .padding(.leading, compact ? 46 : 50)
            } else if let outcome, !outcome.isEmpty, m.page == .overview, staged == nil {
                Text(outcome)
                    .font(.system(size: 11.5))
                    .foregroundStyle(c.warning)
                    .padding(.leading, compact ? 46 : 48)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, compact ? 9 : 11)
        .frame(minHeight: compact ? 54 : 60)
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
            Divider()
            if hasUpdate, let r = f.release {
                Button(m.t("跳过版本 \(r.version)", "Skip version \(r.version)")) { m.skipRelease(f) }
            }
            let p = m.config.policy(f.id)
            if p.paused || p.locked || (!p.skip.isEmpty && p.skip == f.release?.key) {
                Button(m.t("恢复更新检查", "Resume update checks")) { m.resumeApp(f) }
            } else if !(m.config.ignoreAppStore && f.app.owner == .store && !p.star) {
                Button(m.t("暂停检查（不关注）", "Pause checks (ignore)")) { m.pauseApp(f) }
            }
            if !f.page.isEmpty && f.app.owner != .managed {
                Divider()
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
    private func trailingColumn(
        isSelected: Bool, staged: Backup?, isActive: Bool, isQueued: Bool, isInstalling: Bool, isQuitting: Bool,
        isChecking: Bool
    ) -> some View {
        let c = m.ink
        if m.page == .overview || (m.page == .stars && hasUpdate) {
            HStack(spacing: 6) {
                if m.page == .overview && hovered && !isActive && !isQueued && !isInstalling && !isQuitting {
                    SymbolButton(
                        ink: c,
                        sign: "eye.slash",
                        hint: m.t("忽略此应用（不再提示更新）", "Ignore app (pause checks)"),
                        size: 26
                    ) {
                        m.pauseApp(f)
                    }
                }
                inlineUpgradeAction(
                    staged: staged, isActive: isActive, isQueued: isQueued, isInstalling: isInstalling,
                    isQuitting: isQuitting)
            }
        } else if m.page == .all && m.filter == 3 {
            let p = m.config.policy(f.id)
            let isIndividuallyHeld = p.paused || p.locked || (!p.skip.isEmpty && p.skip == f.release?.key)
            HStack(spacing: 8) {
                if isIndividuallyHeld {
                    PulseButton(
                        ink: c,
                        title: m.t("恢复", "Resume"),
                        icon: "arrow.uturn.backward",
                        kind: .subtle,
                        size: .small
                    ) {
                        m.resumeApp(f)
                    }
                } else if m.config.ignoreAppStore && f.app.owner == .store && !p.star {
                    PulseButton(
                        ink: c,
                        title: m.t("单独关注", "Watch"),
                        icon: "star",
                        kind: .secondary,
                        size: .small
                    ) {
                        m.star(f.id)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? c.accent : c.tertiary)
            }
        } else if m.canEnableOptionalFeed(f) {
            PulseButton(
                ink: c,
                title: isChecking ? m.t("检查中…", "Checking…") : m.t("启用检测", "Enable"),
                icon: "antenna.radiowaves.left.and.right",
                kind: .subtle,
                size: .small,
                fixedWidth: compact ? 88 : 96,
                disabled: m.busy && !isChecking,
                loading: isChecking
            ) {
                m.enableOptionalFeed(f)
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
                        size: 26,
                        loading: isChecking
                    ) {
                        m.refresh(online: true, only: f.id)
                    }
                    .disabled(m.busy && !isChecking)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? c.accent : c.tertiary)
            }
        }
    }

    @ViewBuilder
    private func inlineUpgradeAction(
        staged: Backup?, isActive: Bool, isQueued: Bool, isInstalling: Bool, isQuitting: Bool
    ) -> some View {
        let c = m.ink
        let buttonWidth: CGFloat = compact ? 88 : 96
        if isInstalling {
            PulseButton(
                ink: c,
                title: m.installingRestore ? m.t("恢复中…", "Restoring…") : m.t("安装中…", "Installing…"),
                kind: .ready,
                size: .small,
                fixedWidth: buttonWidth,
                loading: true
            ) {}
        } else if isQuitting {
            PulseButton(
                ink: c,
                title: m.t("退出中…", "Quitting…"),
                kind: .secondary,
                size: .small,
                fixedWidth: buttonWidth,
                loading: true
            ) {}
        } else if isActive {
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
                kind: .ready,
                size: .small,
                fixedWidth: buttonWidth,
                disabled: m.installing || m.active != nil || m.quittingAppId != nil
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
                    disabled: m.installing || m.quittingAppId != nil
                ) {
                    m.startUpgrade(f)
                }
            case .appStore:
                PulseButton(
                    ink: c,
                    title: m.t("商店", "Store"),
                    trailingIcon: "arrow.up.right",
                    kind: .secondary,
                    size: .small,
                    fixedWidth: buttonWidth
                ) {
                    m.openAppStoreUpdates()
                }
            case .manual:
                PulseButton(
                    ink: c,
                    title: m.t("详情", "Details"),
                    kind: .secondary,
                    size: .small,
                    fixedWidth: buttonWidth
                ) {
                    m.inspect(f.id)
                }
            }
        }
    }
}
