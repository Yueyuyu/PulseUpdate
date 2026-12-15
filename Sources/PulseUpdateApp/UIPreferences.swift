import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UpdateRadarCore

struct Preferences: View {
    @EnvironmentObject var m: Desk
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("", selection: $m.tab) {
                Text(m.t("通用", "General")).tag(0)
                Text(m.t("检查与通知", "Checks")).tag(1)
                Text(m.t("网络与来源", "Network")).tag(2)
                Text(m.t("数据与隐私", "Data")).tag(3)
            }.pickerStyle(.segmented).labelsHidden()
            switch m.tab {
            case 0: general
            case 1: checks
            case 2:
                network
                Connections()
            default: data
            }
        }.padding(.top, 12)
    }
    var general: some View {
        Group {
            Surface {
                Picker(m.t("外观", "Appearance"), selection: m.set(\.appearance)) {
                    Text(m.t("跟随系统", "System")).tag("system")
                    Text(m.t("亮色", "Light")).tag("light")
                    Text(m.t("暗色", "Dark")).tag("dark")
                }.pickerStyle(.segmented)
                Picker(m.t("语言", "Language"), selection: m.set(\.language)) {
                    Text(m.t("跟随系统", "System")).tag("system")
                    Text("简体中文").tag("zh")
                    Text("English").tag("en")
                }
                Toggle(
                    m.t("登录时静默启动", "Launch silently at login"),
                    isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { m.login($0) }))
                Toggle(
                    m.t("全局快捷键  ⌃⌥U  显示或隐藏窗口", "Global shortcut  ⌃⌥U  Show or hide window"), isOn: m.set(\.shortcut)
                )
                Toggle(m.t("深入扫描应用目录（最多四层）", "Scan application folders up to four levels"), isOn: m.set(\.deep))
                Button(m.t("重新扫描本机", "Rescan this Mac")) { m.refresh(online: false) }.disabled(m.busy)
            }
            Surface {
                HStack {
                    RadarMark().frame(width: 34, height: 34)
                    Text("PulseUpdate  " + appVersion).fontWeight(.semibold)
                    Spacer()
                    Button(m.t("首次引导", "Show setup")) { m.step = 1 }
                }
                Text(m.t("关闭窗口后保留菜单栏入口。用 ⌘Q 完全退出。", "Close to keep the menu bar active. Quit with ⌘Q."))
                    .foregroundStyle(m.ink.secondary)
                SelfCheck()
            }
        }
    }
    var checks: some View {
        Surface {
            Toggle(m.t("允许后台定期访问各应用的官方来源", "Periodically check official sources"), isOn: m.set(\.automatic))
            Text(m.t("普通应用每天一次，星标应用按下方频率。可在应用详情单独调整。", "Daily by default. Override each app in Details.")).font(
                .callout
            ).foregroundStyle(m.ink.secondary)
            Picker(m.t("星标检查间隔", "Star interval"), selection: m.set(\.starMinutes)) {
                ForEach([15, 30, 60], id: \.self) { v in Text("\(v) min").tag(v) }
            }
            Toggle(
                m.t("系统通知", "System notifications"),
                isOn: Binding(get: { m.config.notifications }, set: { m.permissions($0) }))
            Toggle(m.t("专注模式，仅提醒星标", "Focus on starred apps"), isOn: m.set(\.focus))
            Toggle(m.t("设置免打扰时段", "Quiet hours"), isOn: m.set(\.quiet))
            if m.config.quiet {
                Stepper(
                    m.t("开始 \(m.config.quietStart) 时", "From \(m.config.quietStart):00"),
                    value: m.set(\.quietStart), in: 0...23)
                Stepper(
                    m.t("结束 \(m.config.quietEnd) 时", "Until \(m.config.quietEnd):00"), value: m.set(\.quietEnd),
                    in: 0...23)
            }
            Toggle(m.t("低电量模式下暂停后台检查", "Suspend background checks in Low Power Mode"), isOn: m.set(\.lowPower))
            Toggle(
                m.t("避免使用计费或受限网络下载", "Avoid downloads on expensive or constrained networks"),
                isOn: m.set(\.expensive))
        }
    }
    var network: some View {
        Surface {
            Picker(m.t("App Store 地区", "Store region"), selection: m.set(\.region)) {
                ForEach(["cn", "us", "hk", "jp", "gb", "sg"], id: \.self) { Text($0.uppercased()).tag($0) }
            }
            Picker(m.t("连接方式", "Proxy"), selection: m.set(\.proxy)) {
                Text(m.t("跟随系统", "System")).tag("system")
                Text(m.t("直连", "Direct")).tag("direct")
                Text(m.t("自定义", "Custom")).tag("custom")
            }
            if m.config.proxy == "custom" {
                HStack {
                    TextField("Host", text: m.set(\.proxyHost))
                    TextField("Port", value: m.set(\.proxyPort), format: .number.grouping(.never)).frame(width: 100)
                }
            }
            Divider()
            Toggle(m.t("启用签名扩展规则", "Signed rule updates"), isOn: m.set(\.sync))
            if m.config.sync {
                TextField("HTTPS URL", text: m.set(\.rulesURL))
                TextField("Ed25519 public key · Base64", text: m.set(\.ruleKey))
                Button(m.t("验证并同步", "Verify and sync")) {
                    Task {
                        do {
                            try await Rules.sync(m.home, m.config)
                            m.message(m.t("已同步", "Synced"))
                        } catch { m.fail(error) }
                    }
                }
            }
            Text(m.t("扩展只提供检测信息，无法授予安装权限。", "Extensions can only provide metadata.")).foregroundStyle(
                m.ink.secondary)
        }
    }
    var data: some View {
        Surface {
            if m.configError {
                Button(m.t("备份损坏文件并恢复默认设置", "Back up damaged file and reset")) {
                    do {
                        try m.home.restore(JSONEncoder().encode(Settings()))
                        m.configError = false
                        m.config = Settings()
                        m.refresh(online: false)
                    } catch { m.fail(error) }
                }
            }
            Toggle(
                m.t("隐私模式，隐藏置顶、路径与问题备注并静音", "Privacy mode hides pins, paths and issue notes and mutes alerts"),
                isOn: m.set(\.privacy))
            Stepper(
                m.t("备份保留 \(m.config.backupDays) 天", "Keep backups for \(m.config.backupDays) days"),
                value: m.set(\.backupDays), in: 1...365)
            Stepper(
                m.t("备份上限 \(m.config.backupGB) GB", "Backup limit \(m.config.backupGB) GB"),
                value: m.set(\.backupGB), in: 1...1000)
            HStack {
                Button(m.t("导出设置", "Export")) { file(false) }
                Button(m.t("导入设置", "Import")) { file(true) }
                Button(m.t("清理检查缓存", "Clear cache")) {
                    let home = m.home
                    Task {
                        do {
                            try await Task.detached { try Store(home).clearCache() }.value
                            m.message(m.t("已清理", "Cleared"))
                        } catch { m.fail(error) }
                    }
                }.disabled(m.busy)
            }
            Text(
                m.t(
                    "配置导入前自动备份，联网授权和密钥不随配置迁移。",
                    "Import backs up existing settings. Network consent and secrets are excluded.")
            ).foregroundStyle(m.ink.secondary)
        }
    }
    func file(_ importing: Bool) {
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

struct Intro: View {
    @EnvironmentObject var m: Desk
    var body: some View {
        ZStack {
            m.ink.veil.ignoresSafeArea().onTapGesture {}
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    RadarMark().frame(width: 44, height: 44)
                    Spacer()
                    Text("\(m.step) / 3").foregroundStyle(m.ink.secondary)
                }
                switch m.step {
                case 1:
                    Text(m.t("已识别 \(m.apps.count) 个本机项目", "Found \(m.apps.count) local items")).font(.title2.bold())
                    Text(
                        m.t(
                            "扫描只读应用信息。点击检查后，PulseUpdate 会直接访问相应的厂商或商店。不会在后台自动安装。",
                            "Scanning reads app metadata locally. Checks contact publishers or stores. Nothing installs automatically."
                        ))
                case 2:
                    Text(m.t("选择重点关注的应用", "Choose your favorites")).font(.title2.bold())
                    ForEach(
                        m.apps.filter {
                            [
                                Catalog.codex, "com.google.antigravity", "notion.id", "com.microsoft.VSCode",
                                "com.tencent.xinWeChat",
                            ].contains($0.app.bundle)
                        }
                    ) { f in
                        Toggle(f.app.name, isOn: m.policy(f.id, \.star))
                    }
                    Text(m.t("可随时在详情中调整。", "You can change these choices later.")).font(.callout)
                default:
                    Text(m.t("按你的节奏提醒", "Choose how to stay informed")).font(.title2.bold())
                    Toggle(m.t("允许定期联网检查", "Enable periodic online checks"), isOn: m.set(\.automatic))
                    Toggle(
                        m.t("发送系统通知", "Allow notifications"),
                        isOn: Binding(get: { m.config.notifications }, set: { m.permissions($0) }))
                    Toggle(
                        m.t("登录时静默启动", "Start at login"),
                        isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { m.login($0) }))
                }
                HStack {
                    Button(m.t("跳过", "Skip")) { finish() }.buttonStyle(.plain)
                    Spacer()
                    Button {
                        if m.step < 3 { m.step += 1 } else { finish() }
                    } label: {
                        ActionLabel(
                            ink: m.ink, text: m.step == 3 ? m.t("完成", "Finish") : m.t("继续", "Continue"),
                            kind: .solid)
                    }.buttonStyle(Press())
                }.padding(.top, 16)
            }.lineSpacing(4).frame(width: 390).padding(30).foregroundStyle(m.ink.text).background(
                m.ink.paper, in: RoundedRectangle(cornerRadius: 22)
            ).shadow(radius: 25)
        }
    }
    func finish() {
        m.step = 0
        m.change { $0.onboarded = true }
        m.go(.all)
        if m.config.automatic { m.refresh(online: true, due: true) }
    }
}
