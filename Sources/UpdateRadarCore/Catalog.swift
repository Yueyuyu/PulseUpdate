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
    package init(
        _ name: String, _ page: String, _ kind: String = "manual", _ source: String = "", field: String? = nil
    ) {
        self.name = name
        self.page = page
        self.kind = kind
        self.source = source
        self.field = field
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
        "com.trycua.driver": "https://github.com/trycua/cua/releases",
        "com.dbx.app": "https://github.com/t8y2/dbx/releases",
        "tool:uv": "https://github.com/astral-sh/uv/releases",
        "com.lbjlaq.antigravity-tools": "https://github.com/lbjlaq/Antigravity-Manager/releases",
    ]
    static let identities = [codex: "2DC432GLL2", "notion.id": "LBQJ96FQ8D", "com.microsoft.VSCode": "UBF8T346G9"]
    package static let tools = [
        "@openai/codex": "Codex CLI", "@anthropic-ai/claude-code": "Claude Code",
        "@google/gemini-cli": "Gemini CLI",
        "chrome-devtools-mcp": "Chrome DevTools MCP",
        "cf": "Cloudflare CLI (cf)",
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
        "com.kingsoft.wpsoffice.mac.global": brewCask(
            "wpsoffice", "WPS Office Global", page: "https://www.wps.com/office/mac/"),
        "com.kingsoft.wpsoffice.mac": Recipe("WPS Office", "https://mac.wps.cn/"),
        "com.microsoft.VSCode": Recipe(
            "Visual Studio Code", "https://code.visualstudio.com/Download", "vscode", vscode),
        "com.trycua.driver": githubTag("trycua/cua", "CuaDriver", prefix: "cua-driver-rs-v"),
        "com.lbjlaq.antigravity-tools": github("lbjlaq/Antigravity-Manager", "Antigravity Tools", prefix: "v"),
        "com.termius-dmg.mac": brewCask("termius", "Termius", page: "https://termius.com/download/macos"),
        "com.vmware.fusion": Recipe(
            "VMware Fusion", "https://support.broadcom.com/group/ecx/productdownloads?subfamily=VMware+Fusion"),
        "tool:uv": github("astral-sh/uv", "uv"),
        "brew:dbx-cli": githubTag("t8y2/dbx", "dbx-cli", prefix: "packages-v"),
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
    static func github(_ repo: String, _ name: String, prefix: String = "") -> Recipe {
        let count = prefix.isEmpty ? 15 : 40
        return Recipe(
            name, "https://github.com/" + repo + "/releases", "github_release",
            "https://api.github.com/repos/" + repo + "/releases?per_page=\(count)",
            field: prefix.isEmpty ? nil : prefix)
    }
    static func githubTag(_ repo: String, _ name: String, prefix: String) -> Recipe {
        Recipe(
            name, "https://github.com/" + repo + "/releases", "github_tag",
            "https://api.github.com/repos/" + repo + "/git/matching-refs/tags/" + prefix,
            field: prefix)
    }
    static func brewCask(_ cask: String, _ name: String, page: String? = nil) -> Recipe {
        Recipe(
            name, page ?? ("https://formulae.brew.sh/cask/" + cask), "brew_cask",
            "https://formulae.brew.sh/api/cask/" + cask + ".json")
    }
    package static func validRepo(_ input: String) -> Bool {
        input.capture(#"^([A-Za-z0-9][A-Za-z0-9-]{0,38}/[a-zA-Z0-9_][A-Za-z0-9_.-]{0,99})$"#) == input
            && !input.contains("..")
    }
    package static func validTagPrefix(_ input: String) -> Bool {
        input.capture(#"^([A-Za-z0-9._/-]{1,64})$"#) == input && !input.contains("..") && !input.hasPrefix("/")
    }
    package static func parseGitHubWatch(_ raw: String) -> (repo: String, prefix: String)? {
        let parts = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let repo = parts.first, validRepo(repo) else { return nil }
        let prefix = parts.count > 1 ? parts[1] : ""
        guard prefix.isEmpty || validTagPrefix(prefix) else { return nil }
        return (repo, prefix)
    }
    package static func validNpmPackage(_ name: String) -> Bool {
        name.capture(#"^((?:@[a-z0-9._-]+/)?[a-z0-9][a-z0-9._-]{0,120})$"#) == name && !name.contains("..")
    }
    package static func validBrewFormula(_ name: String) -> Bool {
        name.capture(#"^([a-z0-9][a-z0-9@._+-]{0,80})$"#) == name && !name.contains("..")
    }
    package static func customGitHubRecipe(name: String, repo: String, prefix: String = "") -> Recipe? {
        guard validRepo(repo), prefix.isEmpty || validTagPrefix(prefix) else { return nil }
        if prefix.isEmpty {
            return Recipe(
                name, "https://github.com/" + repo + "/releases", "github_release",
                "https://api.github.com/repos/" + repo + "/releases")
        }
        return githubTag(repo, name, prefix: prefix)
    }
    package static func customCaskRecipe(name: String, cask: String) -> Recipe? {
        guard validBrewFormula(cask) else { return nil }
        return brewCask(cask, name)
    }
    package static func validWatch(_ w: String) -> Bool {
        if builtins[w] != nil { return true }
        if w.hasPrefix("gh:") { return parseGitHubWatch(String(w.dropFirst(3))) != nil }
        if w.hasPrefix("npm:") { return validNpmPackage(String(w.dropFirst(4))) }
        if w.hasPrefix("brew:") { return validBrewFormula(String(w.dropFirst(5))) }
        return false
    }
    package static func watch(_ w: String) -> App {
        let display: String
        if let builtin = builtins[w] {
            display = builtin.name
        } else if w.hasPrefix("npm:") {
            let pkg = String(w.dropFirst(4))
            display = tools[pkg] ?? pkg
        } else if w.hasPrefix("brew:") {
            display = String(w.dropFirst(5))
        } else if w.hasPrefix("gh:") {
            display = String(w.dropFirst(3))
        } else {
            display = w
        }
        return App(name: display, bundle: w, path: "", version: "", owner: .subscription)
    }
    static func cleanFeed(_ input: String) -> String {
        guard let u = URL(string: input), u.scheme == "https", u.user == nil, u.password == nil, u.query == nil,
            u.fragment == nil,
            u.port == nil, u.host != nil
        else { return "" }
        return input
    }
    static let githubAssetHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
        "codeload.github.com",
    ]
    package static func officialGitHubRepo(sources: [Evidence], recipe: Recipe?) -> String? {
        guard sources.contains(where: { $0.origin == "github_release" && $0.host == "api.github.com" }),
            let recipe, recipe.kind == "github_release",
            let repo = recipe.source.capture(
                #"^https://api\.github\.com/repos/([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)/releases"#),
            validRepo(repo)
        else { return nil }
        return repo
    }
    package static func officialDownloadAllowed(
        url: URL, sources: [Evidence], recipe: Recipe?
    ) -> Bool {
        guard HTTP.permitted(url), ["dmg", "zip"].contains(url.pathExtension.lowercased()),
            let host = url.host?.lowercased(), !url.path.contains(".."), let recipe, !recipe.source.isEmpty
        else { return false }
        if recipe.kind == "github_release" {
            guard let repo = officialGitHubRepo(sources: sources, recipe: recipe) else { return false }
            return host == "github.com"
                && url.path.lowercased().hasPrefix("/" + repo.lowercased() + "/releases/download/")
        }
        guard let sourceHost = URL(string: recipe.source)?.host?.lowercased(),
            sources.contains(where: { $0.host.lowercased() == sourceHost && $0.detail.isEmpty })
        else { return false }
        let allowedRoots = [recipe.source, recipe.page]
            .compactMap { URL(string: $0)?.host?.lowercased() }
        return allowedRoots.contains { officialHost in
            host == officialHost || host.hasSuffix("." + officialHost)
        }
    }
    package static func officialRedirectAllowed(
        _ next: URL, initial: URL, sources: [Evidence], recipe: Recipe?
    ) -> Bool {
        guard HTTP.permitted(next), let host = next.host?.lowercased() else { return false }
        if officialGitHubRepo(sources: sources, recipe: recipe) != nil {
            return githubAssetHosts.contains(host) || host.hasSuffix(".githubusercontent.com")
        }
        if let initHost = initial.host?.lowercased(), host == initHost || host.hasSuffix("." + initHost) {
            return true
        }
        let allowedRoots = [recipe?.source, recipe?.page]
            .compactMap { $0.flatMap(URL.init(string:))?.host?.lowercased() }
        return allowedRoots.contains { host == $0 || host.hasSuffix("." + $0) }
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
        if let builtin = builtins[b] { return builtin }
        if b.hasPrefix("gh:"), let parsed = parseGitHubWatch(String(b.dropFirst(3))) {
            return parsed.prefix.isEmpty
                ? github(parsed.repo, a.name)
                : githubTag(parsed.repo, a.name, prefix: parsed.prefix)
        }
        if b.hasPrefix("npm:"), validNpmPackage(String(b.dropFirst(4))) {
            let n = String(b.dropFirst(4))
            return Recipe(
                a.name, "https://www.npmjs.com/package/" + n, "npm",
                "https://registry.npmjs.org/" + n.replacingOccurrences(of: "/", with: "%2F") + "/latest")
        }
        if b.hasPrefix("brew:"), validBrewFormula(String(b.dropFirst(5))) {
            let n = String(b.dropFirst(5))
            return Recipe(
                a.name, "https://formulae.brew.sh/formula/" + n, "brew",
                "https://formulae.brew.sh/api/formula/" + n + ".json")
        }
        if a.owner == .brew, !a.packageName.isEmpty, validBrewFormula(a.packageName) {
            return brewCask(a.packageName, a.name)
        }
        return nil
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
        var probes = [Probe]()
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
