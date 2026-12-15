import SwiftUI
import UpdateRadarCore

struct Glyph: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var size: CGFloat = 44
    var body: some View {
        Group {
            if let image = m.icons[f.id] {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: f.app.owner == .subscription ? "antenna.radiowaves.left.and.right" : "terminal")
                    .resizable().scaledToFit().padding(size * 0.19).foregroundStyle(m.ink.green)
            }
        }.frame(width: size, height: size).background(m.ink.gray, in: RoundedRectangle(cornerRadius: size * 0.24))
            .accessibilityHidden(true)
    }
}
struct Surface<Body: View>: View {
    @EnvironmentObject var m: Desk
    @ViewBuilder var content: () -> Body
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content() }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(m.ink.gray, in: RoundedRectangle(cornerRadius: 15))
    }
}
struct Empty: View {
    @EnvironmentObject var m: Desk
    let icon: String, title: String, sub: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(m.ink.green)
            Text(title).font(.title3.bold())
            Text(sub).foregroundStyle(m.ink.secondary).multilineTextAlignment(.center).frame(maxWidth: 370)
        }.frame(maxWidth: .infinity).padding(.vertical, 70)
    }
}

struct Dashboard: View {
    @EnvironmentObject var m: Desk
    @Environment(\.colorScheme) var scheme
    var c: Ink { m.ink }
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                sidebar.frame(width: geometry.size.width < 960 ? 184 : 214)
                Rectangle().fill(c.sidebarLine).frame(width: 1)
                VStack(spacing: 0) {
                    header
                    Rectangle().fill(c.line).frame(height: 1)
                    ScrollViewReader { proxy in
                        ScrollView {
                            Color.clear.frame(height: 0).id("top")
                            Group {
                                if let f = m.current {
                                    Inspector(f: f)
                                } else {
                                    switch m.page {
                                    case .settings: Preferences()
                                    case .tasks: TaskList()
                                    case .timeline: Timeline()
                                    default: list
                                    }
                                }
                            }.padding(.horizontal, 24).padding(.bottom, 20)
                        }.onChange(of: m.page) { proxy.scrollTo("top", anchor: .top) }
                            .onChange(of: m.selected) { proxy.scrollTo("top", anchor: .top) }
                    }
                    footer
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(c.paper)
            }.foregroundStyle(c.text)
        }.background(c.paper)
            .overlay(alignment: .top) {
                if !m.toast.isEmpty {
                    Text(m.toast).padding(.horizontal, 18).padding(.vertical, 9).background(c.text, in: Capsule())
                        .foregroundStyle(c.paper).padding(.top, 22).allowsHitTesting(false)
                }
            }
            .disabled(m.step > 0).overlay { if m.step > 0 { Intro() } }
            .alert(
                m.t("需要处理", "Attention"),
                isPresented: Binding(get: { !m.alert.isEmpty }, set: { if !$0 { m.alert = "" } })
            ) {
                Button(m.t("知道了", "OK")) { m.alert = "" }
            } message: {
                Text(m.alert)
            }
            .environment(\.colorScheme, m.night ? .dark : .light)
            .tint(c.fill).font(.system(size: 14))
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                RadarMark().frame(width: 32, height: 32).shadow(color: c.fill.opacity(0.2), radius: 6, y: 4)
                Text("PulseUpdate").font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .padding(.leading, 8).padding(.top, 43).padding(.bottom, 20)
            ForEach(Page.allCases.filter { $0 != .settings }, id: \.self) { p in nav(p) }
            Divider().padding(.vertical, 11).padding(.horizontal, 10)
            if !m.config.privacy {
                Text(m.t("重点关注", "PINNED")).font(.caption.bold()).foregroundStyle(c.secondary).padding(.leading, 13)
                ForEach(m.stars.prefix(3)) { f in
                    Button {
                        m.go(.stars, f.id)
                    } label: {
                        HStack {
                            Glyph(f: f, size: 23)
                            Text(f.app.name).lineLimit(1)
                            Spacer()
                            if [.available, .published].contains(f.status) {
                                Circle().fill(c.fill).frame(width: 7, height: 7)
                            }
                        }.padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
                    }.buttonStyle(Press())
                }
            }
            Spacer(minLength: 2)
            nav(.settings)
        }.padding(.horizontal, 11).padding(.bottom, 15)
            .background(alignment: .bottom) { Tides(ink: c).frame(height: 68).padding(.bottom, 56).opacity(0.7) }
            .background(LinearGradient(colors: [c.fog, c.mist], startPoint: .top, endPoint: .bottom))
    }
    func nav(_ p: Page) -> some View {
        let selected = m.page == p
        let n = p == .overview ? m.updates.count : p == .stars ? m.stars.count : p == .sources ? m.issues.count : 0
        return Button {
            m.go(p)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: p.symbol).frame(width: 20).font(.system(size: 16, weight: .medium))
                Text(m.title(p)).fontWeight(selected ? .bold : .medium)
                Spacer()
                if n > 0 {
                    Text("\(n)").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(p == .sources ? c.error : c.green)
                }
            }.padding(.horizontal, 12).frame(height: 38).background(
                selected ? c.selected : .clear, in: RoundedRectangle(cornerRadius: 10)
            )
            .foregroundStyle(selected ? c.green : c.text).contentShape(Rectangle())
        }.buttonStyle(Press()).accessibilityIdentifier(p.rawValue)
    }
    var header: some View {
        HStack(spacing: 12) {
            if m.current != nil {
                Button {
                    m.selected = nil
                    m.note = ""
                    m.summary = ""
                } label: {
                    Image(systemName: "chevron.left").font(.title3.bold()).frame(width: 30, height: 30).background(
                        c.gray, in: Circle())
                }
                .buttonStyle(Press()).keyboardShortcut(.cancelAction).help(m.t("返回", "Back"))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(m.current?.app.name ?? m.title(m.page)).font(.system(size: 23, weight: .bold)).lineLimit(1)
                Text(
                    m.lastCheck.map {
                        m.t("上次检查 ", "Checked ") + $0.formatted(date: .abbreviated, time: .shortened)
                    } ?? m.t("尚未联网检查", "No online check yet")
                ).font(.caption).foregroundStyle(c.secondary)
            }
            Spacer()
            if m.current == nil && ![.tasks, .settings].contains(m.page) {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField(m.t("搜索", "Search"), text: $m.query).textFieldStyle(.plain)
                    if !m.query.isEmpty {
                        Button {
                            m.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 12).frame(width: 144, height: 34).foregroundStyle(c.secondary).background(
                    c.gray, in: Capsule())
            }
            Button {
                if m.busy { m.scanTask?.cancel() } else { m.refresh(online: true, only: m.selected) }
            } label: {
                ActionLabel(
                    ink: c, text: m.busy ? m.t("停止", "Stop") : m.t("立即检查", "Check now"),
                    icon: m.busy ? "stop.fill" : "arrow.clockwise", kind: .solid, tall: 34)
            }.buttonStyle(Press()).keyboardShortcut("r", modifiers: .command).accessibilityIdentifier("check")
        }.padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 17)
    }
    var footer: some View {
        HStack(spacing: 7) {
            if m.busy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: m.issues.isEmpty ? "macbook" : "exclamationmark.circle").foregroundStyle(
                    m.issues.isEmpty ? c.green : c.error)
            }
            Text(m.busy ? m.t("正在检查…", "Checking…") : m.t("已识别 \(m.apps.count) 项", "\(m.apps.count) detected"))
            if !m.issues.isEmpty {
                Button(m.t("查看 \(m.issues.count) 项来源提示", "\(m.issues.count) source notices")) { m.go(.sources) }
                    .buttonStyle(.plain).foregroundStyle(c.error)
            }
            Spacer()
            Button {
                m.change { $0.focus.toggle() }
            } label: {
                Label(
                    m.config.focus ? m.t("仅提醒星标", "Starred only") : m.t("专注模式", "Focus"),
                    systemImage: m.config.focus ? "moon.fill" : "moon")
            }.buttonStyle(.plain).foregroundStyle(m.config.focus ? c.green : c.secondary)
        }.font(.system(size: 12, weight: .medium)).foregroundStyle(c.secondary).padding(.horizontal, 24).frame(
            height: 42
        ).overlay(alignment: .top) { Rectangle().fill(c.line).frame(height: 1) }
    }
    var list: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if m.page == .stars { Subscriptions().padding(.vertical, 10) }
            let filters: [String] =
                m.page == .overview
                ? [m.t("全部", "All"), m.t("可验证安装包", "Verifiable"), m.t("其他渠道", "Other channels")]
                : m.page == .all
                    ? [
                        m.t("全部", "All"), m.t("已是最新", "Current"), m.t("待确认", "Unconfirmed"),
                        m.t("已暂停或锁定", "On hold"),
                    ] : m.page == .sources ? [m.t("需要关注", "Needs attention"), m.t("已查询来源", "Checked sources")] : []
            if !filters.isEmpty {
                HStack(spacing: 6) {
                    ForEach(filters.indices, id: \.self) { i in
                        Button {
                            m.filter = i
                        } label: {
                            ActionLabel(ink: c, text: filters[i], kind: m.filter == i ? .subtle : .gray, tall: 28)
                        }.buttonStyle(Press())
                    }
                    Spacer()
                    if m.page == .overview && !m.updates.isEmpty {
                        Button(m.t("批量处理", "Batch…")) { m.go(.tasks) }.buttonStyle(.plain).foregroundStyle(c.green)
                    }
                }.padding(.vertical, 10)
            }
            if m.shown.isEmpty {
                if m.page == .overview && m.query.isEmpty && m.filter == 0 {
                    Empty(
                        icon: "antenna.radiowaves.left.and.right",
                        title: m.lastCheck == nil
                            ? m.t("开始检查应用", "Check for updates") : m.t("没有已确认的新版本", "No confirmed updates"),
                        sub: m.t(
                            "选择「立即检查」访问官方来源，也可以在全部应用中查看本机版本。",
                            "Check official sources or browse installed versions in Library."))
                } else {
                    Empty(
                        icon: m.page.symbol, title: m.t("没有匹配的项目", "No results"),
                        sub: m.t("尝试切换筛选条件或添加订阅。", "Change your filters or add a subscription."))
                }
            }
            ForEach(m.shown) { f in
                AppRow(f: f)
                Divider().padding(.leading, 62)
            }
        }
    }
}

