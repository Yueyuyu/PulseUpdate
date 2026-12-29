import CryptoKit
import Foundation
import Testing

@testable import UpdateRadarCore

private func fixture(_ u: URL, _ version: String) throws {
    let exec = u.appendingPathComponent("Contents/MacOS")
    try FileManager.default.createDirectory(at: exec, withIntermediateDirectories: true)
    let info = [
        "CFBundleExecutable": "Test", "CFBundleIdentifier": "org.pulseupdate.fixture", "CFBundleVersion": version,
        "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL",
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(
        to: u.appendingPathComponent("Contents/Info.plist"))
    try FileManager.default.copyItem(
        at: URL(fileURLWithPath: "/usr/bin/true"), to: exec.appendingPathComponent("Test"))
    try Verification.run("/usr/bin/codesign", ["--force", "--sign", "-", u.path])
}

@Test func realFileExchangeAndRecovery() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let id = UUID().uuidString
    let old = h.file("Example.app")
    let new = h.file("vault/" + id + "/Example.app")
    try fixture(old, "1")
    try fixture(new, "2")
    let a = try #require(Scanner.inspect(old))
    let b = try #require(Scanner.inspect(new))
    let journal = Backup(id: id, app: a, replacement: b, when: Date(), bytes: 0, state: "switching")
    #expect(Exchange.state(journal, h) == "staged")
    try Exchange.commit(old, new) {
        try Verification.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", old.path])
    }
    #expect(Scanner.inspect(old)?.version == "2")
    #expect(Exchange.state(journal, h) == "installed")
    try Exchange.swap(old, new)
    #expect(throws: Problem.self) { try Exchange.commit(old, new) { throw Problem("Injected failure") } }
    #expect(Scanner.inspect(old)?.identity == a.identity)
    #expect(Scanner.inspect(new)?.identity == b.identity)
    try Data("tampered".utf8).write(to: new.appendingPathComponent("Contents/Info.plist"))
    #expect(throws: Problem.self) {
        try Verification.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path])
    }
    #expect(Exchange.state(journal, h) == "review")
}
@Test func zipAndLinks() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let source = h.file("Fixture.app")
    let out = h.file("out.app")
    let zip = h.file("test.zip")
    try fixture(source, "9")
    try Verification.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", source.path, zip.path])
    let raw = try Data(contentsOf: zip)
    try Verification.zipBudget(raw)
    try Verification.unpack(zip, h.root, out)
    #expect(Scanner.inspect(out)?.version == "9")
    try Verification.run("/usr/bin/codesign", ["--verify", "--strict", out.path])
    var unsafe = raw
    let name = try #require(unsafe.range(of: Data("Fixture.app".utf8), options: .backwards))
    unsafe.replaceSubrange(name.lowerBound..<name.lowerBound + 3, with: Data("../".utf8))
    #expect(throws: Problem.self) { try Verification.zipBudget(unsafe) }
    try FileManager.default.createSymbolicLink(at: out.appendingPathComponent("outside"), withDestinationURL: zip)
    #expect(throws: Problem.self) { try Verification.inspectTree(out) }
}
@Test func verificationGate() throws {
    var a = sample()
    a.arch = Host.arch
    a.team = "A"
    a.identity = "a"
    var b = a
    b.identity = "b"
    try Verification.identity(a, b)
    b.team = "B"
    #expect(throws: Problem.self) { try Verification.identity(a, b) }
    b.team = ""
    #expect(throws: Problem.self) { try Verification.identity(a, b) }
    let bytes = Data("package".utf8)
    let k = Curve25519.Signing.PrivateKey()
    let pub = k.publicKey.rawRepresentation.base64EncodedString()
    var r = Release(version: "2")
    r.ed = try k.signature(for: bytes).base64EncodedString()
    r.sha512 = Data(SHA512.hash(data: bytes)).base64EncodedString()
    try Verification.hash(bytes, r, pub)
    #expect(throws: Problem.self) { try Verification.hash(Data("changed".utf8), r, pub) }
    r.ed = "not a signature"
    #expect(throws: Problem.self) { try Verification.hash(bytes, r, pub) }
    r.ed = ""
    r.sha512 = ""
    #expect(throws: Problem.self) { try Verification.hash(bytes, r, pub) }
}
@Test func disabledOwner() {
    var app = sample()
    app.bundle = "notion.id"
    app.team = "LBQJ96FQ8D"
    let release = Release(version: "2", url: "https://desktop-release.notion-static.com/next.zip", sha512: "digest")
    for owner in [Owner.unknown, .managed, .brew, .helper, .store, .tool, .subscription, .vendor] {
        app.owner = owner
        #expect(!Finding(app: app, status: .available, release: release).canStage)
    }
    app.owner = .independent
    #expect(!Finding(app: app, status: .failed, release: release).canStage)
    #expect(!Finding(app: app, status: .available, release: release, reason: "custom").canStage)
}
@Test func directUpgradePlansAndParsers() throws {
    let jb = Data(
        #"{"IIU":[{"version":"2026.3.1","date":"2026-12-03","downloads":{"macM1":{"link":"https://download.jetbrains.com/idea/idea-2026.3.1-aarch64.dmg","size":1644731406},"mac":{"link":"https://download.jetbrains.com/idea/idea-2026.3.1.dmg","size":1644731406}}}]}"#
            .utf8)
    let jbr = try Parser.read(jb, probe: Probe("jetbrains", ""), app: sample(), policy: Policy())
    #expect(jbr.version == "2026.3.1")
    #expect(jbr.date == "2026-12-03")
    #expect(jbr.url.hasSuffix(".dmg"))

    let agyHTML = Data(
        #"<a href="https://storage.googleapis.com/antigravity-public/antigravity-hub/2.41.0-123/darwin-\#(Catalog.silicon ? "arm" : "x64")/Antigravity.dmg">Download</a>"#
            .utf8)
    let agyr = try Parser.read(agyHTML, probe: Probe("antigravity", ""), app: sample(), policy: Policy())
    #expect(agyr.version == "2.41.0")
    #expect(agyr.url.hasSuffix("/Antigravity.dmg"))

    var vendorApp = App(
        name: "Antigravity", bundle: "com.google.antigravity", path: "/Applications/Antigravity.app",
        version: "2.40.1", team: "EQHXZ8M8AV", owner: .vendor)
    let vendorFinding = Finding(app: vendorApp, status: .available, release: agyr)
    #expect(!vendorFinding.canStage)
    #expect(vendorFinding.upgradeMethod == .signedDirect)

    vendorApp.owner = .managed
    #expect(Finding(app: vendorApp, status: .available, release: agyr).upgradeMethod == .manual)

    let storeApp = App(
        name: "GarageBand", bundle: "com.apple.garageband10", path: "/Applications/GarageBand.app",
        version: "10.4.14", owner: .store)
    let storeFinding = Finding(app: storeApp, status: .available, release: Release(version: "10.4.15"))
    #expect(storeFinding.upgradeMethod == .appStore)

    // Verify stale cached results without URL hydrate automatically from cached HTTP payloads
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let db = try Store(h)
    let settings = Settings()
    let jbApp = App(
        name: "IntelliJ IDEA", bundle: "com.jetbrains.intellij", path: "/Applications/IntelliJ IDEA.app",
        version: "2026.3.0.1", team: "2ZEFAR8TH3", owner: .vendor)
    let probe = try #require(Catalog.probes(jbApp, settings).1.first)
    let scope = appVersion + "|" + settings.region + "|false"
    try db.put(
        Client.key(probe, scope), Cache(body: jb, etag: nil, modified: nil, ok: Date(), next: nil, failures: 0))
    let staleFinding = Finding(
        app: jbApp, status: .available, release: Release(version: "2026.3.1"), checked: Date())
    #expect(staleFinding.upgradeMethod == .manual)
    let hydrated = Radar.hydrateFromHTTPCache(staleFinding, settings, db, nil)
    #expect(hydrated.release?.url.hasSuffix(".dmg") == true)
    #expect(hydrated.upgradeMethod == .signedDirect)

    // Chrome parser ignores tiny early rollouts (< 50%) and selects GA stable release
    let chromeReleases = Data(
        """
        {"releases":[
          {"version":"160.0.8195.19","fraction":0.005,"pinnable":false,"serving":{"startTime":"2026-12-09T19:56:35Z"}},
          {"version":"159.0.8154.59","fraction":0.99,"pinnable":false,"serving":{"startTime":"2026-12-14T21:04:38Z"}}
        ]}
        """.utf8)
    let chromeApp = App(
        name: "Google Chrome", bundle: "com.google.Chrome", path: "/Applications/Google Chrome.app",
        version: "159.0.8154.59", team: "EQHXZ8M8AV", owner: .helper)
    let chromeRel = try Parser.read(
        chromeReleases, probe: Probe("chrome", Catalog.chrome), app: chromeApp, policy: Policy())
    #expect(chromeRel.version == "159.0.8154.59")
    #expect(chromeRel.date == "2026-12-14T21:04:38Z")
    #expect(chromeRel.url.hasSuffix("/googlechrome.dmg"))

    // Legacy Chrome versions payload remains supported
    let chromeLegacy = Data(#"{"versions":[{"version":"159.0.8154.59"}]}"#.utf8)
    let chromeLegacyRel = try Parser.read(
        chromeLegacy, probe: Probe("chrome", Catalog.chrome), app: chromeApp, policy: Policy())
    #expect(chromeLegacyRel.version == "159.0.8154.59")

    // Homebrew cask JSON version parser extracts version cleanly
    let caskJSON = Data(#"{"casks":[{"token":"dbx","version":"0.6.81","installed":"0.6.77"}]}"#.utf8)
    #expect(Installer.caskVersion(fromJSON: caskJSON) == "0.6.81")

    // Universal Purchase Mac App Store lookup (kind: "software" + MacDesktop-MacDesktop)
    let keynoteStore = Data(
        """
        {"resultCount":1,"results":[{
          "bundleId":"com.apple.Keynote","kind":"software","version":"16.0","trackId":361285480,
          "minimumOsVersion":"26.0","currentVersionReleaseDate":"2026-11-18T17:01:14Z",
          "trackViewUrl":"https://apps.apple.com/cn/app/keynote/id361285480",
          "supportedDevices":["MacDesktop-MacDesktop","iPhone17,1"]
        }]}
        """.utf8)
    let keynoteApp = App(
        name: "Keynote Creator Studio", bundle: "com.apple.Keynote",
        path: "/Applications/Keynote Creator Studio.app",
        version: "15.3", owner: .store)
    let keynoteRel = try Parser.read(
        keynoteStore, probe: Probe("store", "https://itunes.apple.com/lookup?bundleId=com.apple.Keynote"),
        app: keynoteApp, policy: Policy())
    #expect(keynoteRel.version == "16.0")
    #expect(keynoteRel.trackId == "361285480")

    // Antigravity probes omit deprecated auto-updater 404 endpoint
    var agyWithFeed = App(
        name: "Antigravity", bundle: "com.google.antigravity", path: "/Applications/Antigravity.app",
        version: "2.40.1", team: "EQHXZ8M8AV", owner: .vendor)
    agyWithFeed.feed = "https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/manifest/"
    let agyProbes = Catalog.probes(agyWithFeed, settings).1
    #expect(agyProbes.count == 1)
    #expect(agyProbes.first?.kind == "antigravity")

    // Concurrent range splitter partitions bytes contiguously without gaps or overlap
    let ranges = Installer.chunkRanges(total: 260_658_476, streams: 6)
    #expect(ranges.count == 6)
    #expect(ranges.first?.0 == 0)
    #expect(ranges.last?.1 == 260_658_475)
    var covered: Int64 = 0
    for i in ranges.indices {
        #expect(ranges[i].0 <= ranges[i].1)
        if i > 0 { #expect(ranges[i].0 == ranges[i - 1].1 + 1) }
        covered += ranges[i].1 - ranges[i].0 + 1
    }
    #expect(covered == 260_658_476)

    // syspolicy_check parser tolerates only unstapled inner-app ticket when DMG notarization already passed
    let notaryOnly = """
        Only one signature found in file:///tmp/Antigravity.app, skipping dual signature check
        App has failed one or more pre-distribution checks.
        ---------------------------------------------------------------
        Notary Ticket Missing
            File: Antigravity.app
            Severity: Fatal
            Full Error: A Notarization ticket is not stapled to this application.
        ---------------------------------------------------------------
        """
    #expect(Verification.syspolicyIssues(from: notaryOnly) == ["Notary Ticket Missing"])
    #expect(Verification.onlyUnstapledNotaryTicket(notaryOnly))

    let mixedError = """
        App has failed one or more pre-distribution checks.
        ---------------------------------------------------------------
        Notary Ticket Missing
            Severity: Fatal
        Hardened Runtime Missing
            Severity: Fatal
        ---------------------------------------------------------------
        """
    #expect(
        Verification.syspolicyIssues(from: mixedError) == ["Notary Ticket Missing", "Hardened Runtime Missing"])
    #expect(!Verification.onlyUnstapledNotaryTicket(mixedError))
    #expect(!Verification.onlyUnstapledNotaryTicket("unexpected error output"))
}

@Test func stagedBackupMatchingAndScanProgress() async throws {
    let baseApp = App(
        name: "Codex", bundle: Catalog.codex, path: "/Applications/Codex.app", version: "26.1212.21740",
        build: "41015", team: "2DC432GLL2", identity: "1/100", owner: .independent)
    let stagedOld = App(
        name: "Codex", bundle: Catalog.codex, path: "/Applications/Codex.app", version: "26.1212.32238",
        build: "41100", team: "2DC432GLL2", identity: "1/200", owner: .independent)
    let backup = Backup(
        id: UUID().uuidString, app: baseApp, replacement: stagedOld, when: Date(), bytes: 1024, state: "staged")

    // Exact match for independent verified package succeeds
    let matchingFinding = Finding(
        app: baseApp, status: .published, release: Release(version: "26.1212.32238", build: "41100"))
    #expect(backup.matchesStaged(matchingFinding))

    // Newer upstream release invalidates stale staged independent package
    let newerFinding = Finding(
        app: baseApp, status: .published, release: Release(version: "26.1212.41233", build: "41233"))
    #expect(!backup.matchesStaged(newerFinding))

    // Changed local identity invalidates staged package
    var movedApp = baseApp
    movedApp.identity = "1/999"
    #expect(!backup.matchesStaged(Finding(app: movedApp, status: .published, release: matchingFinding.release)))

    // Signed direct (vendor) allows staged version newer than installed even if web version differs slightly
    let vendorBase = App(
        name: "Antigravity", bundle: "com.google.antigravity", path: "/Applications/Antigravity.app",
        version: "2.40.1", team: "EQHXZ8M8AV", identity: "1/300", owner: .vendor)
    let vendorStaged = App(
        name: "Antigravity", bundle: "com.google.antigravity", path: "/Applications/Antigravity.app",
        version: "2.40.9", team: "EQHXZ8M8AV", identity: "1/301", owner: .vendor)
    let vendorBackup = Backup(
        id: UUID().uuidString, app: vendorBase, replacement: vendorStaged, when: Date(), bytes: 1024,
        state: "staged")
    let vendorFinding = Finding(app: vendorBase, status: .available, release: Release(version: "2.41.0"))
    #expect(vendorBackup.matchesStaged(vendorFinding))

    // Radar.run emits scanning and finalizing phases even on offline run
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var list = [ScanProgress.Phase]()
        func add(_ phase: ScanProgress.Phase) {
            lock.lock()
            list.append(phase)
            lock.unlock()
        }
        func snapshot() -> [ScanProgress.Phase] {
            lock.lock()
            defer { lock.unlock() }
            return list
        }
    }
    let phases = Collector()
    _ = try await Radar.run(home: h, online: false, only: "org.nonexistent.example") { update in
        phases.add(update.phase)
    }
    let recorded = phases.snapshot()
    #expect(recorded.first == .scanning)
    #expect(recorded.last == .finalizing)
}

@Test func finderDetritusVerificationAndTamperRejection() throws {
    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let app = h.file("DetritusFixture.app")
    try fixture(app, "1.0")

    // Tag bundle root and Contents directory with harmless com.apple.FinderInfo (like Finder / HFS+ DMG installs)
    var finderInfo = [UInt8](repeating: 0, count: 32)
    finderInfo[10] = 0xFF
    finderInfo[11] = 0xFF
    for path in [app.path, app.appendingPathComponent("Contents").path] {
        let rc = finderInfo.withUnsafeBytes { raw in
            setxattr(path, "com.apple.FinderInfo", raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW)
        }
        #expect(rc == 0)
    }

    // Strict verification without fallback rejects FinderInfo detritus
    #expect(throws: Problem.self) {
        try Verification.verifyCodeSignature(app, allowFinderDetritus: false)
    }

    // Fallback for already-installed origin passes deep cryptographic verification
    try Verification.verifyCodeSignature(app, allowFinderDetritus: true)

    // Stripping FinderInfo on staged bundle makes strict verification pass without touching signature
    Verification.stripFinderDetritus(app)
    try Verification.verifyCodeSignature(app, allowFinderDetritus: false)

    // Re-tagging FinderInfo AND tampering with Info.plist must still be rejected even with fallback enabled
    _ = finderInfo.withUnsafeBytes { raw in
        setxattr(app.path, "com.apple.FinderInfo", raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW)
    }
    try Data("tampered".utf8).write(to: app.appendingPathComponent("Contents/Info.plist"))
    #expect(throws: Problem.self) {
        try Verification.verifyCodeSignature(app, allowFinderDetritus: true)
    }
}

