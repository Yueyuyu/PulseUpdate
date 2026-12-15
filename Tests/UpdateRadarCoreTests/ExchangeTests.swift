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
