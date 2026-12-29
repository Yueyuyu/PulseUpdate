import AppKit
import ServiceManagement
import SwiftUI
import UpdateRadarCore
import UserNotifications

enum Page: String, CaseIterable {
    case overview, stars, all, tasks, timeline, sources, settings
    var symbol: String {
        switch self {
        case .overview: "arrow.down.circle"
        case .stars: "star"
        case .all: "square.grid.2x2"
        case .tasks: "archivebox"
        case .timeline: "clock.arrow.circlepath"
        case .sources: "antenna.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }
}
@MainActor final class Desk: ObservableObject {
    let home: Home
    @Published var config = Settings()
    @Published var apps = [Finding]()
    @Published var customRecipes = [String: Recipe]()
    @Published var history = [Event]()
    @Published var icons = [String: NSImage]()
    @Published var page = Page.overview
    @Published var selected: String?
    @Published var query = ""
    @Published var filter = 0
    @Published var step = 0
    @Published var tab = 0
    @Published var inspectorTab = 0
    @Published var busy = false
    @Published var scanOnline = false
    @Published var scanStatus = ""
    @Published var scanCompleted = 0
    @Published var scanTotal = 0
    @Published var checkingAppId: String?
    @Published var toast = ""
    @Published var toastTone: ToastTone = .success
    @Published var toastActionTitle = ""
    private var toastAction: (() -> Void)?
    private var toastGeneration = 0
    @Published var alert = ""
    @Published var alertActionTitle = ""
    @Published var alertActionURL: URL?
    @Published var ready = false
    @Published var subscription = ""
    @Published var repo = ""
    @Published var note = ""
    @Published var summary = ""
    @Published var summarizing = false
    @Published var vault = [Backup]()
    @Published var queue = [Finding]()
    @Published var active: String?
    @Published var activeStatus = ""
    @Published var stageProgress = 0.0
    @Published var outcomes = [String: String]()
    @Published var paused = Set<String>()
    @Published var installing = false
    @Published var installingId: String?
    @Published var installingBackupId: String?
    @Published var installingName = ""
    @Published var installingStatus = ""
    @Published var installingProgress = 0.0
    @Published var installingRestore = false
    @Published var quittingAppId: String?
    @Published var quittingAppName = ""
    @Published var launchingBackupId: String?
    @Published var deletingBackups = false
    @Published var pendingInstall: Backup?
    @Published var pendingRestore: Backup?
    @Published var pendingDeleteBackups: [Backup]?
    var autoPromptIds = Set<String>()
    var download: Task<Void, Never>?
    var rulesChecked: Date?
    @Published var lastCheck: Date?
    @Published var configError = false
    var changed: (() -> Void)?
    var savesPending = 0
    var save: Task<Void, Never>?
    var scanTask: Task<Void, Never>?
    var testing = false
    var night: Bool {
        config.appearance == "dark"
            || config.appearance == "system"
                && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    var ink: Ink { Ink(dark: night) }
    var zh: Bool {
        config.language == "zh"
            || (config.language == "system" && (Locale.preferredLanguages.first ?? "").hasPrefix("zh"))
    }
    func t(_ cn: String, _ en: String) -> String { zh ? cn : en }
    var updates: [Finding] {
        apps.filter { f in
            let p = config.policy(f.id)
            return !config.excludedByWatchlist(f.app) && !config.ignored(f.app) && !p.locked && !f.outdated
                && p.skip != f.release?.key && [.available, .published].contains(f.status)
        }.sorted { lhs, rhs in
            let lRank = updatePriorityRank(lhs)
            let rRank = updatePriorityRank(rhs)
            if lRank != rRank { return lRank < rRank }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }
    }
    func isHeldOrPaused(_ f: Finding) -> Bool {
        let p = config.policy(f.id)
        return config.ignored(f.app) || p.locked || (!p.skip.isEmpty && p.skip == f.release?.key)
    }
    var heldOrPausedCount: Int { apps.filter { isHeldOrPaused($0) }.count }
    private func updatePriorityRank(_ f: Finding) -> Int {
        let isStaged = stagedBackup(for: f) != nil
        let isStarred = config.watched(f.app)
        let isLocal = f.upgradeMethod.isLocalInstall
        if isStaged { return isStarred ? 0 : 1 }
        if isLocal { return isStarred ? 2 : 3 }
        return isStarred ? 4 : 5
    }
    var stars: [Finding] { apps.filter { config.watched($0.app) } }
    var issues: [Finding] {
        apps.filter {
            !config.excludedByWatchlist($0.app)
                && ($0.outdated || [.failed, .conflict, .withdrawn, .unknown].contains($0.status)
                    || $0.sources.contains { !$0.detail.isEmpty })
        }
    }
    var verifiableCount: Int { updates.filter(\.canStage).count }
    var localUpgradeCount: Int { updates.filter { $0.upgradeMethod.isLocalInstall }.count }
    var stagedReadyCount: Int { vault.filter { $0.state == "staged" }.count }
    var activeTaskCount: Int { stagedReadyCount + (active == nil ? 0 : 1) + queue.count }
    var actionableTasksCount: Int { vault.count + (active == nil ? 0 : 1) + queue.count }
    var pendingLocalDownloadCount: Int {
        updates.filter { $0.upgradeMethod.isLocalInstall && stagedBackup(for: $0) == nil }.count
    }
    func stagedBackup(for f: Finding) -> Backup? {
        vault.first { $0.matchesStaged(f) }
    }
    var hasLiveActivity: Bool {
        busy || installing || quittingAppId != nil || active != nil
    }
    var hasModalOverlay: Bool {
        step > 0 || pendingInstall != nil || pendingRestore != nil || pendingDeleteBackups != nil || !alert.isEmpty
    }
    var scanProgressFraction: Double? {
        scanTotal > 0 ? min(1, Double(scanCompleted) / Double(scanTotal)) : nil
    }
    var activeAppName: String {
        active.flatMap { id in apps.first { $0.id == id }?.app.name } ?? ""
    }
    var current: Finding? { apps.first { $0.id == selected } }
    var shown: [Finding] {
        let base: [Finding]
        switch page {
        case .overview:
            base =
                filter == 1
                ? updates.filter { $0.upgradeMethod.isLocalInstall }
                : filter == 2 ? updates.filter { !$0.upgradeMethod.isLocalInstall } : updates
        case .stars: base = stars
        case .sources: base = filter == 0 ? issues : apps.filter { !$0.sources.isEmpty }
        case .all:
            base = apps.filter { f in
                if filter == 0 { return true }
                if filter == 3 { return isHeldOrPaused(f) }
                if isHeldOrPaused(f) { return false }
                if filter == 1 { return f.status == .current }
                return [.failed, .unavailable, .unknown, .unchecked].contains(f.status)
            }
        default: base = []
        }
        return base.filter {
            query.isEmpty || $0.app.name.localizedCaseInsensitiveContains(query)
                || $0.app.bundle.localizedCaseInsensitiveContains(query)
        }
    }
    init(home: Home = Home()) { self.home = home }
    func title(_ p: Page) -> String {
        switch p {
        case .overview: t("更新中心", "Updates")
        case .stars: t("我的关注", "Watchlist")
        case .all: t("全部应用", "Library")
        case .tasks: t("备份与恢复", "Backups")
        case .timeline: t("版本历史", "History")
        case .sources: t("来源管理", "Sources")
        case .settings: t("设置", "Settings")
        }
    }
    func label(_ s: Status) -> String {
        switch s {
        case .available: t("有新版本", "Update found")
        case .unchecked: t("尚未检查", "Unchecked")
        case .current: t("与来源一致", "Up to date")
        case .newerLocal: t("本机版本较新", "Local is newer")
        case .published: t("公开源已发布", "Published")
        case .incompatible: t("版本不兼容", "Incompatible")
        case .conflict: t("来源冲突", "Conflict")
        case .withdrawn: t("来源版本回退", "Release changed")
        case .paused: t("已暂停", "Paused")
        case .held: t("已锁定或跳过", "On hold")
        case .unknown: t("版本无法比较", "Not comparable")
        case .unavailable: t("未启用检测", "No active feed")
        case .failed: t("未能确认", "Check failed")
        }
    }
    func status(_ f: Finding) -> String {
        let p = config.policy(f.id)
        if config.ignored(f.app) { return label(.paused) }
        if p.locked || (!p.skip.isEmpty && p.skip == f.release?.key) { return label(.held) }
        if f.outdated { return t("缓存已过期", "Outdated cache") }
        if [.paused, .held].contains(f.status) { return label(.unchecked) }
        return label(f.status)
    }
    func upgradeMethodLabel(_ f: Finding) -> String {
        switch f.upgradeMethod {
        case .verifiedPackage: t("官方核验包", "Verified")
        case .signedDirect: t("官方直装", "Direct")
        case .officialDirect: f.isFromGitHub ? t("官方开源直装", "Official OSS") : t("官方直装", "Direct")
        case .homebrewCask, .homebrewFormula: "Homebrew"
        case .npmGlobal: "npm"
        case .selfUpdateCLI: t("官方自更新", "Self-update")
        case .masCLI: "App Store (mas)"
        case .appStore: "App Store"
        case .manual: channelLabel(f)
        }
    }
    func channelLabel(_ f: Finding) -> String {
        if f.isFromGitHub {
            if f.app.owner == .unknown { return t("GitHub 开源 · 未公证", "GitHub · Unsigned") }
            if f.app.owner == .tool { return t("GitHub 工具", "GitHub tool") }
        }
        return channel(f.app)
    }
    func openAppStoreUpdates() {
        guard !testing, let url = URL(string: "macappstore://showUpdatesPage") else { return }
        if !NSWorkspace.shared.open(url) {
            message(t("无法打开 Mac App Store", "Unable to open App Store"))
        }
    }
    func channel(_ a: App) -> String {
        switch a.owner {
        case .store: "App Store"
        case .managed: t("由组织管理", "Managed")
        case .helper: t("厂商组件", "Privileged helper")
        case .vendor: t("厂商渠道", "Vendor")
        case .independent: t("独立应用", "Direct")
        case .brew: "Homebrew"
        case .unknown: t("签名身份未知", "Unknown identity")
        case .tool: t("开发工具", "Developer tool")
        case .subscription: t("仅订阅", "Watch only")
        }
    }
    func go(_ p: Page, _ id: String? = nil) {
        selected = id
        page = p
        query = ""
        note = ""
        summary = ""
        filter = 0
        tab = 0
        inspectorTab = 0
    }
    func inspect(_ id: String?) {
        guard selected != id else { return }
        selected = id
        note = ""
        summary = ""
        inspectorTab = 0
    }
    func message(
        _ text: String, tone: ToastTone? = nil, actionTitle: String = "", action: (() -> Void)? = nil
    ) {
        let resolvedTone = tone ?? Self.inferToastTone(text)
        toastGeneration += 1
        let gen = toastGeneration
        toast = text
        toastTone = resolvedTone
        toastActionTitle = actionTitle
        toastAction = action
        let duration: Double = action != nil ? 7.0 : (resolvedTone == .error ? 6.0 : 4.0)
        Task {
            try? await Task.sleep(for: .seconds(duration))
            if toastGeneration == gen {
                toast = ""
                toastActionTitle = ""
                toastAction = nil
            }
        }
    }
    static func inferToastTone(_ text: String) -> ToastTone {
        let lower = text.lowercased()
        let errorTokens = [
            "失败", "无法", "损坏", "已阻断", "拒绝安装", " update failed", "unable to", "unavailable",
            "blocked:", "rejected", "connection refused",
        ]
        if errorTokens.contains(where: { lower.contains($0) }) {
            return .error
        }
        let warningTokens = [
            "未确认", "另核对", "请输入有效", "请先从备份", "已取消", "已暂停", "已停止",
            "unconfirmed", "also check", "enter a valid", "use owner/repo", "paused", "cancelled",
            "check stopped",
        ]
        if warningTokens.contains(where: { lower.contains($0) }) {
            return .warning
        }
        let infoTokens = [
            "正在", "请稍候", "请稍后", "已将「", "已开始依次更新",
            "installing ", "waiting for ", "queued ", "started updating ", "launching ",
            "stopping download", "already checking",
        ]
        if infoTokens.contains(where: { lower.contains($0) }) {
            return .info
        }
        return .success
    }
    func triggerToastAction() {
        let action = toastAction
        toastGeneration += 1
        toast = ""
        toastActionTitle = ""
        toastAction = nil
        action?()
    }
    func describe(_ e: Error) -> String {
        let raw = e.localizedDescription
        let table: [String: (String, String)] = [
            "Recheck target": (
                "已暂存的安装包已过期或本机应用状态已变化，请重新点击「检查更新」并下载最新版本。",
                "The staged package is outdated or the target app changed. Check for updates and download again."
            ),
            "Release changed. Check again.": (
                "官方刚刚更新了版本清单，请重新点击「检查更新」后再下载。",
                "The publisher updated the release manifest. Check for updates and try again."
            ),
            "Quit the app first": (
                "目标应用仍在运行，请先完全退出后再点击安装。",
                "The target app is still running. Quit it completely and try again."
            ),
            "Target changed, managed or not writable": (
                "目标应用已变化、受组织策略管理，或当前目录缺少写入权限，无法自动替换。",
                "The target app changed, is managed by policy, or is not writable."
            ),
            "Staged package changed": (
                "本地暂存安装包已变更或损坏，请清理后重新下载。",
                "The staged package changed or is corrupted. Remove it and download again."
            ),
            "Not enough free space for staging": (
                "磁盘可用空间不足，请预留足够空间后重试。",
                "Not enough free disk space to stage this update."
            ),
            "Incomplete download": (
                "安装包下载不完整，请检查网络连接后重试。",
                "The package download was incomplete. Check your connection and retry."
            ),
            "Unsupported package format": (
                "官方下载地址不是受支持的 DMG 或 ZIP 安装包格式。",
                "The official download URL is not a supported DMG or ZIP package."
            ),
            "Official channel only": (
                "该应用当前不满足官方可信直装条件，请前往官网或对应渠道更新。",
                "This app cannot be updated locally via the verified official channel."
            ),
            "No verified backup": (
                "未找到对应的已核验暂存包或回滚备份。",
                "No matching verified package or rollback backup was found."
            ),
            "Designated requirement mismatch": (
                "新旧应用的代码签名要求不一致，已中止替换以保护本机应用。",
                "Code-signing designated requirement mismatch. Swap aborted for safety."
            ),
            "Signing identity or CPU mismatch": (
                "新旧应用的签名团队标识或芯片架构不匹配，已中止替换。",
                "Signing Team ID or CPU architecture mismatch. Swap aborted for safety."
            ),
            "SHA-256 mismatch": (
                "安装包 SHA-256 校验和不匹配，已拒绝安装。",
                "Package SHA-256 checksum mismatch. Installation rejected."
            ),
            "SHA-512 mismatch": (
                "安装包 SHA-512 校验和不匹配，已拒绝安装。",
                "Package SHA-512 checksum mismatch. Installation rejected."
            ),
            "Ed25519 mismatch": (
                "安装包 Ed25519 签名校验未通过，已拒绝安装。",
                "Package Ed25519 signature verification failed. Installation rejected."
            ),
            "Backup changed": (
                "本地备份文件已被外部修改，已取消清理以防误删。",
                "The backup bundle was modified externally. Cleanup cancelled."
            ),
        ]
        if let mapped = table[raw] {
            return t(mapped.0, mapped.1)
        }
        if raw.hasPrefix("Atomic exchange unavailable") {
            return t(
                "当前文件系统不支持原子替换应用包，请手动通过官网更新。",
                "Atomic bundle swap is unavailable on this volume. Update manually."
            )
        }
        if raw.contains("curl: (7)") || raw.contains("Could not connect to server") {
            return t(
                "无法连接下载服务器（curl 7），请确认代理运行正常或在「设置 → 网络与来源」核对代理配置后重试。",
                "Cannot connect to download server (curl 7). Check your proxy in Settings → Network and retry."
            )
        }
        if raw.contains("curl: (28)") || raw.contains("timed out") {
            return t(
                "下载连接超时，请检查网络或代理节点后重试。",
                "Download timed out. Check your network or proxy node and retry."
            )
        }
        if raw.contains("curl: (35)") || raw.contains("curl: (56)") || raw.contains("Connection reset") {
            return t(
                "下载连接被中断（TLS/网络重置），请切换代理节点或点击重试。",
                "Download connection was reset. Switch proxy node or retry."
            )
        }
        if raw.contains("Unverified download origin blocked") {
            return t(
                "已阻断：下载链接或重定向目标不在官方发布页白名单内，为安全已停止自动安装。",
                "Blocked: download link or redirect is not on the official release allowlist."
            )
        }
        if raw.contains("Bundle identifier or CPU mismatch") {
            return t(
                "已阻断：安装包内的 Bundle ID、签名降级保护或 CPU 架构与本机不匹配。",
                "Blocked: bundle identifier, signing downgrade check, or CPU architecture mismatch."
            )
        }
        if raw.contains("Download failed for") {
            return t(
                "Homebrew 下载资源失败，多为代理节点波动或上游暂不可达，请检查代理后重试。",
                "Homebrew download failed. Check proxy connectivity and retry."
            )
        }
        if raw.contains("Could not reach cua.ai") || raw.contains("io: Connection refused") {
            return t(
                "连接上游更新源被拒绝（\(raw)），请检查当前代理节点状态后重试。",
                "Upstream update connection refused (\(raw)). Check your proxy and retry."
            )
        }
        return raw
    }
    func fail(_ e: Error) {
        alertActionTitle = ""
        alertActionURL = nil
        alert = describe(e)
    }
    func prompt(_ message: String, actionTitle: String = "", url: String = "") {
        alertActionTitle = actionTitle
        alertActionURL = URL(string: url)
        alert = message
    }
    func clearAlert() {
        alert = ""
        alertActionTitle = ""
        alertActionURL = nil
    }
    func change(_ update: (inout Settings) -> Void) {
        guard !configError else {
            message(t("配置损坏，请先从备份导入", "Restore settings from a backup first"))
            return
        }
        let old = config
        update(&config)
        let new = config
        let home = home
        let previous = save
        savesPending += 1
        save = Task {
            defer { savesPending -= 1 }
            await previous?.value
            do {
                _ = try await Task.detached {
                    try home.edit { s in
                        var result = new
                        for (id, value) in s.policies where new.policies[id] == old.policies[id] {
                            result.policies[id] = value
                        }
                        if new.watches == old.watches { result.watches = s.watches }
                        s = result
                    }
                }.value
                changed?()
            } catch { fail(error) }
        }
    }
    func set<T>(_ key: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { self.config[keyPath: key] }, set: { v in self.change { $0[keyPath: key] = v } })
    }
    func policy<T>(_ id: String, _ key: WritableKeyPath<Policy, T>) -> Binding<T> {
        Binding(
            get: { self.config.policy(id)[keyPath: key] },
            set: { v in self.change { $0.policies[id, default: Policy()][keyPath: key] = v } })
    }
    func star(_ id: String) {
        let app = apps.first { $0.id == id }
        let wasWatched = app.map { config.watched($0.app) } ?? config.policy(id).star
        change { s in
            s.policies[id, default: Policy()].star = !wasWatched
            if wasWatched, let bundle = app?.app.bundle {
                s.watches.removeAll { $0 == bundle }
            }
        }
        if !wasWatched, !testing, let f = app,
            !config.policy(id).paused,
            [.unchecked, .paused].contains(f.status) || config.watchlistOnly
        {
            refresh(online: true, only: id)
        }
    }
    func setWatchlistOnly(_ enabled: Bool, showToast: Bool = true) {
        guard config.watchlistOnly != enabled else { return }
        change { $0.watchlistOnly = enabled }
        if enabled, page == .overview, let cur = current, !config.watched(cur.app) {
            selected = nil
        }
        if showToast {
            message(
                enabled
                    ? t("已开启专注清单，仅监控与展示关注列表", "Watchlist-only mode enabled")
                    : t("已切换为全量应用监控", "Monitoring all installed apps"),
                actionTitle: t("撤销", "Undo")
            ) { [weak self] in
                self?.setWatchlistOnly(!enabled, showToast: false)
            }
        }
    }
    func saveCustomSource(for f: Finding, target: String, prefix: String) {
        let raw = target.trimmed
        let cleanPrefix = prefix.trimmed
        let recipe: Recipe?
        if raw.lowercased().hasPrefix("cask:") {
            recipe = Catalog.customCaskRecipe(name: f.app.name, cask: String(raw.dropFirst(5)).trimmed)
        } else {
            recipe = Catalog.customGitHubRecipe(name: f.app.name, repo: raw, prefix: cleanPrefix)
        }
        guard let recipe else {
            message(t("请输入有效的 owner/repo 或 cask:名称", "Enter a valid owner/repo or cask:name"))
            return
        }
        let bundle = f.app.bundle
        let home = home
        Task {
            do {
                try await Task.detached { try home.saveCustomRecipe(bundle, recipe) }.value
                customRecipes = await Task.detached { home.customRecipes() }.value
                message(t("已为 \(f.app.name) 绑定自定义来源", "Saved custom source for \(f.app.name)"))
                if !testing { refresh(online: true, only: f.id) }
            } catch { fail(error) }
        }
    }
    func removeCustomSource(for f: Finding) {
        let bundle = f.app.bundle
        let home = home
        Task {
            do {
                try await Task.detached { try home.saveCustomRecipe(bundle, nil) }.value
                customRecipes = await Task.detached { home.customRecipes() }.value
                message(t("已清除 \(f.app.name) 的自定义来源", "Removed custom source for \(f.app.name)"))
                if !testing { refresh(online: false, only: f.id) }
            } catch { fail(error) }
        }
    }
    func pauseApp(_ f: Finding) {
        let prevPaused = config.policy(f.id).paused
        change { $0.policies[f.id, default: Policy()].paused = true }
        if selected == f.id && page == .overview { selected = nil }
        message(
            t("已忽略「\(f.app.name)」，不再提示更新", "Ignored \(f.app.name)"),
            actionTitle: t("撤销", "Undo")
        ) { [weak self] in
            guard let self else { return }
            self.change { $0.policies[f.id, default: Policy()].paused = prevPaused }
        }
    }
    func resumeApp(_ f: Finding) {
        change { s in
            s.policies[f.id, default: Policy()].paused = false
            s.policies[f.id, default: Policy()].locked = false
            if s.policies[f.id, default: Policy()].skip == f.release?.key {
                s.policies[f.id, default: Policy()].skip = ""
            }
        }
        message(t("已恢复「\(f.app.name)」更新检查", "Resumed checks for \(f.app.name)"))
        if [.paused, .held].contains(f.status), !testing {
            refresh(online: true, only: f.id)
        }
    }
    func skipRelease(_ f: Finding) {
        guard let r = f.release else { return }
        let prevSkip = config.policy(f.id).skip
        change { $0.policies[f.id, default: Policy()].skip = r.key }
        if selected == f.id && page == .overview { selected = nil }
        message(
            t("已跳过 \(f.app.name) \(r.version)", "Skipped \(f.app.name) \(r.version)"),
            actionTitle: t("撤销", "Undo")
        ) { [weak self] in
            guard let self else { return }
            self.change { $0.policies[f.id, default: Policy()].skip = prevSkip }
        }
    }
    func setIgnoreAppStore(_ ignore: Bool, showToast: Bool = true) {
        let prev = config.ignoreAppStore
        guard prev != ignore else { return }
        change { $0.ignoreAppStore = ignore }
        if ignore, page == .overview, let cur = current, cur.app.owner == .store, !config.policy(cur.id).star {
            selected = nil
        }
        if showToast {
            if ignore {
                message(
                    t("已忽略未星标 Mac App Store 应用更新", "Muted unstarred Mac App Store apps"),
                    actionTitle: t("撤销", "Undo")
                ) { [weak self] in
                    self?.setIgnoreAppStore(false, showToast: false)
                }
            } else {
                message(t("已恢复 Mac App Store 应用检测", "Resumed Mac App Store app checks"))
            }
        }
        if !ignore, !testing,
            apps.contains(where: { $0.app.owner == .store && $0.status == .paused && !config.policy($0.id).paused })
        {
            refresh(online: true)
        }
    }
    func hasOptionalFeed(_ f: Finding) -> Bool {
        Catalog.builtins[f.app.bundle] == nil
            && (!f.app.feed.isEmpty || !f.app.sparkle.isEmpty || !f.app.github.isEmpty)
    }
    func canEnableOptionalFeed(_ f: Finding) -> Bool {
        f.app.owner != .store && f.app.owner != .managed && hasOptionalFeed(f) && !config.policy(f.id).early
    }
    func enableOptionalFeed(_ f: Finding) {
        guard !testing else { return }
        change { $0.policies[f.id, default: Policy()].early = true }
        message(t("已为 \(f.app.name) 启用公开源检测", "Enabled public feed check for \(f.app.name)"))
        refresh(online: true, only: f.id)
    }
    func refresh(online: Bool, due: Bool = false, only: String? = nil, notifyOffline: Bool = false) {
        guard !busy else {
            if !due {
                message(t("正在检查更新，请稍候…", "Already checking for updates…"))
            }
            return
        }
        busy = true
        scanOnline = online
        checkingAppId = only
        scanCompleted = 0
        scanTotal = 0
        let targetName = only.flatMap { id in apps.first { $0.id == id }?.app.name } ?? ""
        if !targetName.isEmpty {
            scanStatus =
                online
                ? t("正在检查 \(targetName)…", "Checking \(targetName)…")
                : t("正在刷新 \(targetName)…", "Refreshing \(targetName)…")
        } else {
            scanStatus =
                online
                ? t("正在扫描本机应用并准备核对官方来源…", "Scanning local apps to check official sources…")
                : t("正在扫描本机应用与工具…", "Scanning local apps & tools…")
        }
        scanTask = Task {
            defer {
                busy = false
                scanOnline = false
                checkingAppId = nil
                scanStatus = ""
                scanCompleted = 0
                scanTotal = 0
                ready = true
                changed?()
            }
            await save?.value
            do {
                if !ready {
                    let h = home
                    do { config = try await Task.detached { try h.settings() }.value } catch {
                        configError = true
                        go(.settings)
                        tab = 3
                        throw Problem(
                            t(
                                "无法读取配置，已保留原文件。请导入备份，或恢复默认配置。",
                                "Settings could not be read. The original file was preserved. Restore a backup or reset settings."
                            ))
                    }
                }
                if online && only == nil && config.sync
                    && Date().timeIntervalSince(rulesChecked ?? .distantPast) > 86400
                {
                    rulesChecked = Date()
                    scanStatus = t("正在同步签名扩展规则…", "Syncing signed rule extensions…")
                    do { try await Rules.sync(home, config) } catch {
                        message(t("扩展规则同步失败，保留可信版本", "Rule sync failed. Keeping trusted rules."))
                    }
                }
                let rows = try await Radar.run(home: home, online: online, due: due, only: only) { [self] update in
                    Task { @MainActor in
                        guard self.busy else { return }
                        self.scanCompleted = update.completed
                        self.scanTotal = update.total
                        switch update.phase {
                        case .scanning:
                            self.scanStatus = self.t("正在扫描本机应用与工具…", "Scanning local apps & tools…")
                        case .checking:
                            let name =
                                update.currentApp.isEmpty ? self.t("官方来源", "official sources") : update.currentApp
                            self.scanStatus = self.t("正在核对 \(name)…", "Checking \(name)…")
                        case .finalizing:
                            self.scanStatus = self.t("正在整理检查结果…", "Finalizing results…")
                        }
                    }
                }
                if only == nil {
                    apps = rows
                } else {
                    apps = apps.map { entry in rows.first { $0.id == entry.id } ?? entry }
                }
                history = try await Radar.history(home)
                let hRecipes = home
                customRecipes = await Task.detached { hRecipes.customRecipes() }.value
                if active == nil && !installing { vault = try await Installer.backups(home) }
                lastCheck = apps.compactMap(\.checked).max()
                if !config.onboarded && !ready && !testing { step = 1 }
                if online && !due {
                    if let only, let matched = apps.first(where: { $0.id == only }) {
                        message(
                            t(
                                "\(matched.app.name) 检查完成 · \(status(matched))",
                                "\(matched.app.name) · \(status(matched))"))
                    } else {
                        let count = updates.count
                        message(
                            count > 0
                                ? t("检查完成 · 发现 \(count) 项可更新", "Check complete · \(count) updates available")
                                : t("检查完成 · 所有应用均为最新", "Check complete · Up to date")
                        )
                    }
                } else if !online && notifyOffline {
                    message(t("本机扫描完成 · 已识别 \(apps.count) 个应用", "Local scan complete · \(apps.count) apps found"))
                }
                if online { await notify(rows) }
                let remaining = apps.filter { icons[$0.id] == nil && $0.app.path.hasSuffix(".app") }
                let data = await Task.detached { Self.icons(remaining) }.value
                icons.merge(data.compactMapValues { NSImage(data: $0) }) { _, new in new }
            } catch is CancellationError { message(t("已停止检查", "Check stopped")) } catch { fail(error) }
        }
    }
    func refreshAfterLocalMutation() async {
        if busy { await scanTask?.value }
        refresh(online: false)
    }
    nonisolated static func icons(_ rows: [Finding]) -> [String: Data] {
        var result = [String: Data]()
        for f in rows.prefix(300) {
            let image = NSWorkspace.shared.icon(forFile: f.app.path)
            var bounds = CGRect(x: 0, y: 0, width: 110, height: 110)
            if let cg = image.cgImage(forProposedRect: &bounds, context: nil, hints: nil) {
                result[f.id] = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            }
        }
        return result
    }
    func open(_ f: Finding) {
        guard !testing, f.app.owner != .managed, let link = URL(string: f.page), link.scheme == "https" else {
            return
        }
        if !NSWorkspace.shared.open(link) { message(t("无法打开链接", "Unable to open link")) }
    }
    func watch(_ key: String) {
        guard Catalog.validWatch(key) else {
            message(t("请输入有效的 owner/repo、npm:包名 或 brew:公式名", "Use owner/repo, npm:pkg, or brew:formula"))
            return
        }
        let ids = apps.filter { $0.app.bundle == key }.map(\.id)
        change { s in
            if !s.watches.contains(key) { s.watches.append(key) }
            for id in ids { s.policies[id, default: Policy()].star = true }
        }
        repo = ""
        subscription = ""
        refresh(online: !testing)
    }
    func login(_ value: Bool) {
        guard !testing else { return }
        Task {
            do {
                if value {
                    try SMAppService.mainApp.register()
                } else {
                    try await SMAppService.mainApp.unregister()
                }
                objectWillChange.send()
                if SMAppService.mainApp.status == .requiresApproval {
                    prompt(
                        t(
                            "请在「系统设置 → 通用 → 登录项」中批准 PulseUpdate 后台运行。",
                            "Approve PulseUpdate in System Settings → General → Login Items."
                        ),
                        actionTitle: t("打开登录项设置", "Open Login Items"),
                        url: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
                    )
                }
            } catch {
                objectWillChange.send()
                prompt(
                    t(
                        "当前无法自动注册登录启动（本地临时签名或未移入应用程序目录时可能受限）。请将应用移入「应用程序」后重试，或在系统设置中手动添加。",
                        "Could not register Login Item automatically. Move PulseUpdate.app to Applications and try again, or add it in System Settings."
                    ),
                    actionTitle: t("打开登录项设置", "Open Login Items"),
                    url: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
                )
            }
        }
    }
    nonisolated private static func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }
    func permissions(_ enable: Bool) {
        if !enable {
            change { $0.notifications = false }
            return
        }
        guard !testing, Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let status = await Self.notificationAuthorizationStatus()
            if status == .denied {
                change { $0.notifications = false }
                prompt(
                    t(
                        "系统通知此前已被关闭。请在「系统设置 → 通知 → PulseUpdate」中手动开启。",
                        "Notifications are currently disabled for PulseUpdate. Enable them in System Settings → Notifications."
                    ),
                    actionTitle: t("打开通知设置", "Open Notification Settings"),
                    url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                )
                return
            }
            if status == .authorized || status == .provisional {
                change { $0.notifications = true }
                return
            }
            let center = UNUserNotificationCenter.current()
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                change { $0.notifications = granted }
                if !granted {
                    prompt(
                        t(
                            "未获得系统通知授权。如需接收更新提醒，请在「系统设置 → 通知」中开启。",
                            "Notification permission was not granted. Enable it in System Settings → Notifications."
                        ),
                        actionTitle: t("打开通知设置", "Open Notification Settings"),
                        url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                    )
                }
            } catch {
                change { $0.notifications = false }
                let ns = error as NSError
                if ns.domain == UNError.errorDomain && ns.code == UNError.notificationsNotAllowed.rawValue {
                    prompt(
                        t(
                            "macOS 当前阻止此本地临时签名版本请求系统通知。请将 PulseUpdate.app 移入「应用程序」或使用本地开发证书签名后，再在「系统设置 → 通知」中开启。",
                            "macOS blocks notifications for this local ad-hoc build. Move PulseUpdate.app to Applications or sign with a local certificate, then enable it in System Settings → Notifications."
                        ),
                        actionTitle: t("打开通知设置", "Open Notification Settings"),
                        url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                    )
                } else {
                    fail(error)
                }
            }
        }
    }
    func notify(_ rows: [Finding]) async {
        guard !testing, config.notifications || config.webhook else { return }
        var digestRows = [(String, Finding)]()
        for f in rows {
            let p = config.policy(f.id)
            guard let r = f.release, f.alert(p, at: Date()), !config.excludedByWatchlist(f.app),
                !config.ignored(f.app), !config.muted(p, at: Date())
            else { continue }
            if p.afterExit && !NSRunningApplication.runningApplications(withBundleIdentifier: f.app.bundle).isEmpty
            {
                continue
            }
            do {
                let key = digest(f.id + r.key + String(p.prerelease))
                let store = try Store(home)
                if config.notifications, (try store.get("posted:" + key, Bool.self)) != true {
                    if config.watched(f.app) || p.afterExit {
                        let c = UNMutableNotificationContent()
                        c.title = f.app.name + " · " + r.version
                        c.body = label(f.status)
                        try await UNUserNotificationCenter.current().add(
                            UNNotificationRequest(identifier: key, content: c, trigger: nil))
                        try store.put("posted:" + key, true)
                    } else {
                        digestRows.append((key, f))
                    }
                }
                if config.webhook, (try store.get("hook:" + key, Bool.self)) != true {
                    try await Integrations.send(f, config)
                    try store.put("hook:" + key, true)
                }
            } catch {
                message(t("通知发送失败，请检查设置", "Notification failed. Check settings."))
                break
            }
        }
        if !digestRows.isEmpty {
            do {
                let content = UNMutableNotificationContent()
                content.title = t("发现 \(digestRows.count) 项新发布", "\(digestRows.count) releases")
                content.body = digestRows.prefix(5).map { $0.1.app.name + " " + ($0.1.release?.version ?? "") }
                    .joined(separator: "  ·  ")
                let id = digest(digestRows.map { $0.0 }.sorted().joined())
                try await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: id, content: content, trigger: nil))
                let db = try Store(home)
                try db.transaction { for (key, _) in digestRows { try db.put("posted:" + key, true) } }
            } catch { message(t("汇总通知失败", "Digest delivery failed")) }
        }
    }
}

typealias App = UpdateRadarCore.App
typealias Settings = UpdateRadarCore.Settings
