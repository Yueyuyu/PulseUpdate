import CryptoKit
import Foundation
import Security

enum Verification {
    static let limit: Int64 = 4_000_000_000
    static let expanded: Int64 = 10_000_000_000
    private static func execute(_ command: String, _ arguments: [String], mergeOutput: Bool = false) throws -> (
        Int32, String
    ) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: command)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        if mergeOutput {
            task.standardOutput = pipe
            task.standardError = pipe
        } else {
            task.standardOutput = FileHandle.nullDevice
            task.standardError = pipe
        }
        let buf = LockedBuffer(limit: 32768)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { buf.append(chunk) }
        }
        try task.run()
        task.waitUntilExit()
        pipe.fileHandleForReading.readabilityHandler = nil
        let tail = pipe.fileHandleForReading.readDataToEndOfFile()
        if !tail.isEmpty { buf.append(tail) }
        return (task.terminationStatus, buf.text())
    }
    static func isFinderDetritusError(_ output: String) -> Bool {
        output.contains("resource fork, Finder information, or similar detritus not allowed")
    }
    private static func formatToolError(_ command: String, _ output: String) -> Problem {
        let tool = URL(fileURLWithPath: command).lastPathComponent
        let detail =
            output
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            .map { String($0.prefix(140)) } ?? ""
        return Problem(detail.isEmpty ? "\(tool) rejected the operation" : "\(tool) rejected: \(detail)")
    }
    static func run(_ command: String, _ arguments: [String]) throws {
        let (status, output) = try execute(command, arguments, mergeOutput: false)
        guard status == 0 else { throw formatToolError(command, output) }
    }
    static func stripFinderDetritus(_ root: URL) {
        let targets = ["com.apple.FinderInfo", "com.apple.ResourceFork"]
        func clean(_ path: String) {
            for attr in targets {
                guard getxattr(path, attr, nil, 0, 0, XATTR_NOFOLLOW) >= 0 else { continue }
                if removexattr(path, attr, XATTR_NOFOLLOW) != 0 && errno == EACCES {
                    var st = stat()
                    if lstat(path, &st) == 0 && (st.st_mode & S_IFMT) != S_IFLNK {
                        let orig = st.st_mode & 0o7777
                        if chmod(path, orig | S_IWUSR) == 0 {
                            _ = removexattr(path, attr, XATTR_NOFOLLOW)
                            _ = chmod(path, orig)
                        }
                    }
                }
            }
        }
        clean(root.path)
        if let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let u as URL in items {
                clean(u.path)
            }
        }
    }
    static func verifyCodeSignature(_ url: URL, allowFinderDetritus: Bool) throws {
        let (strictStatus, strictOutput) = try execute(
            "/usr/bin/codesign", ["--verify", "--deep", "--strict", url.path], mergeOutput: false)
        if strictStatus == 0 { return }
        if allowFinderDetritus && isFinderDetritusError(strictOutput) {
            try run("/usr/bin/codesign", ["--verify", "--deep", url.path])
            return
        }
        throw formatToolError("/usr/bin/codesign", strictOutput)
    }
    static func syspolicyIssues(from output: String) -> [String] {
        let separator = "---------------------------------------------------------------"
        let parts = output.components(separatedBy: separator)
        guard parts.count >= 2 else { return [] }
        var titles = [String]()
        for section in parts.dropFirst() {
            for rawLine in section.split(whereSeparator: \.isNewline) {
                let line = String(rawLine)
                guard !line.isEmpty, line.first != " ", line.first != "\t" else { continue }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { titles.append(trimmed) }
            }
        }
        return titles
    }
    static func onlyUnstapledNotaryTicket(_ output: String) -> Bool {
        let issues = syspolicyIssues(from: output)
        return !issues.isEmpty && issues.allSatisfy { $0 == "Notary Ticket Missing" }
    }
    static func hash(_ data: Data, _ r: Release, _ key: String) throws {
        guard data.count > 0, data.count <= limit, r.size == 0 || r.size == data.count else {
            throw Problem("Invalid package length")
        }
        guard !r.sha256.isEmpty || !r.sha512.isEmpty || !r.ed.isEmpty else { throw Problem("No digest") }
        if !r.sha256.isEmpty,
            SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() != r.sha256.lowercased()
        {
            throw Problem("SHA-256 mismatch")
        }
        if !r.sha512.isEmpty, Data(SHA512.hash(data: data)) != Data(base64Encoded: r.sha512) {
            throw Problem("SHA-512 mismatch")
        }
        if !r.ed.isEmpty {
            guard let raw = Data(base64Encoded: key), let signature = Data(base64Encoded: r.ed),
                let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
                pub.isValidSignature(signature, for: data)
            else { throw Problem("Ed25519 mismatch") }
        }
    }
    // Parse the bounded central directory before handing a ZIP to the system extractor.
    static func zipBudget(_ d: Data) throws {
        let invalid = Problem("Unsupported ZIP structure")
        func word(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
        func number(_ i: Int) -> Int { word(i) | word(i + 2) << 16 }
        guard d.count >= 22,
            let end = d.range(
                of: Data([80, 75, 5, 6]), options: .backwards, in: max(0, d.count - 65557)..<d.count)?.lowerBound,
            end + 22 <= d.count, end + 22 + word(end + 20) == d.count, number(end + 4) == 0,
            word(end + 8) == word(end + 10), word(end + 10) < 65535
        else { throw invalid }
        var offset = number(end + 16)
        var size = 0
        guard offset + number(end + 12) == end else { throw invalid }
        var paths = Set<String>()
        for _ in 0..<word(end + 10) {
            guard offset + 46 <= end, number(offset) == 0x0201_4b50, word(offset + 8) & 1 == 0 else {
                throw invalid
            }
            let n = word(offset + 28)
            let local = number(offset + 42)
            let length = number(offset + 24)
            guard length < expanded, local + 30 + n <= end, number(local) == 0x0403_4b50, word(local + 26) == n,
                n > 0, n <= 2048, offset + 46 + n <= end
            else { throw invalid }
            let bytes = d[(offset + 46)..<(offset + 46 + n)]
            guard bytes.elementsEqual(d[(local + 30)..<(local + 30 + n)]),
                let path = String(data: bytes, encoding: .utf8),
                !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0"),
                !path.split(separator: "/").contains(".."),
                paths.insert(path).inserted
            else { throw Problem("Unsafe archive path") }
            size += length
            guard size <= expanded else { throw Problem("Expanded size limit exceeded") }
            offset += 46 + n + word(offset + 30) + word(offset + 32)
        }
        guard offset == end else { throw invalid }
    }
    static func inspectTree(_ root: URL) throws {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        var problem = false
        var count = 0
        var total = 0
        guard
            let items = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey],
                errorHandler: { _, _ in
                    problem = true
                    return false
                })
        else { throw Problem("Cannot enumerate package") }
        for case let u as URL in items {
            count += 1
            let values = try u.resourceValues(forKeys: [
                .fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey,
            ])
            if values.isSymbolicLink == true {
                let literal = try FileManager.default.destinationOfSymbolicLink(atPath: u.path)
                guard !literal.hasPrefix("/"), u.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base),
                    FileManager.default.fileExists(atPath: u.path)
                else { throw Problem("External link in package") }
            } else if values.isRegularFile == true {
                total += values.fileSize ?? 0
            } else if values.isDirectory != true {
                throw Problem("Unexpected file type")
            }
            guard count <= 150000, total <= expanded else { throw Problem("Package limits exceeded") }
        }
        if problem { throw Problem("Incomplete package") }
    }
    static func unpack(_ archive: URL, _ work: URL, _ destination: URL) throws {
        let folder = work.appendingPathComponent("contents")
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        let image = archive.pathExtension == "dmg"
        if image {
            try run(
                "/usr/bin/hdiutil",
                [
                    "attach", "-readonly", "-nobrowse", "-noautoopen", "-noverify", "-mountpoint", folder.path,
                    archive.path,
                ])
        } else {
            try zipBudget(Data(contentsOf: archive, options: .mappedIfSafe))
            try run(
                "/usr/bin/bsdtar",
                ["--no-same-owner", "--no-same-permissions", "-xkf", archive.path, "-C", folder.path])
        }
        defer { if image { try? run("/usr/bin/hdiutil", ["detach", folder.path]) } }
        let entries = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let apps = entries.filter { $0.pathExtension == "app" }
        guard apps.count == 1, let candidate = apps.first,
            try candidate.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw Problem("Expected exactly one application") }
        try inspectTree(candidate)
        if image {
            try run("/usr/bin/ditto", [candidate.path, destination.path])
        } else {
            try manager.moveItem(at: candidate, to: destination)
        }
        stripFinderDetritus(destination)
    }
    static func identity(_ a: App, _ b: App) throws {
        guard !a.team.isEmpty, a.team == b.team, a.bundle == b.bundle,
            !a.identity.isEmpty, !b.identity.isEmpty, a.arch.contains(Host.arch), b.arch.contains(Host.arch)
        else { throw Problem("Signing identity or CPU mismatch") }
    }
    static func identityOfficial(_ a: App, _ b: App, restoring: Bool = false) throws {
        guard restoring || a.team.isEmpty, a.bundle == b.bundle,
            !a.identity.isEmpty, !b.identity.isEmpty,
            b.arch.contains(Host.arch) || (!a.arch.isEmpty && b.arch == a.arch)
        else { throw Problem("Bundle identifier or CPU mismatch") }
    }
    static func verifyOfficialBundle(_ url: URL) throws {
        let (status, output) = try execute(
            "/usr/bin/codesign", ["--verify", "--deep", "--strict", url.path], mergeOutput: false)
        if status == 0 { return }
        if output.contains("code object is not signed at all") { return }
        if isFinderDetritusError(output) {
            let (relaxed, relaxedOut) = try execute(
                "/usr/bin/codesign", ["--verify", "--deep", url.path], mergeOutput: false)
            if relaxed == 0 || relaxedOut.contains("code object is not signed at all") { return }
        }
        throw formatToolError("/usr/bin/codesign", output)
    }
    static func verify(_ origin: URL, _ destination: URL, allowDestinationDetritus: Bool = false) throws {
        var old: SecStaticCode?
        var new: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(origin as CFURL, [], &old) == 0, let old,
            SecStaticCodeCreateWithPath(destination as CFURL, [], &new) == 0, let new,
            SecCodeCopyDesignatedRequirement(old, [], &requirement) == 0, let requirement,
            SecStaticCodeCheckValidity(new, [], requirement) == 0
        else { throw Problem("Designated requirement mismatch") }
        try verifyCodeSignature(origin, allowFinderDetritus: true)
        try verifyCodeSignature(destination, allowFinderDetritus: allowDestinationDetritus)
        let (notaryStatus, notaryOutput) = try execute(
            "/usr/bin/codesign",
            [
                "--verify", "--strict", "--test-requirement", "=anchor apple generic and notarized",
                destination.path,
            ],
            mergeOutput: false)
        if notaryStatus != 0 {
            if allowDestinationDetritus && isFinderDetritusError(notaryOutput) {
                try run(
                    "/usr/bin/codesign",
                    ["--verify", "--test-requirement", "=anchor apple generic and notarized", destination.path])
            } else {
                throw formatToolError("/usr/bin/codesign", notaryOutput)
            }
        }
        try run("/usr/sbin/spctl", ["--assess", "--type", "execute", destination.path])
        let (policyStatus, policyOutput) = try execute(
            "/usr/bin/syspolicy_check", ["distribution", destination.path], mergeOutput: true)
        if policyStatus != 0 && !onlyUnstapledNotaryTicket(policyOutput) {
            let issues = syspolicyIssues(from: policyOutput).filter { $0 != "Notary Ticket Missing" }
            let detail = issues.first ?? "distribution check failed (\(policyStatus))"
            throw Problem("syspolicy_check rejected: \(detail)")
        }
    }
}

private final class LockedBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var data = Data()
    init(limit: Int) { self.limit = limit }
    func append(_ chunk: Data) {
        lock.lock()
        if data.count < limit {
            data.append(chunk.prefix(limit - data.count))
        }
        lock.unlock()
    }
    func text() -> String {
        lock.lock()
        let raw = data
        lock.unlock()
        return String(decoding: raw, as: UTF8.self)
    }
}