@Test func crossRebootDeviceShiftAndVaultClean() async throws {
    #expect(App.sameFileIdentity("16777234/10075733", "16777231/10075733"))
    #expect(App.sameFileIdentity("16777234/10075733", "3A8F1234-5678-9ABC-DEF0-123456789ABC/10075733"))
    #expect(
        App.sameFileIdentity(
            "3A8F1234-5678-9ABC-DEF0-123456789ABC/10075733",
            "3a8f1234-5678-9abc-def0-123456789abc/10075733"
        )
    )
    #expect(
        !App.sameFileIdentity(
            "3A8F1234-5678-9ABC-DEF0-123456789ABC/10075733",
            "99999999-5678-9ABC-DEF0-123456789ABC/10075733"
        )
    )
    #expect(!App.sameFileIdentity("16777234/100", "16777231/999"))
    #expect(!App.sameFileIdentity("", ""))

    let h = try temp()
    defer { try? FileManager.default.removeItem(at: h.root) }
    let targetURL = h.file("Example.app")
    let id = UUID().uuidString
    let orphanId = UUID().uuidString
    let stagedURL = h.file("vault/" + id + "/Example.app")
    let orphanDir = h.file("vault/" + orphanId)
    try FileManager.default.createDirectory(at: orphanDir, withIntermediateDirectories: true)
    try fixture(targetURL, "1.0")
    try fixture(stagedURL, "2.0")

    var app = try #require(Scanner.inspect(targetURL))
    var replacement = try #require(Scanner.inspect(stagedURL))
    let appIno = try #require(app.identity.split(separator: "/").last)
    let repIno = try #require(replacement.identity.split(separator: "/").last)
    // Simulate pre-reboot dynamic st_dev stored in radar.sqlite before reboot shifted st_dev / migrated to volume UUID
    app.identity = "16777234/\(appIno)"
    replacement.identity = "16777234/\(repIno)"

    let backup = Backup(id: id, app: app, replacement: replacement, when: Date(), bytes: 1024, state: "staged")
    let db = try Store(h)
    try db.put("vault", [backup])

    let postRebootTarget = try #require(Scanner.inspect(targetURL))
    let finding = Finding(app: postRebootTarget, status: .available, release: Release(version: "2.0"))
    #expect(backup.matchesStaged(finding))
    #expect(Exchange.state(backup, h) == "staged")

    try await Installer.clean(h, ids: [id])
    #expect(!FileManager.default.fileExists(atPath: stagedURL.path))
    #expect(!FileManager.default.fileExists(atPath: stagedURL.deletingLastPathComponent().path))
    #expect(!FileManager.default.fileExists(atPath: orphanDir.path))
    #expect(try await Installer.backups(h).isEmpty)

    // Genuine external bundle swap to a different inode must still be rejected by Installer.clean
    let id2 = UUID().uuidString
    let stagedURL2 = h.file("vault/" + id2 + "/Example.app")
    try fixture(stagedURL2, "2.1")
    var mismatchedRep = try #require(Scanner.inspect(stagedURL2))
    mismatchedRep.identity = "16777234/999999999"
    let tamperedBackup = Backup(
        id: id2, app: app, replacement: mismatchedRep, when: Date(), bytes: 1024, state: "staged")
    try db.put("vault", [tamperedBackup])
    await #expect(throws: Problem.self) {
        try await Installer.clean(h, ids: [id2])
    }
    #expect(FileManager.default.fileExists(atPath: stagedURL2.path))
}
