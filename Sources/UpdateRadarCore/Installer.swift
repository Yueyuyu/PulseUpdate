import AppKit
import CFNetwork
import CryptoKit
import Foundation

package struct Backup: Codable, Sendable, Identifiable {
    package var id: String, app: App, replacement: App, when: Date, bytes: Int64, state: String
    package init(id: String, app: App, replacement: App, when: Date, bytes: Int64, state: String) {
        self.id = id
        self.app = app
        self.replacement = replacement
        self.when = when
        self.bytes = bytes
        self.state = state
    }
    func location(_ home: Home) -> URL {
        home.file("vault/" + id).appendingPathComponent(URL(fileURLWithPath: app.path).lastPathComponent)
    }
    package func matchesStaged(_ f: Finding) -> Bool {
        guard state == "staged", app.path == f.id else { return false }
        if !app.identity.isEmpty, !f.app.identity.isEmpty, !App.sameFileIdentity(app.identity, f.app.identity) {
            return false
        }
        guard let r = f.release else { return true }
        let exact = replacement.version == r.version && (r.build.isEmpty || replacement.build == r.build)
        if exact { return true }
        let direct = f.app.owner != .independent
        return direct && replacement.version.compared(to: f.app.version) == .orderedDescending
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
        let targetId = Scanner.inspect(URL(fileURLWithPath: journal.app.path))?.identity ?? ""
        let stagedId = Scanner.inspect(journal.location(home))?.identity ?? ""
        if App.sameFileIdentity(targetId, journal.replacement.identity),
            App.sameFileIdentity(stagedId, journal.app.identity)
        {
            return "installed"
        }
        if App.sameFileIdentity(targetId, journal.app.identity),
            App.sameFileIdentity(stagedId, journal.replacement.identity)
        {
            return journal.state == "restoring" ? "restored" : "staged"
        }
        return "review"
    }
}
private func formatSpeed(_ bytesPerSecond: Double) -> String {
    guard bytesPerSecond.isFinite && bytesPerSecond > 0 else { return "" }
    if bytesPerSecond >= 1_048_576 {
        return String(format: "%.1f MB/s", bytesPerSecond / 1_048_576)
    }
    return String(format: "%.0f KB/s", max(1, bytesPerSecond / 1024))
}

private func writeAll(fd: Int32, data: Data, at offset: Int64) throws {
    try data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        var done = 0
        while done < raw.count {
            let n = Darwin.pwrite(fd, base.advanced(by: done), raw.count - done, off_t(offset + Int64(done)))
            if n < 0 {
                if errno == EINTR { continue }
                throw Problem("Disk write failed (\(errno))")
            }
            done += n
        }
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let allowHTTPSRedirects: Bool
    let redirectValidator: (@Sendable (URL) -> Bool)?
    init(allowHTTPSRedirects: Bool, redirectValidator: (@Sendable (URL) -> Bool)? = nil) {
        self.allowHTTPSRedirects = allowHTTPSRedirects
        self.redirectValidator = redirectValidator
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if allowHTTPSRedirects, let next = request.url, redirectValidator?(next) ?? HTTP.permitted(next) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}

private final class RangeProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let total: Int64
    private let startedAt = Date()
    private let progress: @Sendable (Double) -> Void
    private let status: @Sendable (String) -> Void
    private var chunkWritten: [Int64]
    private var lastReport = Date.distantPast
    private var lastFraction: Double = -1

    init(
        total: Int64,
        chunks: Int,
        progress: @escaping @Sendable (Double) -> Void,
        status: @escaping @Sendable (String) -> Void
    ) {
        self.total = total
        self.chunkWritten = Array(repeating: 0, count: chunks)
        self.progress = progress
        self.status = status
    }

    func resetChunk(_ index: Int) {
        lock.lock()
        if chunkWritten.indices.contains(index) { chunkWritten[index] = 0 }
        lock.unlock()
    }

    func update(chunk index: Int, written: Int64) {
        let now = Date()
        lock.lock()
        if chunkWritten.indices.contains(index) { chunkWritten[index] = written }
        let current = chunkWritten.reduce(0, +)
        let fraction = total > 0 ? min(1.0, Double(current) / Double(total)) : 0
        let shouldEmit =
            now.timeIntervalSince(lastReport) >= 0.12
            || lastFraction < 0 || fraction - lastFraction >= 0.01 || fraction >= 1.0
        if shouldEmit {
            lastReport = now
            lastFraction = fraction
        }
        lock.unlock()
        guard shouldEmit else { return }
        let elapsed = max(0.25, now.timeIntervalSince(startedAt))
        let speed = formatSpeed(Double(current) / elapsed)
        let writtenText = ByteCountFormatter.string(fromByteCount: current, countStyle: .file)
        let expectedText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
        progress(0.08 + fraction * 0.77)
        let suffix = speed.isEmpty ? "" : " · \(speed)"
        status("正在并发下载官方安装包 · \(writtenText) / \(expectedText)\(suffix)")
    }

    func totalWritten() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return chunkWritten.reduce(0, +)
    }
}

