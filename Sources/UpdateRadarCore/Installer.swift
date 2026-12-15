import AppKit
import Foundation

package struct Backup: Codable, Sendable, Identifiable {
    package var id: String, app: App, replacement: App, when: Date, bytes: Int64, state: String
    func location(_ home: Home) -> URL {
        home.file("vault/" + id).appendingPathComponent(URL(fileURLWithPath: app.path).lastPathComponent)
    }
}
enum Exchange {
    static func swap(_ one: URL, _ two: URL) throws {
        let a = one.standardizedFileURL.path
        let b = two.standardizedFileURL.path
        guard a != b, renamex_np(a, b, UInt32(RENAME_SWAP)) == 0 else {
            throw Problem("Atomic exchange unavailable · \(errno)")
        }
    }
    static func commit(_ one: URL, _ two: URL, verify: () throws -> Void) throws {
        try swap(one, two)
        do { try verify() } catch {
            try swap(one, two)
            throw error
        }
    }
    static func state(_ journal: Backup, _ home: Home) -> String {
        let ids = [
            Scanner.inspect(URL(fileURLWithPath: journal.app.path))?.identity,
            Scanner.inspect(journal.location(home))?.identity,
        ]
        if ids == [journal.replacement.identity, journal.app.identity] { return "installed" }
        if ids == [journal.app.identity, journal.replacement.identity] {
            return journal.state == "restoring" ? "restored" : "staged"
        }
        return "review"
    }
}
private final class DownloadMonitor: NSObject, URLSessionDownloadDelegate {
    let progress: @Sendable (Double) -> Void
    let allowHTTPSRedirects: Bool
    init(_ progress: @escaping @Sendable (Double) -> Void, allowHTTPSRedirects: Bool = false) {
        self.progress = progress
        self.allowHTTPSRedirects = allowHTTPSRedirects
    }
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {}
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if allowHTTPSRedirects, let next = request.url, HTTP.permitted(next) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        if max(totalBytesExpectedToWrite, totalBytesWritten) > Verification.limit {
            downloadTask.cancel()
            return
        }
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }
}