struct AppRow: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    @LocalState private var over = false
    var body: some View {
        let c = m.ink
        HStack(spacing: 12) {
            Glyph(f: f)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(f.app.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Button {
                        m.star(f.id)
                    } label: {
                        let star = m.config.policy(f.id).star
                        Image(systemName: star ? "star.fill" : "star").foregroundStyle(
                            star ? c.star : c.secondary.opacity(over ? 0.95 : 0.45)
                        ).frame(width: 22, height: 21)
                    }.buttonStyle(Press()).help(m.t("切换星标", "Toggle star")).accessibilityLabel(
                        m.t("切换星标", "Toggle star"))
                }
                HStack(spacing: 7) {
                    if !f.app.version.isEmpty {
                        Text(f.app.version).foregroundStyle(c.secondary)
                    } else if f.app.installed {
                        Text(m.t("本机版本未知", "Local version unknown")).foregroundStyle(c.secondary)
                    }
                    if let r = f.release, r.version != f.app.version && f.status != .unknown && !f.outdated {
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(c.secondary)
                        Text(r.version).foregroundStyle(c.green).fontWeight(.semibold)
                    }
                    if !f.app.installed && f.release == nil {
                        Text(m.t("未安装", "Not installed")).foregroundStyle(c.secondary)
                    }
                }.font(.system(size: 13, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                if m.page == .sources {
                    ForEach(f.sources.indices, id: \.self) { i in
                        let e = f.sources[i]
                        Text(e.host + " · " + (e.detail.isEmpty ? e.code : e.detail)).font(.caption)
                            .foregroundStyle(e.detail.isEmpty ? c.green : c.error).fixedSize(
                                horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 5) {
                Text(m.status(f)).font(.system(size: 12, weight: .medium)).foregroundStyle(
                    [.failed, .unknown, .conflict, .withdrawn].contains(f.status) ? c.error : c.green)
                Text(m.channel(f.app)).font(.caption).foregroundStyle(c.secondary)
            }.fixedSize()
            Button {
                m.selected = f.id
            } label: {
                ActionLabel(ink: c, text: m.t("详情", "Details"), tall: 29)
            }.buttonStyle(Press())
        }.padding(.horizontal, 3).padding(.vertical, 13).frame(minHeight: 78)
            .background(over ? c.gray.opacity(0.65) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle()).onTapGesture { m.selected = f.id }.onHover { over = $0 }
            .contextMenu {
                Button(m.t("检查此应用", "Check this app")) { m.refresh(online: true, only: f.id) }
                Button(m.t("切换星标", "Toggle star")) { m.star(f.id) }
                if !f.page.isEmpty && f.app.owner != .managed { Button(m.t("前往官网", "Official page")) { m.open(f) } }
                if f.app.installed {
                    Button(m.t("在访达中显示", "Reveal in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.id)])
                    }
                }
            }
    }
}