private final class RangeChunkWorker: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let chunkIndex: Int
    private let fd: Int32
    private let startOffset: Int64
    private let expectedLength: Int64
    private let allowHTTPSRedirects: Bool
    private let redirectValidator: (@Sendable (URL) -> Bool)?
    private let expectedURL: URL
    private let tracker: RangeProgressTracker
    private var continuation: CheckedContinuation<Void, Error>?
    private var activeTask: URLSessionDataTask?
    private var cancelled = false
    private var bytesWritten: Int64 = 0
    private var writeError: Error?

    init(
        chunkIndex: Int,
        fd: Int32,
        startOffset: Int64,
        expectedLength: Int64,
        allowHTTPSRedirects: Bool,
        redirectValidator: (@Sendable (URL) -> Bool)? = nil,
        expectedURL: URL,
        tracker: RangeProgressTracker
    ) {
        self.chunkIndex = chunkIndex
        self.fd = fd
        self.startOffset = startOffset
        self.expectedLength = expectedLength
        self.allowHTTPSRedirects = allowHTTPSRedirects
        self.redirectValidator = redirectValidator
        self.expectedURL = expectedURL
        self.tracker = tracker
    }

    func run(url: URL, configuration: URLSessionConfiguration) async throws {
        let copy = (configuration.copy() as? URLSessionConfiguration) ?? configuration
        let session = URLSession(configuration: copy, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url)
        req.setValue("bytes=\(startOffset)-\(startOffset + expectedLength - 1)", forHTTPHeaderField: "Range")
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.continuation = cont
                let task = session.dataTask(with: req)
                self.activeTask = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            lock.lock()
            cancelled = true
            let task = activeTask
            lock.unlock()
            task?.cancel()
            session.invalidateAndCancel()
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        activeTask = nil
        lock.unlock()
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if allowHTTPSRedirects, let next = request.url, redirectValidator?(next) ?? HTTP.permitted(next) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 206,
            let finalURL = http.url,
            allowHTTPSRedirects
                ? (redirectValidator?(finalURL) ?? HTTP.permitted(finalURL)) : finalURL == expectedURL
        else {
            lock.lock()
            writeError = Problem("Range response unsupported")
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        let currentOffset = startOffset + bytesWritten
        let nextTotal = bytesWritten + Int64(data.count)
        let alreadyFailed = writeError != nil
        lock.unlock()
        guard !alreadyFailed else {
            dataTask.cancel()
            return
        }
        guard nextTotal <= expectedLength else {
            lock.lock()
            writeError = Problem("Range chunk exceeded expected length")
            lock.unlock()
            dataTask.cancel()
            return
        }
        do {
            try writeAll(fd: fd, data: data, at: currentOffset)
            lock.lock()
            bytesWritten = nextTotal
            lock.unlock()
            tracker.update(chunk: chunkIndex, written: nextTotal)
        } catch {
            lock.lock()
            writeError = error
            lock.unlock()
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let err = writeError
        let wasCancelled = cancelled
        let written = bytesWritten
        lock.unlock()
        if wasCancelled {
            finish(.failure(CancellationError()))
            return
        }
        if let err {
            finish(.failure(err))
            return
        }
        if let error {
            finish(.failure(error))
            return
        }
        guard written == expectedLength else {
            finish(.failure(Problem("Incomplete range chunk")))
            return
        }
        finish(.success(()))
    }
}

private final class PackageDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let destination: URL
    private let allowHTTPSRedirects: Bool
    private let redirectValidator: (@Sendable (URL) -> Bool)?
    private let progress: @Sendable (Double) -> Void
    private let status: @Sendable (String) -> Void
    private var continuation: CheckedContinuation<URLResponse, Error>?
    private var activeTask: URLSessionDownloadTask?
    private var cancelled = false
    private var moved = false
    private var moveError: Error?
    private var lastFraction: Double = -1
    private var lastReport: Date = .distantPast
    private var startedAt: Date = Date()

    init(
        destination: URL,
        allowHTTPSRedirects: Bool,
        redirectValidator: (@Sendable (URL) -> Bool)? = nil,
        progress: @escaping @Sendable (Double) -> Void,
        status: @escaping @Sendable (String) -> Void
    ) {
        self.destination = destination
        self.allowHTTPSRedirects = allowHTTPSRedirects
        self.redirectValidator = redirectValidator
        self.progress = progress
        self.status = status
    }

    func download(url: URL, configuration: URLSessionConfiguration) async throws -> URLResponse {
        status("正在探测官方下载源…")
        if let (finalURL, headResponse, total) = await probeHead(url: url, configuration: configuration) {
            do {
                return try await downloadRanged(
                    finalURL: finalURL, headResponse: headResponse, total: total, configuration: configuration)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                try? FileManager.default.removeItem(at: destination)
                progress(0.08)
                status("正在切换单连接下载官方安装包…")
            }
        }
        return try await downloadSingle(url: url, configuration: configuration)
    }

    private func probeHead(url: URL, configuration: URLSessionConfiguration) async -> (URL, HTTPURLResponse, Int64)?
    {
        let copy = (configuration.copy() as? URLSessionConfiguration) ?? configuration
        copy.timeoutIntervalForRequest = 6
        copy.timeoutIntervalForResource = 8
        let guardDelegate = RedirectGuard(
            allowHTTPSRedirects: allowHTTPSRedirects, redirectValidator: redirectValidator)
        let session = URLSession(configuration: copy, delegate: guardDelegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: req),
            let http = response as? HTTPURLResponse,
            http.statusCode == 200,
            let finalURL = http.url,
            allowHTTPSRedirects ? (redirectValidator?(finalURL) ?? HTTP.permitted(finalURL)) : finalURL == url
        else { return nil }
        let acceptRanges = (http.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased()
        let total = http.expectedContentLength
        guard acceptRanges.contains("bytes"), total >= 16_000_000, total <= Verification.limit else { return nil }
        return (finalURL, http, total)
    }

    private func downloadRanged(
        finalURL: URL, headResponse: HTTPURLResponse, total: Int64, configuration: URLSessionConfiguration
    ) async throws -> URLResponse {
        let streams = total >= 48_000_000 ? 6 : 4
        let ranges = Installer.chunkRanges(total: total, streams: streams)
        guard !ranges.isEmpty else { throw Problem("Empty download range") }
        let fd = Darwin.open(destination.path, O_CREAT | O_RDWR | O_TRUNC, 0o600)
        guard fd >= 0 else { throw Problem("Cannot create download target") }
        defer { Darwin.close(fd) }
        guard Darwin.ftruncate(fd, off_t(total)) == 0 else { throw Problem("Cannot size download target") }
        let tracker = RangeProgressTracker(total: total, chunks: ranges.count, progress: progress, status: status)
        status("正在建立 \(ranges.count) 路并发下载连接…")
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, (start, end)) in ranges.enumerated() {
                let length = end - start + 1
                group.addTask {
                    var lastErr: Error?
                    for attempt in 0..<3 {
                        if attempt > 0 {
                            tracker.resetChunk(index)
                            try await Task.sleep(for: .milliseconds(attempt == 1 ? 400 : 1000))
                        }
                        let worker = RangeChunkWorker(
                            chunkIndex: index, fd: fd, startOffset: start, expectedLength: length,
                            allowHTTPSRedirects: self.allowHTTPSRedirects,
                            redirectValidator: self.redirectValidator,
                            expectedURL: finalURL, tracker: tracker)
                        do {
                            try await worker.run(url: finalURL, configuration: configuration)
                            return
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            if Task.isCancelled { throw CancellationError() }
                            lastErr = error
                        }
                    }
                    throw lastErr ?? Problem("Range chunk failed")
                }
            }
            try await group.waitForAll()
        }
        guard tracker.totalWritten() == total else { throw Problem("Incomplete ranged download") }
        return headResponse
    }

    private func resetSingleState() {
        lock.lock()
        startedAt = Date()
        lastFraction = -1
        lastReport = .distantPast
        moved = false
        moveError = nil
        lock.unlock()
    }

    private static func isRetryable(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        let retryableCodes: Set<Int> = [
            NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
            NSURLErrorNetworkConnectionLost, NSURLErrorDNSLookupFailed, NSURLErrorNotConnectedToInternet,
            NSURLErrorSecureConnectionFailed, NSURLErrorBadServerResponse,
        ]
        return retryableCodes.contains(ns.code)
    }

    private func downloadSingleAttempt(
        url: URL, resumeData: Data?, configuration: URLSessionConfiguration
    ) async throws -> URLResponse {
        resetSingleState()
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URLResponse, Error>) in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.continuation = cont
                let task =
                    if let resumeData, !resumeData.isEmpty {
                        session.downloadTask(withResumeData: resumeData)
                    } else {
                        session.downloadTask(with: URLRequest(url: url))
                    }
                self.activeTask = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            lock.lock()
            cancelled = true
            let task = activeTask
            lock.unlock()
            task?.cancel()
            session.invalidateAndCancel()
        }
    }

    private func downloadSingle(url: URL, configuration: URLSessionConfiguration) async throws -> URLResponse {
        var resumeData: Data?
        var lastError: Error?
        for attempt in 0..<3 {
            if attempt > 0 {
                status(
                    resumeData != nil
                        ? "网络波动，正在断点续传（第 \(attempt + 1) 次尝试）…"
                        : "网络波动，正在自动重试下载（第 \(attempt + 1) 次尝试）…")
                try await Task.sleep(for: .milliseconds(attempt == 1 ? 600 : 1500))
            } else {
                status("正在连接下载服务器…")
            }
            do {
                return try await downloadSingleAttempt(
                    url: url, resumeData: resumeData, configuration: configuration)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                lastError = error
                let ns = error as NSError
                resumeData = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                guard Self.isRetryable(error), attempt < 2 else { throw error }
            }
        }
        throw lastError ?? Problem("Incomplete download")
    }

    private func finish(_ result: Result<URLResponse, Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        activeTask = nil
        lock.unlock()
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if allowHTTPSRedirects, let next = request.url, redirectValidator?(next) ?? HTTP.permitted(next) {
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
        let now = Date()
        let fraction: Double =
            totalBytesExpectedToWrite > 0
            ? min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) : -1
        lock.lock()
        let start = startedAt
        let shouldEmit =
            now.timeIntervalSince(lastReport) >= 0.12
            || (fraction >= 0 && (lastFraction < 0 || fraction - lastFraction >= 0.01 || fraction >= 1.0))
        if shouldEmit {
            lastReport = now
            lastFraction = fraction
        }
        lock.unlock()
        guard shouldEmit else { return }
        let elapsed = max(0.25, now.timeIntervalSince(start))
        let speed = formatSpeed(Double(totalBytesWritten) / elapsed)
        let suffix = speed.isEmpty ? "" : " · \(speed)"
        let writtenText = ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file)
        if fraction >= 0 {
            let expectedText = ByteCountFormatter.string(
                fromByteCount: totalBytesExpectedToWrite, countStyle: .file)
            progress(0.08 + fraction * 0.77)
            status("正在下载官方安装包 · \(writtenText) / \(expectedText)\(suffix)")
        } else {
            progress(0.08)
            status("正在下载官方安装包 · 已下载 \(writtenText)\(suffix)")
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            lock.lock()
            moved = true
            lock.unlock()
        } catch {
            lock.lock()
            moveError = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                lock.lock()
                let wasCancelled = cancelled
                lock.unlock()
                finish(.failure(wasCancelled ? CancellationError() : Problem("Download exceeded size limit")))
            } else {
                finish(.failure(error))
            }
            return
        }
        lock.lock()
        let err = moveError
        let ok = moved
        lock.unlock()
        if let err {
            finish(.failure(err))
            return
        }
        guard ok, let response = task.response else {
            finish(.failure(Problem("Incomplete download")))
            return
        }
        finish(.success(response))
    }
}