package enum Installer {
    static var fm: FileManager { FileManager.default }
    package static func findExecutable(_ name: String) -> String? {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
            let path = dir + "/" + name
            if fm.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
    static func checkTarget(_ app: App, allowSignedDirect: Bool = false) throws -> URL {
        let url = URL(fileURLWithPath: app.path).standardizedFileURL
        let root = url.deletingLastPathComponent()
        let allowedOwners: [Owner] = allowSignedDirect ? [.independent, .vendor, .helper] : [.independent]
        guard Scanner.roots.contains(where: { $0.standardizedFileURL.path == root.path }),
            url.pathExtension == "app", url.resolvingSymlinksInPath().path == url.path,
            allowedOwners.contains(app.owner),
            !fm.fileExists(atPath: "/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordFound"),
            let current = Scanner.inspect(url, brew: Scanner.brewApps()), current.identity == app.identity,
            allowedOwners.contains(current.owner), current.version == app.version, current.build == app.build,
            !current.team.isEmpty, current.team == app.team, current.bundle == app.bundle,
            allowSignedDirect || Catalog.identities[app.bundle] == app.team,
            fm.isWritableFile(atPath: root.path)
        else { throw Problem("Target changed, managed or not writable") }
        return url
    }
    static func stopped(_ a: App) throws {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: a.bundle).isEmpty else {
            throw Problem("Quit the app first")
        }
    }
    static func fresh(_ f: Finding, _ home: Home, allowSignedDirect: Bool = false) async throws -> Release {
        let s = try home.settings()
        let p = s.policy(f.id)
        guard !p.locked, !p.paused, f.canStage || (allowSignedDirect && f.upgradeMethod == .signedDirect),
            let expected = f.release,
            let standard = Catalog.recipe(f.app, s), !standard.source.isEmpty
        else { throw Problem("Official channel only") }
        let check = await Radar.inspect(f.app, s, Client(home, s), home, nil)
        guard check.canStage || (allowSignedDirect && check.upgradeMethod == .signedDirect),
            let r = check.release, expected.key == r.key, r.url == expected.url,
            r.sha256 == expected.sha256,
            r.sha512 == expected.sha512, r.ed == expected.ed
        else { throw Problem("Release changed. Check again.") }
        return r
    }
    static func checkedPath(_ b: Backup, _ home: Home) throws -> URL {
        guard UUID(uuidString: b.id) != nil else { throw Problem("Invalid backup id") }
        let u = b.location(home)
        let v = home.file("vault")
        guard u.resolvingSymlinksInPath().path.hasPrefix(v.resolvingSymlinksInPath().path + "/"),
            u.resolvingSymlinksInPath().deletingLastPathComponent().lastPathComponent == b.id
        else { throw Problem("Unsafe backup path") }
        return u
    }
    static func read(_ db: Store) throws -> [Backup] { try db.get("vault", [Backup].self) ?? [] }
    static func save(_ b: Backup, _ db: Store) throws {
        var entries = try read(db)
        entries.removeAll { $0.id == b.id }
        entries.insert(b, at: 0)
        try db.put("vault", entries)
    }
    package static func backups(_ home: Home) async throws -> [Backup] {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let db = try Store(home)
        var entries = try read(db)
        for i in entries.indices where ["switching", "restoring"].contains(entries[i].state) {
            _ = try checkedPath(entries[i], home)
            entries[i].state = Exchange.state(entries[i], home)
            try save(entries[i], db)
        }
        return entries
    }
    package static func prepare(
        _ f: Finding, _ home: Home, allowSignedDirect: Bool = false,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> Backup {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let direct = allowSignedDirect && !f.canStage && f.upgradeMethod == .signedDirect
        _ = try checkTarget(f.app, allowSignedDirect: direct)
        let r = try await fresh(f, home, allowSignedDirect: direct)
        guard let u = URL(string: r.url), ["zip", "dmg"].contains(u.pathExtension.lowercased()), HTTP.permitted(u)
        else { throw Problem("Unsupported package format") }
        let db = try Store(home)
        let config = try home.settings()
        if let old = try read(db).first(where: {
            $0.app.path == f.id && $0.state == "staged" && $0.replacement.version == r.version
                && $0.app.identity == f.app.identity
        }),
            let path = try? checkedPath(old, home), Scanner.inspect(path)?.identity == old.replacement.identity
        {
            return old
        }
        let free =
            try home.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        let needed = max(Int64(1_500_000_000), (r.size > 0 ? r.size : 500_000_000) * 3)
        guard free > needed else {
            throw Problem("Not enough free space for staging")
        }
        let id = UUID().uuidString
        let directory = home.file("vault/" + id)
        try fm.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let work = directory.appendingPathComponent("work")
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        let archive = work.appendingPathComponent("package." + u.pathExtension.lowercased())
        let target = directory.appendingPathComponent(URL(fileURLWithPath: f.id).lastPathComponent)
        var keep = false
        defer {
            // Never recurse into a disk image which did not detach.
            if u.pathExtension.lowercased() != "dmg"
                || (try? fm.contentsOfDirectory(atPath: work.appendingPathComponent("contents").path).isEmpty)
                    == true
            {
                try? fm.removeItem(at: work)
                if !keep { try? fm.removeItem(at: directory) }
            }
        }
        let session = try HTTP.session(config, download: true)
        defer { session.invalidateAndCancel() }
        let (tmp, response) = try await session.download(
            for: URLRequest(url: u), delegate: DownloadMonitor(progress, allowHTTPSRedirects: direct))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let finalURL = http.url, direct ? HTTP.permitted(finalURL) : finalURL == u,
            let size = try tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Verification.limit,
            response.expectedContentLength < 0 || size == response.expectedContentLength
        else { throw Problem("Incomplete download") }
        try fm.moveItem(at: tmp, to: archive)
        try Task.checkCancellation()
        let hasDigest = !r.sha256.isEmpty || !r.sha512.isEmpty || !r.ed.isEmpty
        if !direct || hasDigest {
            try Verification.hash(Data(contentsOf: archive, options: .mappedIfSafe), r, f.app.publicKey)
        }
        try Verification.unpack(archive, work, target)
        try Task.checkCancellation()
        let allowedOwners: [Owner] = direct ? [.independent, .vendor, .helper] : [.independent]
        guard let candidate = Scanner.inspect(target),
            allowedOwners.contains(candidate.owner),
            direct
                ? (candidate.version.compared(to: f.app.version) == .orderedDescending)
                : (candidate.version == r.version && (r.build.isEmpty || candidate.build == r.build)),
            let info = Scanner.plist(target.appendingPathComponent("Contents/Info.plist")),
            let min = info["LSMinimumSystemVersion"] as? String,
            [.orderedAscending, .orderedSame].contains(min.compared(to: Host.os))
        else { throw Problem("Invalid release, helper or system requirement") }
        try Verification.identity(f.app, candidate)
        try Verification.verify(checkTarget(f.app, allowSignedDirect: direct), target)
        try Task.checkCancellation()
        let backup = Backup(
            id: id, app: f.app, replacement: candidate, when: Date(), bytes: try diskUsage(target), state: "staged")
        try save(backup, db)
        keep = true
        return backup
    }
    static func diskUsage(_ u: URL) throws -> Int64 {
        var size: Int64 = 0
        if let e = fm.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in e {
                size += Int64(try f.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            }
        }
        return size
    }
    package static func apply(_ id: String, _ home: Home, release: Finding? = nil, restore: Bool = false)
        async throws
    {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let db = try Store(home)
        guard var b = try read(db).first(where: { $0.id == id }), b.state == (restore ? "installed" : "staged")
        else { throw Problem("No verified backup") }
        let staged = try checkedPath(b, home)
        let expected = restore ? b.replacement : b.app
        var targetApp = expected
        targetApp.path = b.app.path
        let incoming = restore ? b.app : b.replacement
        let direct = targetApp.owner != .independent
        let target = try checkTarget(targetApp, allowSignedDirect: direct)
        if !restore {
            guard let release, release.app.identity == b.app.identity, release.id == b.app.path,
                let version = release.release,
                direct
                    ? (incoming.version.compared(to: b.app.version) == .orderedDescending)
                    : (version.version == incoming.version
                        && (version.build.isEmpty || version.build == incoming.build))
            else { throw Problem("Recheck target") }
            _ = try await fresh(release, home, allowSignedDirect: direct)
        }
        let allowedOwners: [Owner] = direct ? [.independent, .vendor, .helper] : [.independent]
        guard let verified = Scanner.inspect(staged), verified.identity == incoming.identity,
            verified.version == incoming.version,
            verified.build == incoming.build, allowedOwners.contains(verified.owner)
        else { throw Problem("Staged package changed") }
        try Verification.identity(targetApp, verified)
        try Verification.inspectTree(staged)
        try Verification.verify(target, staged)
        try stopped(targetApp)
        try Task.checkCancellation()
        b.state = restore ? "restoring" : "switching"
        b.bytes = try diskUsage(target)
        try save(b, db)
        _ = try checkTarget(targetApp, allowSignedDirect: direct)
        try stopped(targetApp)
        try Exchange.commit(target, staged) {
            guard Scanner.inspect(target)?.identity == incoming.identity,
                Scanner.inspect(staged)?.identity == targetApp.identity
            else { throw Problem("Post-install identity mismatch") }
            try Verification.run("/usr/bin/codesign", ["--verify", "--strict", "--deep", target.path])
        }
        b.state = restore ? "restored" : "installed"
        b.when = Date()
        try db.transaction {
            try save(b, db)
            try db.event(b.app, restore ? "restore" : "install", targetApp.version + " → " + incoming.version)
        }
    }
    package static func upgradePackageManager(
        _ f: Finding, _ home: Home, status: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let exe: String
        let args: [String]
        let summary: String
        switch f.upgradeMethod {
        case .homebrewCask(let cask):
            guard let brew = findExecutable("brew") else { throw Problem("Homebrew not found") }
            exe = brew
            args = ["upgrade", "--cask", cask]
            summary = "brew upgrade --cask " + cask
        case .homebrewFormula(let formula):
            guard let brew = findExecutable("brew") else { throw Problem("Homebrew not found") }
            exe = brew
            args = ["upgrade", formula]
            summary = "brew upgrade " + formula
        case .npmGlobal(let pkg):
            guard let npm = findExecutable("npm") else { throw Problem("npm not found") }
            exe = npm
            args = ["install", "-g", pkg + "@latest"]
            summary = "npm install -g " + pkg + "@latest"
        case .masCLI(let trackId):
            guard let mas = findExecutable("mas") else { throw Problem("mas CLI not found") }
            exe = mas
            args = ["upgrade", trackId]
            summary = "mas upgrade " + trackId
        default:
            throw Problem("Unsupported local package manager")
        }
        status(summary)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        proc.environment = env
        let pipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = pipe
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let collector = OutputCollector(status: status)
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    guard !chunk.isEmpty else { return }
                    collector.append(chunk)
                }
                proc.terminationHandler = { process in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    let tail = pipe.fileHandleForReading.readDataToEndOfFile()
                    if !tail.isEmpty { collector.append(tail) }
                    if process.terminationStatus == 0 {
                        cont.resume()
                    } else if process.terminationReason == .uncaughtSignal {
                        cont.resume(throwing: CancellationError())
                    } else {
                        let last = collector.lastLine()
                        cont.resume(
                            throwing: Problem(
                                last.isEmpty ? "\(summary) failed (\(process.terminationStatus))" : last))
                    }
                }
                do {
                    try proc.run()
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: error)
                }
            }
        } onCancel: {
            if proc.isRunning { proc.terminate() }
        }
        let db = try Store(home)
        let targetVersion = f.release?.version ?? ""
        try db.event(f.app, "install", f.app.version + (targetVersion.isEmpty ? "" : " → " + targetVersion))
    }
    package static func clean(_ home: Home, ids: Set<String>) async throws {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let db = try Store(home)
        var entries = try read(db)
        for b in entries where ids.contains(b.id) && ["installed", "restored", "staged"].contains(b.state) {
            let location = try checkedPath(b, home)
            guard Scanner.inspect(location)?.identity == (b.state == "installed" ? b.app : b.replacement).identity
            else { throw Problem("Backup changed") }
            try fm.removeItem(at: location)
            entries.removeAll { $0.id == b.id }
            try db.put("vault", entries)
        }
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let status: @Sendable (String) -> Void
    private var recent = ""

    init(status: @escaping @Sendable (String) -> Void) { self.status = status }

    func append(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        let lines = text.split(whereSeparator: \.isNewline).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard let latest = lines.last else { return }
        lock.lock()
        recent = String(latest.prefix(160))
        lock.unlock()
        status(String(latest.prefix(120)))
    }

    func lastLine() -> String {
        lock.lock()
        defer { lock.unlock() }
        return recent
    }
}
