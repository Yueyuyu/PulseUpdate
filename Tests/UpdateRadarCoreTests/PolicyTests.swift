import CryptoKit
import Foundation
import Testing

@testable import UpdateRadarCore

@Test func rawRulesAndRestrictedFeeds() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    try FileManager.default.createDirectory(at: h.file("recipes"), withIntermediateDirectories: true)
    let file = h.file("recipes/org.example.yaml")
    let text = """
        schema_version: 1
        bundle: org.example
        name: Sample
        source: https://example.org/releases.json
        kind: json_path
        page: https://example.org/
        field: items.0.version
        """
    try text.write(to: file, atomically: true, encoding: .utf8)
    let rules = try Rules.load(h, Settings())
    let probe = try #require(Catalog.probes(sample(), Settings(), extra: rules["org.example"]).1.first)
    let r = try Parser.read(
        Data(#"{"items":[{"version":"4.0"}]}"#.utf8), probe: probe, app: sample(), policy: Policy())
    #expect(r.version == "4.0")
    try (text + "\nupdate_tier: full").write(to: file, atomically: true, encoding: .utf8)
    #expect(throws: Problem.self) { try Rules.load(h, Settings()) }
}
@Test func policiesDoNotLeak() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let personal = FileManager.default.homeDirectoryForCurrentUser.path
    let key = personal + "/Applications/Test.app"
    try h.edit {
        $0.policies[key, default: Policy()].early = true
        $0.policies[key, default: Policy()].star = true
        $0.rulesURL = "private"
        $0.ruleKey = "private"
    }
    let exported = try h.export()
    let visible = String(decoding: exported, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
    #expect(!visible.contains(personal))
    #expect(!visible.contains("private"))
    try h.restore(exported)
    let s = try h.settings()
    #expect(!s.policy(key).early && s.policy(key).star)
}
@Test func selfRelease() throws {
    let raw = Data(
        #"{"tag_name":"v1.2.0","draft":false,"prerelease":false,"assets":[{"name":"SHA256SUMS.txt","browser_download_url":"https://example.org/SHA256SUMS.txt"}]}"#
            .utf8)
    let r = try SelfUpdate.parse(raw, "example/app")
    #expect(r.checksums == nil)
    #expect(r.version == "1.2.0")
}
@Test func deliveryFilters() {
    let now = Date()
    var f = Finding(
        app: sample(), status: .available, release: Release(version: "1.4"), checked: now, firstSeen: now)
    var p = Policy()
    #expect(f.alert(p, at: now))
    p.delayDays = 1
    #expect(!f.alert(p, at: now))
    p.delayDays = 0
    p.notify = "security"
    #expect(!f.alert(p, at: now))
    p.notify = "major"
    #expect(!f.alert(p, at: now))
    f.release?.version = "2.0"
    #expect(f.alert(p, at: now))
    f.checked = now.addingTimeInterval(-200000)
    #expect(!f.alert(p, at: now))
}
@Test func isolatedManualFeeds() throws {
    var a = sample()
    a.feed = "https://example.com/"
    a.channel = "arm64"
    #expect(Catalog.probes(a, Settings()).1.isEmpty)
    var s = Settings()
    s.policies[a.id, default: Policy()].early = true
    #expect(Catalog.probes(a, s).1.last?.url == "https://example.com/arm64-mac.yml")
    #expect(!Integrations.local(URL(string: "http://127.0.0.1:11434/other")!))
    #expect(Integrations.local(URL(string: "http://127.0.0.1:11434/api/generate")!))
}
@Test func independentCopies() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let db = try Store(h)
    var a = sample()
    try db.observe(a)
    a.path = "/tmp/other.app"
    try db.observe(a)
    #expect(try db.history().allSatisfy { $0.kind == "first" })
    #expect(try db.history().count == 2)
}
@Test func recoverableTransactions() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let db = try Store(h)
    do {
        try db.transaction {
            try db.put("key", "value")
            throw Problem("simulated interruption")
        }
    } catch {}
    #expect(try db.get("key", String.self) == nil)
    let old = Date()
    let cache = Cache(body: Data("release".utf8), etag: "tag", ok: old)
    try db.put("cache", cache)
    #expect(try Store(h).get("cache", Cache.self)?.body == cache.body)
    let probe = Probe("electron", "https://example.org/manifest")
    #expect(Client.key(probe, "cn") != Client.key(probe, "us"))
}
@Test func ignoreAppStorePolicy() throws {
    let legacy = try Settings.decode(Data(#"{"schemaVersion":1,"region":"cn"}"#.utf8))
    #expect(!legacy.ignoreAppStore)

    var s = Settings()
    var storeApp = sample()
    storeApp.path = "/Applications/GarageBand.app"
    storeApp.owner = .store
    var directApp = sample()
    directApp.path = "/Applications/Codex.app"
    directApp.owner = .independent

    #expect(!s.ignored(storeApp))
    #expect(!s.ignored(directApp))

    s.ignoreAppStore = true
    #expect(s.ignored(storeApp))
    #expect(!s.ignored(directApp))

    s.policies[storeApp.id, default: Policy()].star = true
    #expect(!s.ignored(storeApp))

    s.policies[storeApp.id, default: Policy()].paused = true
    #expect(s.ignored(storeApp))

    s.policies[directApp.id, default: Policy()].paused = true
    #expect(s.ignored(directApp))
}

@Test func watchlistOnlyAndCustomSources() throws {
    let legacy = try Settings.decode(Data(#"{"schemaVersion":1,"region":"cn"}"#.utf8))
    #expect(!legacy.watchlistOnly)

    var s = Settings()
    s.watchlistOnly = true
    var a = sample()
    a.path = "/Applications/CuaDriver.app"
    a.bundle = "com.trycua.driver"
    #expect(!s.watched(a))
    #expect(s.excludedByWatchlist(a))

    s.policies[a.id, default: Policy()].star = true
    #expect(s.watched(a))
    #expect(!s.excludedByWatchlist(a))
    #expect(s.interval(a) == Double(s.starMinutes * 60))

    var cli = App(
        name: "Chrome DevTools MCP", bundle: "npm:chrome-devtools-mcp",
        path: "/Users/test/.npm/_npx/abc/node_modules/chrome-devtools-mcp/package.json",
        version: "1.17.0", owner: .tool)
    s.watches.append("npm:chrome-devtools-mcp")
    #expect(s.watched(cli))
    #expect(!s.excludedByWatchlist(cli))

    let npxFinding = Finding(app: cli, status: .available, release: Release(version: "1.18.0"), checked: Date())
    #expect(npxFinding.upgradeMethod == .manual)

    cli.path = "/opt/homebrew/lib/node_modules/chrome-devtools-mcp/package.json"
    let globalFinding = Finding(app: cli, status: .available, release: Release(version: "1.18.0"), checked: Date())
    if Installer.findExecutable("npm") != nil {
        #expect(globalFinding.upgradeMethod == .npmGlobal("chrome-devtools-mcp"))
    }

    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let custom = try #require(
        Catalog.customGitHubRecipe(name: "CuaDriver", repo: "trycua/cua", prefix: "cua-driver-rs-v"))
    try h.saveCustomRecipe("com.trycua.driver", custom)
    #expect(h.customRecipes()["com.trycua.driver"]?.kind == "github_tag")
    #expect(h.customRecipes()["com.trycua.driver"]?.field == "cua-driver-rs-v")
    try h.saveCustomRecipe("com.trycua.driver", nil)
    #expect(h.customRecipes()["com.trycua.driver"] == nil)
}

@Test func monorepoTagsAndBrewCaskAndWatches() throws {
    let refs = Data(
        #"[{"ref":"refs/tags/cua-driver-rs-v0.9.1"},{"ref":"refs/tags/cua-driver-rs-v0.86.0"},{"ref":"refs/tags/cua-driver-rs-v0.87.0-nightly.1"},{"ref":"refs/tags/other-v9.9.9"}]"#
            .utf8)
    let stable = try Parser.read(
        refs,
        probe: Probe(
            "github_tag", "https://api.github.com/repos/trycua/cua/git/matching-refs/tags/cua-driver-rs-v",
            "cua-driver-rs-v"),
        app: sample(), policy: Policy())
    #expect(stable.version == "0.86.0")

    var pre = Policy()
    pre.prerelease = true
    let nightly = try Parser.read(
        refs,
        probe: Probe(
            "github_tag", "https://api.github.com/repos/trycua/cua/git/matching-refs/tags/cua-driver-rs-v",
            "cua-driver-rs-v"),
        app: sample(), policy: pre)
    #expect(nightly.version == "0.87.0-nightly.1")

    let caskJson = Data(#"{"version":"12.1.30313,0024.31300027","url":"https://example.org/app.dmg"}"#.utf8)
    let caskRel = try Parser.read(
        caskJson, probe: Probe("brew_cask", "https://formulae.brew.sh/api/cask/wpsoffice.json"), app: sample(),
        policy: Policy())
    #expect(caskRel.version == "12.1.30313")
    #expect(caskRel.build == "0024.31300027")
    #expect(caskRel.url == "https://example.org/app.dmg")

    #expect(Catalog.validWatch("gh:trycua/cua#cua-driver-rs-v"))
    #expect(Catalog.validWatch("npm:chrome-devtools-mcp"))
    #expect(Catalog.validWatch("npm:@deepseek-ai/dsh"))
    #expect(Catalog.validWatch("brew:gh"))
    #expect(!Catalog.validWatch("npm:../evil"))
    #expect(!Catalog.validWatch("gh:trycua/cua#../bad"))

    var brewApp = App(
        name: "LibreOffice", bundle: "org.libreoffice.script", path: "/Applications/LibreOffice.app",
        version: "26.8.4", owner: .brew, packageName: "libreoffice")
    let (_, probes) = Catalog.probes(brewApp, Settings())
    #expect(probes.first?.kind == "brew_cask")
    #expect(probes.first?.url == "https://formulae.brew.sh/api/cask/libreoffice.json")

    brewApp.bundle = "com.trycua.driver"
    brewApp.owner = .vendor
    brewApp.packageName = ""
    let (_, cuaProbes) = Catalog.probes(brewApp, Settings())
    #expect(cuaProbes.first?.kind == "github_tag")
    #expect(cuaProbes.first?.field == "cua-driver-rs-v")
}

@Test func proxyBridgingAndGitHubUpgradeRouting() throws {
    var directSettings = Settings()
    directSettings.proxy = "direct"
    #expect(
        Installer.proxyEnvironment(
            for: directSettings, systemProxy: ["HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": 7890]
        ).isEmpty)

    var customSettings = Settings()
    customSettings.proxy = "custom"
    customSettings.proxyHost = "127.0.0.1"
    customSettings.proxyPort = 7897
    let customEnv = Installer.proxyEnvironment(for: customSettings)
    #expect(customEnv["https_proxy"] == "http://127.0.0.1:7897")
    #expect(customEnv["HTTPS_PROXY"] == "http://127.0.0.1:7897")
    #expect(customEnv["no_proxy"] == "localhost,127.0.0.1,::1")

    let systemEnv = Installer.proxyEnvironment(
        for: Settings(),
        systemProxy: [
            "HTTPEnable": 1,
            "HTTPProxy": "127.0.0.1",
            "HTTPPort": 7890,
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": 7890,
            "SOCKSEnable": 1,
            "SOCKSProxy": "127.0.0.1",
            "SOCKSPort": 7890,
            "ExceptionsList": ["*.local", "*zhihu.com", "127.*", "10.*", "192.168.*", "127.0.0.1", "localhost"],
        ]
    )
    #expect(systemEnv["http_proxy"] == "http://127.0.0.1:7890")
    #expect(systemEnv["https_proxy"] == "http://127.0.0.1:7890")
    #expect(systemEnv["all_proxy"] == nil)
    #expect(systemEnv["ALL_PROXY"] == nil)
    #expect(systemEnv["no_proxy"] == ".local,.zhihu.com,127.0.0.1,localhost")

    let socksOnly = Installer.proxyEnvironment(
        for: Settings(),
        systemProxy: [
            "SOCKSEnable": 1,
            "SOCKSProxy": "127.0.0.1",
            "SOCKSPort": 1080,
        ]
    )
    #expect(socksOnly["all_proxy"] == "socks5h://127.0.0.1:1080")
    #expect(socksOnly["https_proxy"] == "socks5h://127.0.0.1:1080")

    #expect(Installer.sanitizedCuaDriverVersion("0.87.0") == "0.87.0")
    #expect(Installer.sanitizedCuaDriverVersion("cua-driver-rs-v0.87.0") == "0.87.0")
    #expect(Installer.sanitizedCuaDriverVersion("v0.87.1-rc.1") == "0.87.1-rc.1")
    #expect(Installer.sanitizedCuaDriverVersion("../../etc/passwd") == nil)

    let sampleScript = Data("#!/usr/bin/env bash\necho ok\n".utf8)
    let validSampleHash = SHA256.hash(data: sampleScript).map { String(format: "%02x", $0) }.joined()
    try Installer.verifyCuaInstallerChecksum(
        script: sampleScript,
        manifest: "\(validSampleHash)  _install-rust.sh\n"
    )
    let realHash = Installer.parseSHA256Checksum(
        for: "_install-rust.sh",
        in: """
        \(validSampleHash)  other.tar.gz
        ca37a24099afa2f0e91e9aca4e434ed7d11f183cccb1828fe22e750183005440  _install-rust.sh
        """
    )
    #expect(realHash == "ca37a24099afa2f0e91e9aca4e434ed7d11f183cccb1828fe22e750183005440")
    var rejectedTampered = false
    do {
        try Installer.verifyCuaInstallerChecksum(
            script: sampleScript,
            manifest: "ca37a24099afa2f0e91e9aca4e434ed7d11f183cccb1828fe22e750183005440  _install-rust.sh"
        )
    } catch {
        rejectedTampered = true
    }
    #expect(rejectedTampered)
    #expect(
        Installer.shouldFallbackCuaDriverToGitHub(
            Problem("Could not check for updates: Could not reach cua.ai: io: Connection refused.")
        )
    )
    #expect(!Installer.shouldFallbackCuaDriverToGitHub(CancellationError()))

    let unsignedApp = App(
        name: "FlClash", bundle: "com.follow.clash", path: "/Applications/FlClash.app",
        version: "0.9.6", team: "", owner: .unknown, github: "concord-net/FlClash")
    let ghPayload = Data(
        """
        [{
          "tag_name": "v0.9.7",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-26T00:00:00Z",
          "body": "Release notes",
          "assets": [{
            "name": "FlClash-0.9.7-macos-\(Catalog.silicon ? "arm64" : "amd64").dmg",
            "size": 25000000,
            "digest": "sha256:d7af796411493b5dbdd0771d48d7eb83bb2677da3470134a8255a466c889a498",
            "browser_download_url": "https://github.com/concord-net/FlClash/releases/download/v0.9.7/FlClash-0.9.7-macos-\(Catalog.silicon ? "arm64" : "amd64").dmg"
          }]
        }]
        """.utf8)
    let parsedRel = try Parser.read(
        ghPayload,
        probe: Probe("github_release", "https://api.github.com/repos/concord-net/FlClash/releases?per_page=15"),
        app: unsignedApp, policy: Policy())
    #expect(parsedRel.sha256 == "d7af796411493b5dbdd0771d48d7eb83bb2677da3470134a8255a466c889a498")

    let officialSources = [
        Evidence(origin: "github_release", host: "api.github.com", code: "200", version: "0.9.7")
    ]
    let ghFinding = Finding(
        app: unsignedApp, status: .available, release: parsedRel,
        page: "https://github.com/concord-net/FlClash/releases",
        sources: officialSources,
        checked: Date())
    #expect(ghFinding.isFromGitHub)
    #expect(ghFinding.githubRepo == "concord-net/FlClash")
    #expect(ghFinding.upgradeMethod == .officialDirect)
    #expect(ghFinding.upgradeMethod.isLocalInstall)
    #expect(ghFinding.upgradeMethod.isPackageDownload)

    // Redirect allowlist permits official GitHub asset CDNs and blocks third-party mirrors
    let ghRecipe = Catalog.builtins["com.follow.clash"]
    let initURL = try #require(URL(string: parsedRel.url))
    #expect(
        Catalog.officialRedirectAllowed(
            URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/123")!,
            initial: initURL, sources: officialSources, recipe: ghRecipe))
    #expect(
        Catalog.officialRedirectAllowed(
            URL(string: "https://objects.githubusercontent.com/asset.dmg")!,
            initial: initURL, sources: officialSources, recipe: ghRecipe))
    #expect(
        !Catalog.officialRedirectAllowed(
            URL(string: "https://mirror.evil.example/FlClash.dmg")!,
            initial: initURL, sources: officialSources, recipe: ghRecipe))

    // Strict blocking for mismatched repo, mirror URL, forged source, unlisted app, self app, or signed downgrade
    var wrongRepoRel = parsedRel
    wrongRepoRel.url = "https://github.com/other-user/FlClash/releases/download/v0.9.7/FlClash.dmg"
    #expect(
        Finding(
            app: unsignedApp, status: .available, release: wrongRepoRel,
            page: "https://github.com/concord-net/FlClash/releases", sources: officialSources, checked: Date()
        ).upgradeMethod == .manual)

    var mirrorRel = parsedRel
    mirrorRel.url = "https://mirror.example.com/FlClash-0.9.7.dmg"
    #expect(
        Finding(
            app: unsignedApp, status: .available, release: mirrorRel,
            page: "https://github.com/concord-net/FlClash/releases", sources: officialSources, checked: Date()
        ).upgradeMethod == .manual)

    #expect(
        Finding(
            app: unsignedApp, status: .available, release: parsedRel,
            page: "https://github.com/concord-net/FlClash/releases",
            sources: [Evidence(origin: "github_release", host: "fake.example.com", code: "200", version: "0.9.7")],
            checked: Date()
        ).upgradeMethod == .manual)

    var unlistedApp = unsignedApp
    unlistedApp.bundle = "dev.unlisted.example"
    #expect(
        Finding(
            app: unlistedApp, status: .available, release: parsedRel,
            page: "https://github.com/concord-net/FlClash/releases", sources: officialSources, checked: Date()
        ).upgradeMethod == .manual)

    var selfApp = unsignedApp
    selfApp.bundle = Catalog.own
    #expect(
        Finding(
            app: selfApp, status: .available, release: parsedRel,
            page: "https://github.com/Yueyuyu/PulseUpdate/releases", sources: officialSources, checked: Date()
        ).upgradeMethod == .manual)

    // Official identity check permits Rosetta x86_64 -> native Host.arch upgrade but blocks wrong bundle / signed downgrade
    let oldIntel = App(
        name: "Antigravity Tools", bundle: "com.lbjlaq.antigravity-tools",
        path: "/Applications/Antigravity Tools.app", version: "5.0.5", team: "", arch: "x86_64",
        identity: "1/100", owner: .unknown)
    let newNative = App(
        name: "Antigravity Tools", bundle: "com.lbjlaq.antigravity-tools",
        path: "/tmp/Antigravity Tools.app", version: "5.0.8", team: "", arch: Host.arch,
        identity: "1/200", owner: .unknown)
    try Verification.identityOfficial(oldIntel, newNative)
    var signedOld = oldIntel
    signedOld.team = "EQHXZ8M8AV"
    #expect(throws: Problem.self) { try Verification.identityOfficial(signedOld, newNative) }
    var wrongBundle = newNative
    wrongBundle.bundle = "com.evil.spoof"
    #expect(throws: Problem.self) { try Verification.identityOfficial(oldIntel, wrongBundle) }

    let uvApp = App(
        name: "uv", bundle: "tool:uv", path: "/bin/sh", version: "0.13.12", owner: .tool, github: "astral-sh/uv")
    let uvFinding = Finding(
        app: uvApp, status: .available, release: Release(version: "0.14.0"),
        page: "https://github.com/astral-sh/uv/releases/tag/0.14.0",
        sources: [Evidence(origin: "github_release", host: "api.github.com", code: "200", version: "0.14.0")],
        checked: Date())
    #expect(uvFinding.isFromGitHub)
    #expect(uvFinding.githubRepo == "astral-sh/uv")
    #expect(uvFinding.upgradeMethod == .selfUpdateCLI("uv"))
    #expect(uvFinding.upgradeMethod.isLocalInstall)

    // Stable GitHub releases prefer non-beta, non-portable DMG over alphabetically earlier beta/portable assets
    let dbxPayload = Data(
        """
        [{
          "tag_name": "v0.6.85",
          "draft": false,
          "prerelease": false,
          "assets": [
            {"name": "dbx-jdbc-plugin-latest.zip", "size": 1000, "browser_download_url": "https://github.com/t8y2/dbx/releases/download/v0.6.85/dbx-jdbc-plugin-latest.zip"},
            {"name": "DBX_0.6.85-beta.20261224.1_\(Catalog.silicon ? "arm64" : "x64").dmg", "size": 48829959, "browser_download_url": "https://github.com/t8y2/dbx/releases/download/v0.6.85/DBX_0.6.85-beta.20261224.1_\(Catalog.silicon ? "arm64" : "x64").dmg"},
            {"name": "DBX_0.6.85_\(Catalog.silicon ? "arm64" : "x64")-portable.zip", "size": 46550860, "browser_download_url": "https://github.com/t8y2/dbx/releases/download/v0.6.85/DBX_0.6.85_\(Catalog.silicon ? "arm64" : "x64")-portable.zip"},
            {"name": "DBX_0.6.85_\(Catalog.silicon ? "arm64" : "x64").dmg", "size": 48829959, "browser_download_url": "https://github.com/t8y2/dbx/releases/download/v0.6.85/DBX_0.6.85_\(Catalog.silicon ? "arm64" : "x64").dmg"}
          ]
        }]
        """.utf8)
    let dbxRel = try Parser.read(
        dbxPayload, probe: Probe("github_release", "https://api.github.com/repos/t8y2/dbx/releases?per_page=15"),
        app: sample(), policy: Policy())
    #expect(dbxRel.url.hasSuffix("/DBX_0.6.85_\(Catalog.silicon ? "arm64" : "x64").dmg"))
}