package enum Installer {
    static var fm: FileManager { FileManager.default }
    static func chunkRanges(total: Int64, streams: Int) -> [(Int64, Int64)] {
        guard total > 0, streams > 0 else { return [] }
        let count = min(Int64(streams), total)
        let chunk = (total + count - 1) / count
        var out = [(Int64, Int64)]()
        var start: Int64 = 0
        while start < total {
            let end = min(total - 1, start + chunk - 1)
            out.append((start, end))
            start = end + 1
        }
        return out
    }
    package static func findExecutable(_ name: String) -> String? {
        let localBin = fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", localBin, "/usr/bin"] {
            let path = dir + "/" + name
            if fm.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
    enum DirectMode {
        case strict
        case signedDirect
        case officialDirect
    }
    static func checkTarget(_ app: App, mode: DirectMode = .strict, restoring: Bool = false) throws -> URL {
        let url = URL(fileURLWithPath: app.path).standardizedFileURL
        let root = url.deletingLastPathComponent()
        let allowedOwners: [Owner] =
            switch mode {
            case .strict: [.independent]
            case .signedDirect: [.independent, .vendor, .helper]
            case .officialDirect: restoring ? [.unknown, .independent, .vendor, .helper] : [.unknown]
            }
        guard Scanner.roots.contains(where: { $0.standardizedFileURL.path == root.path }),
            url.pathExtension == "app", url.resolvingSymlinksInPath().path == url.path,
            allowedOwners.contains(app.owner),
            !fm.fileExists(atPath: "/var/db/ConfigurationProfiles/Settings/.cloudConfigRecordFound"),
            let current = Scanner.inspect(url, brew: Scanner.brewApps()),
            App.sameFileIdentity(current.identity, app.identity),
            allowedOwners.contains(current.owner), current.version == app.version, current.build == app.build,
            current.bundle == app.bundle,
            fm.isWritableFile(atPath: root.path)
        else { throw Problem("Target changed, managed or not writable") }
        switch mode {
        case .strict:
            guard !current.team.isEmpty, current.team == app.team, Catalog.identities[app.bundle] == app.team else {
                throw Problem("Target changed, managed or not writable")
            }
        case .signedDirect:
            guard !current.team.isEmpty, current.team == app.team else {
                throw Problem("Target changed, managed or not writable")
            }
        case .officialDirect:
            guard app.bundle != Catalog.own, Catalog.builtins[app.bundle] != nil,
                restoring || (app.team.isEmpty && current.team.isEmpty)
            else { throw Problem("Target changed, managed or not writable") }
        }
        return url
    }
    static func stopped(_ a: App) throws {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: a.bundle).isEmpty else {
            throw Problem("Quit the app first")
        }
    }
    static func fresh(_ f: Finding, _ home: Home, mode: DirectMode = .strict) async throws -> Release {
        let s = try home.settings()
        let p = s.policy(f.id)
        func permitted(_ candidate: Finding) -> Bool {
            switch mode {
            case .strict: candidate.canStage
            case .signedDirect: candidate.upgradeMethod == .signedDirect
            case .officialDirect: candidate.upgradeMethod == .officialDirect
            }
        }
        guard !p.locked, !p.paused, permitted(f),
            let expected = f.release,
            let standard = Catalog.recipe(f.app, s), !standard.source.isEmpty
        else { throw Problem("Official channel only") }
        let check = await Radar.inspect(f.app, s, Client(home, s), home, nil)
        guard permitted(check),
            let r = check.release, expected.key == r.key, r.url == expected.url,
            r.sha256 == expected.sha256,
            r.sha512 == expected.sha512, r.ed == expected.ed
        else { throw Problem("Release changed. Check again.") }
        if mode == .officialDirect {
            guard let u = URL(string: r.url),
                Catalog.officialDownloadAllowed(url: u, sources: check.sources, recipe: standard)
            else { throw Problem("Unverified download origin blocked") }
        }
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
        _ f: Finding, _ home: Home, allowSignedDirect: Bool = false, allowOfficialDirect: Bool = false,
        progress: @escaping @Sendable (Double) -> Void = { _ in },
        status: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> Backup {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let mode: DirectMode =
            if f.canStage {
                .strict
            } else if allowSignedDirect && f.upgradeMethod == .signedDirect {
                .signedDirect
            } else if allowOfficialDirect && f.upgradeMethod == .officialDirect {
                .officialDirect
            } else {
                .strict
            }
        let direct = mode != .strict
        progress(0.02)
        status(mode == .officialDirect ? "正在核对本机应用与官方目录归属…" : "正在核对本机应用与签名状态…")
        _ = try checkTarget(f.app, mode: mode)
        progress(0.05)
        status("正在向官方发布页二次确认版本与下载链接…")
        let r = try await fresh(f, home, mode: mode)
        guard let u = URL(string: r.url), ["zip", "dmg"].contains(u.pathExtension.lowercased()), HTTP.permitted(u)
        else { throw Problem("Unsupported package format") }
        let officialRecipe = Catalog.builtins[f.app.bundle]
        let sources = f.sources
        let redirectValidator: (@Sendable (URL) -> Bool)? =
            mode == .officialDirect
            ? { @Sendable next in
                Catalog.officialRedirectAllowed(next, initial: u, sources: sources, recipe: officialRecipe)
            }
            : nil
        if mode == .officialDirect {
            guard Catalog.officialDownloadAllowed(url: u, sources: f.sources, recipe: officialRecipe) else {
                throw Problem("Unverified download origin blocked")
            }
        }
        let db = try Store(home)
        let config = try home.settings()
        if let old = try read(db).first(where: {
            $0.app.path == f.id && $0.state == "staged" && $0.replacement.version == r.version
                && (r.build.isEmpty || $0.replacement.build == r.build)
                && App.sameFileIdentity($0.app.identity, f.app.identity)
        }),
            let path = try? checkedPath(old, home),
            let inspected = Scanner.inspect(path),
            App.sameFileIdentity(inspected.identity, old.replacement.identity)
        {
            progress(1.0)
            status("已复用本地核验缓存")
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
        progress(0.08)
        status("正在连接官方下载源…")
        let dlConfig = try HTTP.configuration(config, download: true)
        let downloader = PackageDownloader(
            destination: archive, allowHTTPSRedirects: direct, redirectValidator: redirectValidator,
            progress: progress, status: status)
        let response = try await downloader.download(url: u, configuration: dlConfig)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let finalURL = http.url,
            direct ? (redirectValidator?(finalURL) ?? HTTP.permitted(finalURL)) : finalURL == u,
            let size = try archive.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size > 0, size <= Verification.limit,
            response.expectedContentLength <= 0 || size == response.expectedContentLength
        else { throw Problem("Incomplete download") }
        try Task.checkCancellation()
        let hasDigest = !r.sha256.isEmpty || !r.sha512.isEmpty || !r.ed.isEmpty
        if !direct || hasDigest {
            progress(0.88)
            status("正在校验官方安装包 SHA 摘要…")
            try Verification.hash(Data(contentsOf: archive, options: .mappedIfSafe), r, f.app.publicKey)
        }
        progress(0.91)
        status("正在解压并检查应用包结构…")
        try Verification.unpack(archive, work, target)
        try Task.checkCancellation()
        let allowedOwners: [Owner] =
            switch mode {
            case .strict: [.independent]
            case .signedDirect: [.independent, .vendor, .helper]
            case .officialDirect: [.unknown, .independent, .vendor, .helper]
            }
        guard let candidate = Scanner.inspect(target) else {
            throw Problem("安装包内未找到有效的应用包")
        }
        guard allowedOwners.contains(candidate.owner) else {
            throw Problem("该应用渠道不支持直装替换")
        }
        if direct {
            guard candidate.version.compared(to: f.app.version) == .orderedDescending else {
                throw Problem("官方下载包当前仍为 \(candidate.version)，尚未同步到 \(r.version)")
            }
        } else {
            guard candidate.version == r.version && (r.build.isEmpty || candidate.build == r.build) else {
                throw Problem("安装包版本（\(candidate.version)）与官方清单（\(r.version)）不一致")
            }
        }
        guard let info = Scanner.plist(target.appendingPathComponent("Contents/Info.plist")) else {
            throw Problem("安装包缺少有效 Info.plist")
        }
        if let min = info["LSMinimumSystemVersion"] as? String {
            guard [.orderedAscending, .orderedSame].contains(min.compared(to: Host.os)) else {
                throw Problem("新版本需要 macOS \(min) 或更高系统")
            }
        } else if mode != .officialDirect {
            throw Problem("安装包缺少最低系统版本声明")
        }
        progress(0.96)
        if mode == .officialDirect {
            status("正在核验 Bundle ID、架构与包完整性…")
            try Verification.identityOfficial(f.app, candidate)
            try Verification.verifyOfficialBundle(target)
            _ = try checkTarget(f.app, mode: mode)
        } else {
            status("正在核验 Apple 签名与公证…")
            try Verification.identity(f.app, candidate)
            try Verification.verify(checkTarget(f.app, mode: mode), target)
        }
        try Task.checkCancellation()
        let backup = Backup(
            id: id, app: f.app, replacement: candidate, when: Date(), bytes: try diskUsage(target), state: "staged")
        let supersededIds = Set(
            (try? read(db))?
                .filter { $0.id != id && $0.state == "staged" && $0.app.path == f.app.path }
                .map(\.id) ?? []
        )
        try save(backup, db)
        if !supersededIds.isEmpty {
            try? removeStagedEntries(supersededIds, home: home, db: db)
        }
        progress(1.0)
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
    package static func apply(
        _ id: String, _ home: Home, release: Finding? = nil, restore: Bool = false,
        progress: @escaping @Sendable (Double) -> Void = { _ in },
        status: @escaping @Sendable (String) -> Void = { _ in }
    )
        async throws
    {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        progress(0.08)
        status(restore ? "正在核对旧版备份与目标路径…" : "正在校验本机应用路径与权限…")
        let db = try Store(home)
        guard var b = try read(db).first(where: { $0.id == id }), b.state == (restore ? "installed" : "staged")
        else { throw Problem("No verified backup") }
        let staged = try checkedPath(b, home)
        let expected = restore ? b.replacement : b.app
        var targetApp = expected
        targetApp.path = b.app.path
        let incoming = restore ? b.app : b.replacement
        let isOfficial = b.app.owner == .unknown && b.app.team.isEmpty
        let mode: DirectMode =
            isOfficial ? .officialDirect : (targetApp.owner != .independent ? .signedDirect : .strict)
        let direct = mode != .strict
        let target = try checkTarget(targetApp, mode: mode, restoring: restore)
        if !restore {
            progress(0.20)
            status("正在向官方源复核安装包版本…")
            guard let release, App.sameFileIdentity(release.app.identity, b.app.identity), release.id == b.app.path,
                let version = release.release,
                direct
                    ? (incoming.version.compared(to: b.app.version) == .orderedDescending)
                    : (version.version == incoming.version
                        && (version.build.isEmpty || version.build == incoming.build))
            else { throw Problem("Recheck target") }
            _ = try await fresh(release, home, mode: mode)
        }
        progress(0.36)
        status("正在检查暂存应用包完整性…")
        let allowedOwners: [Owner] =
            switch mode {
            case .strict: [.independent]
            case .signedDirect: [.independent, .vendor, .helper]
            case .officialDirect: [.unknown, .independent, .vendor, .helper]
            }
        guard let verified = Scanner.inspect(staged), App.sameFileIdentity(verified.identity, incoming.identity),
            verified.version == incoming.version,
            verified.build == incoming.build, allowedOwners.contains(verified.owner)
        else { throw Problem("Staged package changed") }
        if mode == .officialDirect {
            try Verification.identityOfficial(targetApp, verified, restoring: restore)
            try Verification.inspectTree(staged)
            progress(0.54)
            status("正在核验应用包完整性…")
            try Verification.verifyOfficialBundle(staged)
        } else {
            try Verification.identity(targetApp, verified)
            try Verification.inspectTree(staged)
            progress(0.54)
            status("正在核验 Apple 签名与公证…")
            try Verification.verify(target, staged, allowDestinationDetritus: restore)
        }
        try stopped(targetApp)
        try Task.checkCancellation()
        progress(0.74)
        status("正在准备旧版回滚备份…")
        b.state = restore ? "restoring" : "switching"
        b.bytes = try diskUsage(target)
        try save(b, db)
        _ = try checkTarget(targetApp, mode: mode, restoring: restore)
        try stopped(targetApp)
        progress(0.86)
        status(restore ? "正在恢复旧版应用包并复核完整性…" : "正在原子替换应用包并复核完整性…")
        try Exchange.commit(target, staged) {
            guard let afterTarget = Scanner.inspect(target),
                let afterStaged = Scanner.inspect(staged),
                App.sameFileIdentity(afterTarget.identity, incoming.identity),
                App.sameFileIdentity(afterStaged.identity, targetApp.identity)
            else { throw Problem("Post-install identity mismatch") }
            if mode == .officialDirect {
                try Verification.verifyOfficialBundle(target)
            } else {
                try Verification.verifyCodeSignature(target, allowFinderDetritus: restore)
            }
        }
        progress(0.96)
        status("正在写入版本历史与备份记录…")
        b.state = restore ? "restored" : "installed"
        b.when = Date()
        try db.transaction {
            try save(b, db)
            try db.event(b.app, restore ? "restore" : "install", targetApp.version + " → " + incoming.version)
        }
        progress(1.0)
    }
    static func caskVersion(fromJSON data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let casks = obj["casks"] as? [[String: Any]],
            let raw = casks.first?["version"] as? String
        else { return nil }
        return raw.numericVersion ?? raw
    }

    package static func proxyEnvironment(for settings: Settings, systemProxy: [String: Any]? = nil) -> [String:
        String]
    {
        var vars = [String: String]()
        switch settings.proxy {
        case "direct":
            return vars
        case "custom":
            guard settings.proxyHost.capture(#"^([a-zA-Z0-9.-]+)$"#) != nil else { return vars }
            let endpoint = "http://\(settings.proxyHost):\(settings.proxyPort)"
            vars["http_proxy"] = endpoint
            vars["https_proxy"] = endpoint
            vars["HTTP_PROXY"] = endpoint
            vars["HTTPS_PROXY"] = endpoint
            vars["no_proxy"] = "localhost,127.0.0.1,::1"
            vars["NO_PROXY"] = "localhost,127.0.0.1,::1"
            return vars
        default:
            let dict =
                systemProxy
                ?? (CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any])
                ?? [:]
            if (dict["HTTPEnable"] as? NSNumber)?.intValue == 1,
                let host = dict["HTTPProxy"] as? String, !host.isEmpty,
                let port = (dict["HTTPPort"] as? NSNumber)?.intValue, port > 0
            {
                let endpoint = "http://\(host):\(port)"
                vars["http_proxy"] = endpoint
                vars["HTTP_PROXY"] = endpoint
            }
            if (dict["HTTPSEnable"] as? NSNumber)?.intValue == 1,
                let host = dict["HTTPSProxy"] as? String, !host.isEmpty,
                let port = (dict["HTTPSPort"] as? NSNumber)?.intValue, port > 0
            {
                let endpoint = "http://\(host):\(port)"
                vars["https_proxy"] = endpoint
                vars["HTTPS_PROXY"] = endpoint
            }
            if (dict["SOCKSEnable"] as? NSNumber)?.intValue == 1,
                let host = dict["SOCKSProxy"] as? String, !host.isEmpty,
                let port = (dict["SOCKSPort"] as? NSNumber)?.intValue, port > 0
            {
                let endpoint = "socks5h://\(host):\(port)"
                let hasHTTP = vars["http_proxy"] != nil
                let hasHTTPS = vars["https_proxy"] != nil
                if !hasHTTP && !hasHTTPS {
                    vars["all_proxy"] = endpoint
                    vars["ALL_PROXY"] = endpoint
                }
                if !hasHTTP {
                    vars["http_proxy"] = endpoint
                    vars["HTTP_PROXY"] = endpoint
                }
                if !hasHTTPS {
                    vars["https_proxy"] = endpoint
                    vars["HTTPS_PROXY"] = endpoint
                }
            }
            if let exceptions = dict["ExceptionsList"] as? [String], !exceptions.isEmpty {
                let cleaned = normalizeNoProxyEntries(exceptions)
                if !cleaned.isEmpty {
                    vars["no_proxy"] = cleaned
                    vars["NO_PROXY"] = cleaned
                }
            }
            return vars
        }
    }

    package static func normalizeNoProxyEntries(_ exceptions: [String]) -> String {
        var result = [String]()
        var seen = Set<String>()
        func appendUnique(_ item: String) {
            let key = item.lowercased()
            guard !item.isEmpty, seen.insert(key).inserted else { return }
            result.append(item)
        }
        for raw in exceptions {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed == "*" {
                appendUnique("*")
                continue
            }
            if trimmed == "127.*" {
                appendUnique("127.0.0.1")
                continue
            }
            if trimmed.hasPrefix("*.") {
                let suffix = String(trimmed.dropFirst())
                if !suffix.contains("*"), suffix.count > 1 {
                    appendUnique(suffix)
                }
                continue
            }
            if trimmed.hasPrefix("*") {
                let rest = String(trimmed.dropFirst())
                if !rest.isEmpty, !rest.contains("*") {
                    appendUnique(rest.hasPrefix(".") ? rest : "." + rest)
                }
                continue
            }
            if trimmed.contains("*") {
                continue
            }
            appendUnique(trimmed)
        }
        return result.joined(separator: ",")
    }

    package static func sanitizedCuaDriverVersion(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if text.hasPrefix("cua-driver-rs-v") {
            text.removeFirst("cua-driver-rs-v".count)
        } else if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        guard text.capture(#"^([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z._-]+)?)$"#) != nil else {
            return nil
        }
        return text
    }

    package static func parseSHA256Checksum(for filename: String, in manifest: String) -> String? {
        for rawLine in manifest.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") {
                name.removeFirst()
            }
            if name.hasPrefix("./") {
                name.removeFirst(2)
            }
            if name == filename, hash.capture(#"^([0-9a-f]{64})$"#) != nil {
                return hash
            }
        }
        return nil
    }

    package static func verifyCuaInstallerChecksum(
        script: Data, manifest: String, filename: String = "_install-rust.sh"
    ) throws {
        guard let expected = parseSHA256Checksum(for: filename, in: manifest) else {
            throw Problem("SHA-256 mismatch")
        }
        let actual = SHA256.hash(data: script).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else {
            throw Problem("SHA-256 mismatch")
        }
    }

    package static func shouldFallbackCuaDriverToGitHub(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        let text = error.localizedDescription.lowercased()
        let markers = [
            "cua.ai",
            "could not check for updates",
            "could not reach",
            "connection refused",
            "connection reset",
            "timed out",
            "dns",
            "tls",
            "failed to download",
        ]
        return markers.contains { text.contains($0) }
    }

    private static func isTrustedCuaGitHubAssetURL(_ url: URL) -> Bool {
        guard HTTP.permitted(url), let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    private static func fetchCuaGitHubReleaseAsset(
        _ urlString: String, settings: Settings, limit: Int
    ) async throws -> Data {
        guard let url = URL(string: urlString), isTrustedCuaGitHubAssetURL(url) else {
            throw Problem("Unverified download origin blocked")
        }
        let guardDelegate = RedirectGuard(allowHTTPSRedirects: true) { next in
            isTrustedCuaGitHubAssetURL(next)
        }
        let session = URLSession(
            configuration: try HTTP.configuration(settings, download: true),
            delegate: guardDelegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url))
        guard let http = response as? HTTPURLResponse,
            let finalURL = http.url,
            isTrustedCuaGitHubAssetURL(finalURL)
        else {
            throw Problem("Unverified download origin blocked")
        }
        guard http.statusCode == 200 else {
            throw Problem("HTTP \(http.statusCode)")
        }
        guard http.expectedContentLength <= Int64(limit) else {
            throw Problem("Response too large")
        }
        var data = Data()
        for try await b in bytes {
            if data.count >= limit { throw Problem("Response too large") }
            data.append(b)
        }
        return data
    }

    private static func installCuaDriverFromGitHubRelease(
        version: String, env: [String: String], settings: Settings,
        status: @escaping @Sendable (String) -> Void
    ) async throws {
        status("正在从官方 GitHub Release 核验并更新 cua-driver v\(version)…")
        let base = "https://github.com/trycua/cua/releases/download/cua-driver-rs-v\(version)"
        let sumsData = try await fetchCuaGitHubReleaseAsset(
            base + "/SHA256SUMS", settings: settings, limit: 262_144)
        guard let sumsText = String(data: sumsData, encoding: .utf8) else {
            throw Problem("SHA-256 mismatch")
        }
        let scriptData = try await fetchCuaGitHubReleaseAsset(
            base + "/_install-rust.sh", settings: settings, limit: 524_288)
        try verifyCuaInstallerChecksum(script: scriptData, manifest: sumsText)

        let tempDir = fm.temporaryDirectory.appendingPathComponent("pulseupdate-cua-" + UUID().uuidString)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: tempDir) }
        let scriptURL = tempDir.appendingPathComponent("_install-rust.sh")
        try scriptData.write(to: scriptURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        var fallbackEnv = env
        fallbackEnv["CUA_DRIVER_RS_VERSION"] = version
        fallbackEnv["CUA_DRIVER_NO_PERMISSIONS"] = "1"
        fallbackEnv["CUA_DRIVER_NO_MODIFY_PATH"] = "1"
        fallbackEnv["CUA_DRIVER_RS_NO_MODIFY_PATH"] = "1"
        try await runSubprocess(
            exe: "/bin/bash",
            args: [scriptURL.path, "--no-permissions", "--no-modify-path"],
            env: fallbackEnv,
            summary: "cua-driver GitHub Release installer (v\(version))",
            status: status
        )
    }

    private static func subprocessEnv(autoUpdate: Bool, settings: Settings = Settings()) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let localBin = fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(localBin):/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOMEBREW_NO_ASK"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_CURL_RETRIES"] = "3"
        if !autoUpdate {
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        } else {
            env.removeValue(forKey: "HOMEBREW_NO_AUTO_UPDATE")
        }
        for key in [
            "http_proxy", "https_proxy", "all_proxy", "no_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY",
            "NO_PROXY",
        ] {
            env.removeValue(forKey: key)
        }
        for (k, v) in proxyEnvironment(for: settings) {
            env[k] = v
        }
        return env
    }

    private static func runSubprocess(
        exe: String, args: [String], env: [String: String], summary: String,
        status: @escaping @Sendable (String) -> Void
    ) async throws {
        status(summary)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = args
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
    }

    private static func queryCaskVersion(brew: String, cask: String, settings: Settings) async -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: brew)
        proc.arguments = ["info", "--json=v2", "--cask", cask]
        proc.environment = subprocessEnv(autoUpdate: false, settings: settings)
        let pipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        let buffer = LockedData()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { buffer.append(chunk) }
        }
        let data: Data? = await withCheckedContinuation { cont in
            proc.terminationHandler = { process in
                pipe.fileHandleForReading.readabilityHandler = nil
                let tail = pipe.fileHandleForReading.readDataToEndOfFile()
                if !tail.isEmpty { buffer.append(tail) }
                cont.resume(returning: process.terminationStatus == 0 ? buffer.snapshot() : nil)
            }
            do {
                try proc.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                cont.resume(returning: nil)
            }
        }
        return data.flatMap { caskVersion(fromJSON: $0) }
    }

    package static func upgradePackageManager(
        _ f: Finding, _ home: Home, status: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let settings = (try? home.settings()) ?? Settings()
        var installedVersion = f.release?.version ?? ""
        switch f.upgradeMethod {
        case .homebrewCask(let cask):
            guard let brew = findExecutable("brew") else { throw Problem("Homebrew not found") }
            let appURL = URL(fileURLWithPath: f.app.path)
            try await runSubprocess(
                exe: brew, args: ["upgrade", "--cask", "--greedy", cask],
                env: subprocessEnv(autoUpdate: false, settings: settings),
                summary: "brew upgrade --cask --greedy " + cask, status: status)
            status("正在验证更新后的本机版本…")
            var after = Scanner.inspect(appURL, brew: Scanner.brewApps())
            func changed(_ app: App?) -> Bool {
                guard let app else { return false }
                return app.version != f.app.version || app.build != f.app.build
            }
            if !changed(after) {
                status("正在核对 Homebrew 最新配方版本…")
                var formulaVer = await queryCaskVersion(brew: brew, cask: cask, settings: settings)
                if formulaVer == nil || formulaVer?.compared(to: f.app.version) != .orderedDescending {
                    try await runSubprocess(
                        exe: brew, args: ["upgrade", "--cask", "--greedy", cask],
                        env: subprocessEnv(autoUpdate: true, settings: settings),
                        summary: "正在同步 Homebrew 配方并更新 " + cask, status: status)
                    after = Scanner.inspect(appURL, brew: Scanner.brewApps())
                    if !changed(after) {
                        formulaVer = await queryCaskVersion(brew: brew, cask: cask, settings: settings)
                    }
                }
                if !changed(after), let fv = formulaVer, fv.compared(to: f.app.version) == .orderedDescending {
                    try await runSubprocess(
                        exe: brew, args: ["reinstall", "--cask", cask],
                        env: subprocessEnv(autoUpdate: false, settings: settings),
                        summary: "brew reinstall --cask " + cask + " (\(fv))", status: status)
                    after = Scanner.inspect(appURL, brew: Scanner.brewApps())
                }
                if !changed(after) {
                    if let fv = formulaVer, fv.compared(to: f.app.version) != .orderedDescending {
                        throw Problem("Homebrew 配方当前为 \(fv)，暂未同步到 \(f.release?.version ?? "新版")")
                    }
                    throw Problem("更新后本机版本仍为 \(after?.version ?? f.app.version)，未检测到新版本安装")
                }
            }
            if let v = after?.version, !v.isEmpty { installedVersion = v }
        case .homebrewFormula(let formula):
            guard let brew = findExecutable("brew") else { throw Problem("Homebrew not found") }
            try await runSubprocess(
                exe: brew, args: ["upgrade", formula],
                env: subprocessEnv(autoUpdate: false, settings: settings),
                summary: "brew upgrade " + formula, status: status)
            func newestFormula() -> String? {
                Scanner.tools(settings)
                    .filter { $0.bundle == f.app.bundle }
                    .map(\.version)
                    .max { $0.compared(to: $1) == .orderedAscending }
            }
            var newest = newestFormula()
            if newest?.compared(to: f.app.version) != .orderedDescending {
                try await runSubprocess(
                    exe: brew, args: ["upgrade", formula],
                    env: subprocessEnv(autoUpdate: true, settings: settings),
                    summary: "正在同步 Homebrew 配方并更新 " + formula, status: status)
                newest = newestFormula()
            }
            guard let newest, newest.compared(to: f.app.version) == .orderedDescending else {
                throw Problem("Homebrew 配方暂未收录更新版本（本机仍为 \(f.app.version)）")
            }
            installedVersion = newest
        case .npmGlobal(let pkg):
            guard let npm = findExecutable("npm") else { throw Problem("npm not found") }
            try await runSubprocess(
                exe: npm, args: ["install", "-g", pkg + "@latest"],
                env: subprocessEnv(autoUpdate: false, settings: settings),
                summary: "npm install -g " + pkg + "@latest", status: status)
            let after = Scanner.tools(settings).first { $0.bundle == f.app.bundle }?.version
            guard let after, after != f.app.version else {
                throw Problem("npm 全局包版本未变化（仍为 \(f.app.version)）")
            }
            installedVersion = after
        case .selfUpdateCLI(let tool):
            let env = subprocessEnv(autoUpdate: false, settings: settings)
            switch tool {
            case "uv":
                let exe = fm.isExecutableFile(atPath: f.app.path) ? f.app.path : findExecutable("uv")
                guard let exe else { throw Problem("uv not found") }
                try await runSubprocess(
                    exe: exe, args: ["self", "update"], env: env, summary: "uv self update", status: status)
                if let after = Scanner.tools(settings).first(where: { $0.bundle == f.app.bundle })?.version,
                    !after.isEmpty
                {
                    installedVersion = after
                }
            case "cua-driver":
                guard let exe = findExecutable("cua-driver") else { throw Problem("cua-driver not found") }
                var cuaEnv = env
                cuaEnv["CUA_DRIVER_NO_PERMISSIONS"] = "1"
                cuaEnv["CUA_DRIVER_NO_MODIFY_PATH"] = "1"
                cuaEnv["CUA_DRIVER_RS_NO_MODIFY_PATH"] = "1"
                let targetVersion = sanitizedCuaDriverVersion(f.release?.version)
                var usedGitHubFallback = false
                do {
                    try await runSubprocess(
                        exe: exe, args: ["update", "--apply"], env: cuaEnv,
                        summary: "cua-driver update --apply", status: status)
                } catch {
                    guard let targetVersion, shouldFallbackCuaDriverToGitHub(error) else { throw error }
                    usedGitHubFallback = true
                    try await installCuaDriverFromGitHubRelease(
                        version: targetVersion, env: cuaEnv, settings: settings, status: status)
                }
                if !usedGitHubFallback,
                    let targetVersion,
                    let currentAfter = Scanner.inspect(URL(fileURLWithPath: f.app.path))?.version,
                    currentAfter.compared(to: f.app.version) != .orderedDescending,
                    targetVersion.compared(to: f.app.version) == .orderedDescending
                {
                    try await installCuaDriverFromGitHubRelease(
                        version: targetVersion, env: cuaEnv, settings: settings, status: status)
                }
                let updatedExe = findExecutable("cua-driver") ?? exe
                try? await runSubprocess(
                    exe: updatedExe, args: ["skills", "update"], env: cuaEnv,
                    summary: "cua-driver skills update", status: status)
                if let after = Scanner.inspect(URL(fileURLWithPath: f.app.path))?.version, !after.isEmpty {
                    guard after.compared(to: f.app.version) == .orderedDescending else {
                        throw Problem("更新后本机版本仍为 \(after)，未检测到新版本安装")
                    }
                    installedVersion = after
                }
            default:
                throw Problem("Unsupported self-update CLI")
            }
        case .masCLI(let trackId):
            guard let mas = findExecutable("mas") else { throw Problem("mas CLI not found") }
            try await runSubprocess(
                exe: mas, args: ["upgrade", trackId],
                env: subprocessEnv(autoUpdate: false, settings: settings),
                summary: "mas upgrade " + trackId, status: status)
        default:
            throw Problem("Unsupported local package manager")
        }
        let db = try Store(home)
        try db.event(f.app, "install", f.app.version + (installedVersion.isEmpty ? "" : " → " + installedVersion))
    }
    private static func removeStagedEntries(_ ids: Set<String>, home: Home, db: Store) throws {
        var entries = try read(db)
        let vaultRoot = home.file("vault").resolvingSymlinksInPath().path
        for b in entries where ids.contains(b.id) && b.state == "staged" {
            let location = try checkedPath(b, home)
            if fm.fileExists(atPath: location.path) {
                guard let actual = Scanner.inspect(location),
                    App.sameFileIdentity(actual.identity, b.replacement.identity),
                    actual.bundle == b.replacement.bundle
                else { continue }
                try? fm.removeItem(at: location)
            }
            let container = location.deletingLastPathComponent()
            if container.resolvingSymlinksInPath().deletingLastPathComponent().path == vaultRoot,
                (try? fm.contentsOfDirectory(atPath: container.path).isEmpty) == true
            {
                try? fm.removeItem(at: container)
            }
            entries.removeAll { $0.id == b.id }
        }
        try db.put("vault", entries)
    }

    package static func clean(_ home: Home, ids: Set<String>) async throws {
        let lock = try home.lock("installer")
        defer { lock.unlock() }
        let db = try Store(home)
        var entries = try read(db)
        let vaultRoot = home.file("vault").resolvingSymlinksInPath().path
        for b in entries where ids.contains(b.id) && ["installed", "restored", "staged"].contains(b.state) {
            let location = try checkedPath(b, home)
            let expected = b.state == "installed" ? b.app : b.replacement
            if fm.fileExists(atPath: location.path) {
                guard let actual = Scanner.inspect(location),
                    App.sameFileIdentity(actual.identity, expected.identity),
                    actual.bundle == expected.bundle
                else { throw Problem("Backup changed") }
                try fm.removeItem(at: location)
            }
            let container = location.deletingLastPathComponent()
            if container.resolvingSymlinksInPath().deletingLastPathComponent().path == vaultRoot,
                (try? fm.contentsOfDirectory(atPath: container.path).isEmpty) == true
            {
                try? fm.removeItem(at: container)
            }
            entries.removeAll { $0.id == b.id }
            try db.put("vault", entries)
        }
        let activeIds = Set(entries.map(\.id))
        if let children = try? fm.contentsOfDirectory(atPath: home.file("vault").path) {
            for name in children where UUID(uuidString: name) != nil && !activeIds.contains(name) {
                let dir = home.file("vault/" + name)
                if dir.resolvingSymlinksInPath().deletingLastPathComponent().path == vaultRoot,
                    (try? fm.contentsOfDirectory(atPath: dir.path).isEmpty) == true
                {
                    try? fm.removeItem(at: dir)
                }
            }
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

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ chunk: Data) {
        lock.lock()
        if data.count < 2_000_000 { data.append(chunk) }
        lock.unlock()
    }
    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
