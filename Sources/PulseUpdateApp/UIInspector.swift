import ServiceManagement
import SwiftUI
import UpdateRadarCore

struct Inspector: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var p: Policy { m.config.policy(f.id) }
    var c: Ink { m.ink }
    var advice: String {
        if f.status == .failed {
            return m.t("检查未成功。请查看下方来源记录，旧缓存不会作为安装依据。", "Check failed. Review the sources before updating.")
        }
        if f.status == .unknown {
            return m.t(
                "本机与官网版本格式不同，无法判断先后。请打开应用内的关于页面核对。", "Version schemes differ. Confirm in the app's About panel.")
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
                "A public release does not establish rollout eligibility or model access. CLI version is local.")
        }
        if f.status == .available && p.afterExit { return m.t("将在应用退出后提醒。", "Reminder scheduled after exit.") }
        if f.status == .available && f.canStage {
            return m.t("可下载核验。安装前需再次确认目标和签名。", "Eligible for verification. Confirm the target before installing.")
        }
        return m.t("优先使用应用内更新或官方渠道。", "Use the built-in updater or official channel.")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Glyph(f: f, size: 55)
                VStack(alignment: .leading, spacing: 5) {
                    Text(m.status(f)).font(.title3.bold()).foregroundStyle(c.green)
                    Text(f.app.bundle + " · " + m.channel(f.app)).foregroundStyle(c.secondary).textSelection(
                        .enabled)
                }
                Spacer()
                SymbolButton(ink: c, sign: p.star ? "star.fill" : "star", hint: m.t("星标", "Star"), active: p.star) {
                    m.star(f.id)
                }.buttonStyle(Press())
                if !f.page.isEmpty && f.app.owner != .managed {
                    Button {
                        m.open(f)
                    } label: {
                        ActionLabel(ink: c, text: m.t("前往官方渠道", "Official site"), icon: "arrow.up.right")
                    }.buttonStyle(Press())
                }
            }
            Surface {
                Grid(alignment: .leading, horizontalSpacing: 30, verticalSpacing: 9) {
                    field(
                        m.t("本机版本", "Installed"),
                        !f.app.installed
                            ? m.t("未安装", "Not installed")
                            : f.app.version + (f.app.build == f.app.version ? "" : "   ·   " + f.app.build))
                    if !f.app.component.isEmpty { field(m.t("内置组件", "Component"), f.app.component) }
                    if let r = f.release {
                        field(m.t("公开版本", "Published"), r.key)
                        if !r.minOS.isEmpty { field(m.t("最低系统", "Minimum OS"), "macOS " + r.minOS) }
                        if let time = f.checked { field(m.t("检查时间", "Last checked"), time.formatted()) }
                        if !r.date.isEmpty { field(m.t("发布时间", "Published on"), r.date) }
                    }
                    if f.app.installed {
                        field(m.t("系统架构", "Architecture"), f.app.arch)
                        field(m.t("签名团队", "Signing team"), f.app.team)
                        if !m.config.privacy { field(m.t("安装位置", "Location"), f.app.path) }
                    }
                }
                Divider()
                Text(advice).foregroundStyle(c.green).fixedSize(horizontal: false, vertical: true)
                if f.canStage { Button(m.t("在任务中心处理", "Manage in Tasks")) { m.go(.tasks) } }
            }
            Surface {
                Text(m.t("检测依据", "Source evidence")).font(.headline)
                if f.sources.isEmpty {
                    Text(m.t("尚无可用的检测记录", "No source records yet")).foregroundStyle(c.secondary)
                }
                ForEach(f.sources.indices, id: \.self) { i in
                    let e = f.sources[i]
                    VStack(alignment: .leading, spacing: 5) {
                        Text(e.origin + "  ·  " + e.host).fontWeight(.medium).textSelection(.enabled)
                        Text(e.detail.isEmpty ? "HTTP " + e.code + "  ·  " + e.version : e.detail).foregroundStyle(
                            e.detail.isEmpty ? c.green : c.error)
                        if let d = e.lastOK {
                            Text(m.t("上次成功  ", "Last success  ") + d.formatted()).foregroundStyle(c.secondary).font(
                                .caption)
                        }
                    }
                }
                if f.app.bundle == Catalog.codex || !f.app.feed.isEmpty || !f.app.sparkle.isEmpty
                    || !f.app.github.isEmpty
                {
                    if f.app.bundle == Catalog.codex || Catalog.builtins[f.app.bundle] == nil {
                        Toggle(
                            m.t("允许检查公开源，可能早于客户端推送", "Allow public feed checks before rollout"),
                            isOn: m.policy(f.id, \.early))
                        if f.app.bundle != Catalog.codex {
                            Text(
                                [f.app.feed, f.app.sparkle, f.app.github].filter { !$0.isEmpty }.joined(
                                    separator: " ")
                            ).font(.caption).textSelection(.enabled)
                        }
                    }
                }
            }
            Surface {
                HStack {
                    Text(m.t("更新说明", "Release notes")).font(.headline)
                    Spacer()
                    if let url = Catalog.changelogs[f.app.bundle].flatMap(URL.init(string:)) {
                        Link(m.t("官方更新日志 ↗", "Official changelog ↗"), destination: url)
                    }
                    if let page = URL(string: f.page), page.host == "github.com", page.path.hasSuffix("/releases") {
                        Link(
                            m.t("安全公告 ↗", "Security advisories ↗"),
                            destination: page.deletingLastPathComponent().appendingPathComponent(
                                "security/advisories"))
                    }
                }
                if let r = f.release, !r.notes.isEmpty {
                    if m.config.ai && !m.config.privacy {
                        Button(m.t("将本段公开说明发送至已配置的摘要服务", "Send these public notes for a Chinese summary")) {
                            m.summarizing = true
                            let id = f.id
                            Task {
                                defer { m.summarizing = false }
                                do {
                                    let summary = try await Integrations.summarize(r.notes, m.config)
                                    if m.selected == id { m.summary = summary }
                                } catch { m.fail(error) }
                            }
                        }.disabled(m.summarizing || m.testing)
                        if !m.summary.isEmpty {
                            Text(m.t("AI 摘要，请核对原文", "AI summary · check the original")).font(.caption.bold())
                            Text(m.summary).textSelection(.enabled)
                        }
                    }
                    Text(r.notes).font(.callout).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                } else {
                    Text(m.t("来源未提供更新说明。", "No release notes supplied.")).foregroundStyle(c.secondary)
                }
            }
            policy
            if f.app.installed {
                HStack {
                    TextField(m.t("记录遇到的问题，请勿输入敏感信息", "Record an issue without sensitive details"), text: $m.note)
                    Button(m.t("记录问题", "Log issue")) {
                        Task {
                            do {
                                try await Radar.saveNote(m.home, f.app, m.note)
                                m.history = try await Radar.history(m.home)
                                m.note = ""
                                m.message(m.t("已记录", "Saved"))
                            } catch { m.fail(error) }
                        }
                    }.disabled(m.note.trimmed.isEmpty)
                }
            }
        }.padding(.top, 10)
    }
    func field(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(c.secondary)
            Text(value.isEmpty ? "—" : value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    var policy: some View {
        Surface {
            Text(m.t("此应用的策略", "Per-app settings")).font(.headline)
            HStack {
                Toggle(m.t("暂停检查", "Pause"), isOn: m.policy(f.id, \.paused))
                Toggle(m.t("锁定当前版本", "Hold version"), isOn: m.policy(f.id, \.locked))
                Toggle(m.t("退出后提醒", "Notify on exit"), isOn: m.policy(f.id, \.afterExit))
            }
            Toggle(m.t("跟踪预发布版本（来源支持时）", "Track prereleases where available"), isOn: m.policy(f.id, \.prerelease))
            Picker(m.t("检查频率", "Frequency"), selection: m.policy(f.id, \.frequency)) {
                Text(m.t("跟随星标策略", "Automatic")).tag(0)
                ForEach([15, 30, 60, 360, 1440], id: \.self) { i in Text("\(i) min").tag(i) }
            }
            Picker(m.t("通知", "Notifications"), selection: m.policy(f.id, \.notify)) {
                Text(m.t("所有更新", "All")).tag("all")
                Text(m.t("大版本", "Major")).tag("major")
                Text(m.t("安全更新 / 厂商标记", "Security / publisher flagged")).tag("security")
                Text(m.t("不提醒", "Off")).tag("off")
            }
            Picker(m.t("提醒时间", "Reminder window"), selection: m.policy(f.id, \.remindHour)) {
                Text(m.t("检查后提醒", "After check")).tag(-1)
                ForEach(0..<24, id: \.self) { hour in Text("\(hour):00 – \(hour):59").tag(hour) }
            }
            Stepper(
                m.t("发现后延迟 \(p.delayDays) 天提醒", "Wait \(p.delayDays) day(s)"), value: m.policy(f.id, \.delayDays),
                in: 0...365)
            HStack {
                if let r = f.release {
                    Button(p.skip == r.key ? m.t("取消跳过", "Unskip") : m.t("跳过此版本", "Skip version")) {
                        let skip = p.skip == r.key ? "" : r.key
                        m.change { $0.policies[f.id, default: Policy()].skip = skip }
                        m.refresh(online: true, only: f.id)
                    }
                }
                Button(m.t("一小时后提醒", "In an hour")) {
                    m.change { $0.policies[f.id, default: Policy()].snooze = Date().addingTimeInterval(3600) }
                    m.message(m.t("已延后一小时", "Snoozed for one hour"))
                }
                Button(m.t("明天提醒", "Tomorrow")) {
                    m.change {
                        $0.policies[f.id, default: Policy()].snooze = Calendar.current.startOfDay(
                            for: Date().addingTimeInterval(86400))
                    }
                }
                if p.snooze != nil {
                    Button(m.t("取消延后", "Clear")) { m.change { $0.policies[f.id, default: Policy()].snooze = nil } }
                }
            }
            let watching = m.config.watches.contains(f.app.bundle)
            if watching || Catalog.validWatch(f.app.bundle) {
                Button(watching ? m.t("取消独立订阅", "Unsubscribe") : m.t("卸载后继续订阅", "Keep after uninstall")) {
                    if watching {
                        m.change { $0.watches.removeAll { $0 == f.app.bundle } }
                        m.selected = nil
                        m.refresh(online: false)
                    } else {
                        m.watch(f.app.bundle)
                    }
                }
            }
        }
    }
}

struct Subscriptions: View {
    @EnvironmentObject var m: Desk
    var body: some View {
        Surface {
            HStack {
                Picker(m.t("订阅", "Watch"), selection: $m.subscription) {
                    Text(m.t("选择软件或工具", "Select an app or tool")).tag("")
                    ForEach(
                        Catalog.builtins.keys.sorted() + [
                            "npm:@openai/codex", "npm:@anthropic-ai/claude-code", "npm:@google/gemini-cli",
                        ], id: \.self
                    ) { id in
                        Text(Catalog.watch(id).name).tag(id)
                    }
                }
                Button(m.t("添加", "Add")) { m.watch(m.subscription) }.disabled(m.subscription.isEmpty || m.busy)
            }
            HStack {
                Text("GitHub")
                TextField("owner/repo", text: $m.repo)
                Button(m.t("订阅发布", "Watch releases")) { m.watch("gh:" + m.repo.trimmed) }.disabled(
                    m.busy || m.repo.isEmpty)
            }
            Text(m.t("卸载后继续追踪发布。已安装的应用可在详情中设置通知。", "Keep watching after uninstall. Manage reminders in Details."))
                .font(.caption).foregroundStyle(m.ink.secondary)
        }
    }
}
struct Timeline: View {
    @EnvironmentObject var m: Desk
    func kind(_ event: Event) -> String {
        let map = [
            "first": "首次记录", "observed": "检测到本机变化 · 原因未知", "found": "发现发布", "component": "内置组件变化",
            "identity": "签名身份变化", "issue": "问题记录", "withdrawn": "疑似撤回", "source": "切换来源", "install": "更新操作",
            "restore": "恢复",
        ]
        return m.zh ? (map[event.kind] ?? event.kind) : event.kind.capitalized
    }
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(m.history.filter { m.query.isEmpty || $0.name.localizedCaseInsensitiveContains(m.query) }) {
                e in
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: e.kind == "issue" ? "flag" : "circle.inset.filled").foregroundStyle(
                        m.ink.green
                    ).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(e.name).fontWeight(.semibold)
                        Text(kind(e)).font(.caption).foregroundStyle(m.ink.secondary)
                        if !(m.config.privacy && e.kind == "issue") { Text(e.message).textSelection(.enabled) }
                    }
                    Spacer()
                    Text(e.at.formatted()).font(.caption).foregroundStyle(m.ink.secondary)
                }.padding(.vertical, 4)
                Divider()
            }
        }.padding(.top, 12)
    }
}
