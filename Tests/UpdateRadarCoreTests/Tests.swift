import CryptoKit
import Foundation
import Testing

@testable import UpdateRadarCore

func temp() throws -> Home {
    let home = Home(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    try home.prepare()
    return home
}
func sample() -> App {
    App(name: "Test", bundle: "org.example", path: "/tmp/test.app", version: "1.2.0", build: "200")
}

@Test func versionOrdering() {
    #expect("v1.2".compared(to: "1.2.0") == .orderedSame)
    #expect("1.0.0-beta.10".compared(to: "1.0.0-beta.2") == .orderedDescending)
    #expect("1.0.0-alpha.1".compared(to: "1.0.0") == .orderedAscending)
    #expect("13.23.492".compared(to: "13.8") == .orderedDescending)
    #expect("invalid".compared(to: "1.0") == nil)
}
@Test func channels() throws {
    var a = sample()
    a.bundle = "com.tencent.qq"
    a.owner = .store
    a.feed = "https://example.com/"
    #expect(Catalog.probes(a, Settings()).1.first?.kind == "store")
    a.owner = .independent
    a.bundle = Catalog.codex
    #expect(Catalog.probes(a, Settings()).1.first?.kind == "sparkle_appcast")
    #expect(!HTTP.permitted(URL(string: "https://localhost/")!))
    #expect(!HTTP.permitted(URL(string: "https://127.0.0.1/")!))
    #expect(!Catalog.validRepo("abc/../foo"))
    #expect(Catalog.validWatch("gh:owner/repo"))
    #expect(!Catalog.validWatch("gh:owner/repo?token=value"))
}
@Test func parser() throws {
    let input = """
        version: 1.4.0
        files:
          - url: delta.zip
        path: full.zip
        sha512: ABC
        stagingPercentage: 5
        """
    let r = try Parser.read(
        Data(input.utf8), probe: Probe("electron", "https://example.com/latest-mac.yml"), app: sample(),
        policy: Policy())
    #expect(r.url == "https://example.com/full.zip")
    #expect(r.sha512 == "ABC")
    #expect(Radar.classify(sample(), r, policy: Policy(), source: "electron") == .published)
    let store = Data(#"{"results":[]}"#.utf8)
    #expect(throws: Problem.self) {
        try Parser.read(store, probe: Probe("store", ""), app: sample(), policy: Policy())
    }
    let github = Data(
        #"[{"tag_name":"v3.0-beta.1","draft":false,"prerelease":true},{"tag_name":"other-v8","draft":false,"prerelease":false},{"tag_name":"v2.9","draft":false,"prerelease":false}]"#
            .utf8)
    let stable = try Parser.read(github, probe: Probe("github_release", ""), app: sample(), policy: Policy())
    #expect(stable.version == "2.9")
    var p = Policy()
    p.prerelease = true
    let beta = try Parser.read(github, probe: Probe("github_release", ""), app: sample(), policy: p)
    #expect(beta.version == "3.0-beta.1")
}
@Test func appcast() throws {
    let xml = """
        <rss xmlns:sparkle="urn:sparkle"><channel>
         <item><sparkle:version>202</sparkle:version><sparkle:minimumSystemVersion>99.1</sparkle:minimumSystemVersion><enclosure url="https://example.com/future.zip"/></item>
         <item><sparkle:version>201</sparkle:version><sparkle:shortVersionString>1.2.0</sparkle:shortVersionString>
         <enclosure url="https://example.com/full.zip" sparkle:edSignature="TEST"/>
         <sparkle:deltas><enclosure url="https://example.com/delta.zip" sparkle:deltaFrom="190"/></sparkle:deltas></item>
        </channel></rss>
        """
    let r = try Parser.read(Data(xml.utf8), probe: Probe("sparkle_appcast", ""), app: sample(), policy: Policy())
    #expect(r.build == "201")
    #expect(r.url.hasSuffix("full.zip"))
    #expect(Radar.classify(sample(), r, policy: Policy(), source: "sparkle_appcast") == .available)
}
@Test func historyAndConfiguration() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let db = try Store(h)
    var a = sample()
    try db.observe(a)
    try db.observe(a)
    a.component = "1.2"
    a.version = "2"
    try db.observe(a)
    #expect(try db.history().map(\.kind) == ["component", "observed", "first"])
    try h.edit {
        $0.automatic = true
        $0.webhook = true
        $0.proxyHost = "example.com"
        $0.ai = true
    }
    let data = try h.export()
    #expect(!String(decoding: data, as: UTF8.self).contains("example.com"))
    try h.restore(data)
    let new = try h.settings()
    #expect(!new.automatic && !new.webhook && !new.ai)
    #expect(try Settings.decode(Data("{}".utf8)).starMinutes == 30)
    #expect(throws: Problem.self) { try h.restore(Data(#"{"schemaVersion":999}"#.utf8)) }
    let lock = try h.lock("check")
    defer { lock.unlock() }
    #expect(throws: Problem.self) { try h.lock("check") }
}
@Test func policiesAndRetry() throws {
    let now = Date()
    #expect(HTTP.retry("300", 0, now: now).timeIntervalSince(now) == 300)
    var p = Policy()
    p.skip = "1.3"
    #expect(Radar.classify(sample(), Release(version: "1.3"), policy: p, source: "electron") == .held)
    #expect(Radar.classify(sample(), Release(version: "1.4"), policy: p, source: "electron") == .available)
    var s = Settings()
    s.focus = true
    #expect(s.muted(p, at: now))
    p.star = true
    #expect(!s.muted(p, at: now))
}
@Test func ruleSignature() throws {
    let key = Curve25519.Signing.PrivateKey()
    let pub = key.publicKey.rawRepresentation.base64EncodedString()
    let data = Data(#"{"revision":2,"expires":"2099-12-31T12:00:00Z","rules":{},"revoked":[]}"#.utf8)
    let raw = try JSONEncoder().encode(["payload": data, "signature": try key.signature(for: data)])
    #expect(try Rules.verified(raw, key: pub, minimum: 1).revision == 2)
    #expect(throws: Problem.self) { try Rules.verified(raw, key: pub, minimum: 2) }
    #expect(throws: Problem.self) { try Rules.verified(raw, key: "AA==", minimum: 0) }
}
