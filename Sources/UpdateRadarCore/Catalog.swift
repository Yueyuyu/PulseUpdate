import Foundation

struct Fields {
    var lines: [String: String] = [:]
    init(_ text: String) {
        for line in text.split(separator: "\n") where line.first?.isWhitespace == false {
            let p = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard p.count == 2 else { continue }
            let key = String(p[0])
            let value = String(p[1]).trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            if lines[key] != nil {
                lines = [:]
                return
            }
            lines[key] = value
        }
    }
    subscript(_ key: String) -> String { lines[key] ?? "" }
}
package struct Recipe: Codable, Sendable {
    package var name: String, page: String, kind: String, source: String
    package var field: String?
    init(_ name: String, _ page: String, _ kind: String = "manual", _ source: String = "") {
        self.name = name
        self.page = page
        self.kind = kind
        self.source = source
    }
}
struct Probe: Sendable {
    let kind: String, url: String, field: String
    init(_ kind: String, _ url: String, _ field: String = "") {
        self.kind = kind
        self.url = url
        self.field = field
    }
}
package enum Catalog {
    package static let codex = "com.openai.codex"
    package static let own = "org.pulseupdate.mac"
    package static let changelogs = [
        codex: "https://developers.openai.com/codex/changelog/",
        "notion.id": "https://www.notion.com/releases",
        "com.google.antigravity": "https://antigravity.google/docs/changelog/",
        "com.microsoft.VSCode": "https://code.visualstudio.com/updates",
        "com.google.Chrome": "https://chromereleases.googleblog.com/",
        "com.tencent.xinWeChat": "https://mac.weixin.qq.com/",
    ]
    static let identities = [codex: "2DC432GLL2", "notion.id": "LBQJ96FQ8D", "com.microsoft.VSCode": "UBF8T346G9"]
    static let tools = [
        "@openai/codex": "Codex CLI", "@anthropic-ai/claude-code": "Claude Code",
        "@google/gemini-cli": "Gemini CLI",
    ]
    static let silicon = Host.arch == "arm64"
    static let vscode =
        "https://update.code.visualstudio.com/api/update/darwin-" + (silicon ? "arm64" : "universal")
        + "/stable/latest"
    static let chrome =
        "https://versionhistory.googleapis.com/v1/chrome/platforms/" + (silicon ? "mac_arm64" : "mac")
        + "/channels/stable/versions/all/releases?filter=endtime=none&order_by=version%20desc&pageSize=20"
    package static let builtins: [String: Recipe] = [
        "tool:agy": Recipe(
            "Antigravity CLI", "https://antigravity.google/download/", "agy", "https://antigravity.google/download/"
        ),
        codex: Recipe(
            "Codex", "https://openai.com/codex/", "sparkle_appcast",
            "https://persistent.oaistatic.com/codex-app-prod/appcast.xml"),
        "com.google.antigravity": Recipe(
            "Antigravity", "https://antigravity.google/download/", "antigravity",
            "https://antigravity.google/download/"),
        "notion.id": Recipe(
            "Notion", "https://www.notion.com/desktop", "electron",
            "https://desktop-release.notion-static.com/" + (silicon ? "arm64" : "latest") + "-mac.yml"),
        "com.google.Chrome": Recipe("Google Chrome", "https://www.google.com/chrome/update/", "chrome", chrome),
        "com.tencent.qq": Recipe("QQ", "https://im.qq.com/macqq/", "store"),
        "com.tencent.QQMusicMac": Recipe(
            "QQ 音乐", "https://y.qq.com/download/index.html", "qqmusic", "https://y.qq.com/download/download.js"),
        "com.tencent.xinWeChat": Recipe("微信", "https://mac.weixin.qq.com/", "wechat", "https://mac.weixin.qq.com/"),
        "com.electron.lark": Recipe(
            "飞书 · Lark", "https://www.feishu.cn/download", "lark", "https://www.feishu.cn/api/downloads"),
        "com.tencent.meeting": Recipe(
            "腾讯会议", "https://meeting.tencent.com/download/", "meeting",
            "https://meeting.tencent.com/web-service/query-download-info?q=%5B%7B%22package-type%22%3A%22app%22%2C%22channel%22%3A%220300000000%22%2C%22platform%22%3A%22mac%22%2C%22arch%22%3A%22\(Host.arch)%22%7D%5D&nonce=1234567890123456"
        ),
        "com.kingsoft.wpsoffice.mac.global": Recipe("WPS Office Global", "https://www.wps.com/office/mac/"),
        "com.kingsoft.wpsoffice.mac": Recipe("WPS Office", "https://mac.wps.cn/"),
        "com.microsoft.VSCode": Recipe(
            "Visual Studio Code", "https://code.visualstudio.com/Download", "vscode", vscode),
        "com.follow.clash": github("concord-net/FlClash", "FlClash"),
        "com.dbx.app": github("t8y2/dbx", "DBX"),
        "com.jetbrains.intellij": jetbrains("IIU", "IntelliJ IDEA"),
        "com.jetbrains.intellij.ce": jetbrains("IIC", "IntelliJ IDEA CE"),
        "com.jetbrains.WebStorm": jetbrains("WS", "WebStorm"),
        "com.jetbrains.pycharm": jetbrains("PCP", "PyCharm"),
    ]
    static func jetbrains(_ code: String, _ name: String) -> Recipe {
        Recipe(
            name, "https://www.jetbrains.com/", "jetbrains",
            "https://data.services.jetbrains.com/products/releases?code=\(code)&latest=true&type=release")
    }
    static func github(_ repo: String, _ name: String) -> Recipe {
        Recipe(
            name, "https://github.com/" + repo + "/releases", "github_release",
            "https://api.github.com/repos/" + repo + "/releases?per_page=15")
    }
    package static func validRepo(_ input: String) -> Bool {
        input.capture(#"^([A-Za-z0-9][A-Za-z0-9-]{0,38}/[a-zA-Z0-9_][A-Za-z0-9_.-]{0,99})$"#) == input
            && !input.contains("..")
    }
    package static func validWatch(_ w: String) -> Bool {
        builtins[w] != nil || (w.hasPrefix("gh:") && validRepo(String(w.dropFirst(3))))
            || (w.hasPrefix("npm:") && tools[String(w.dropFirst(4))] != nil)
    }
    package static func watch(_ w: String) -> App {
        App(
            name: builtins[w]?.name ?? tools[String(w.dropFirst(4))]
                ?? (w.hasPrefix("gh:") ? String(w.dropFirst(3)) : w), bundle: w, path: "", version: "",
            owner: .subscription)
    }
    static func cleanFeed(_ input: String) -> String {
        guard let u = URL(string: input), u.scheme == "https", u.user == nil, u.password == nil, u.query == nil,
            u.fragment == nil,
            u.port == nil, u.host != nil
        else { return "" }
        return input
    }
    static func trustedPackage(_ a: App, _ r: Release) -> Bool {
        guard let u = URL(string: r.url), !cleanFeed(r.url).isEmpty, identities[a.bundle] == a.team else {
            return false
        }
        switch a.bundle {
        case codex:
            return u.host == "persistent.oaistatic.com" && u.path.hasPrefix("/codex-app-prod/") && !r.ed.isEmpty
                && !a.publicKey.isEmpty
        case "notion.id": return u.host == "desktop-release.notion-static.com" && !r.sha512.isEmpty
        case "com.microsoft.VSCode": return u.host == "vscode.download.prss.microsoft.com" && !r.sha256.isEmpty
        default: return false
        }
    }
    static func recipe(_ a: App, _ settings: Settings) -> Recipe? {
        let b = a.bundle
        if b == own, validRepo(settings.selfRepo) { return github(settings.selfRepo, "PulseUpdate") }
        if b.hasPrefix("gh:"), validWatch(b) { return github(String(b.dropFirst(3)), a.name) }
        if b.hasPrefix("npm:"), validWatch(b) {
            let n = String(b.dropFirst(4))
            return Recipe(
                a.name, "https://www.npmjs.com/package/" + n, "npm",
                "https://registry.npmjs.org/" + n.replacingOccurrences(of: "/", with: "%2F") + "/latest")
        }
        if b.hasPrefix("brew:"), a.owner == .tool, let n = String(b.dropFirst(5)).capture(#"^([a-z0-9@.]+)$"#) {
            return Recipe(
                a.name, "https://formulae.brew.sh/formula/" + n, "brew",
                "https://formulae.brew.sh/api/formula/" + n + ".json")
        }
        return builtins[b]
    }
    static func probes(_ a: App, _ s: Settings, extra: Recipe? = nil) -> (String, [Probe]) {
        let r = recipe(a, s)
        let p = s.policy(a.id)
        if a.owner == .store || r?.kind == "store" {
            guard let id = a.bundle.capture(#"^([A-Za-z0-9.-]{2,155})$"#) else { return ("", []) }
            return (
                "https://apps.apple.com/" + s.region + "/",
                [
                    Probe(
                        "store",
                        "https://itunes.apple.com/lookup?bundleId=\(id)&entity=macSoftware&country=\(s.region)")
                ]
            )
        }
        if a.bundle == codex && !p.early { return (r?.page ?? "", []) }
        var probes = [Probe]()
        if a.feed == "https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/manifest/"
            && a.bundle == "com.google.antigravity"
        {
            probes.append(Probe("electron", a.feed + "latest-mac.yml"))
        }
        if let r, r.kind != "manual" { probes.append(Probe(r.kind, r.source, r.field ?? "")) }
        if let extra { probes.append(Probe(extra.kind, extra.source, extra.field ?? "")) }
        if p.early && r == nil && extra == nil {
            if validRepo(a.github) {
                return (github(a.github, a.name).page, [Probe("github_release", github(a.github, a.name).source)])
            }
            if !a.sparkle.isEmpty { probes.append(Probe("sparkle_appcast", a.sparkle)) }
            if !a.feed.isEmpty {
                let channel = a.channel.isEmpty ? "latest" : a.channel
                if channel.capture(#"^([a-zA-Z0-9_-]{1,32})$"#) != nil, let base = URL(string: a.feed) {
                    probes.append(
                        Probe("electron", base.appendingPathComponent(channel + "-mac.yml").absoluteString))
                }
            }
        }
        return (r?.page ?? extra?.page ?? "", probes)
    }
}
