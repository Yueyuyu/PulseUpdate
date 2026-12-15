import Foundation

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
struct Cache: Codable, Sendable {
    var body: Data?, etag: String?, modified: String?, ok: Date?, next: Date?, failures = 0
}
package enum HTTP {
    static func permitted(_ u: URL) -> Bool {
        guard u.scheme == "https", u.port == nil, u.user == nil, u.password == nil, let h = u.host?.lowercased(),
            h.capture(#"^([a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,30})$"#) != nil,
            ![".local", ".localhost", ".internal", ".invalid"].contains(where: { h.hasSuffix($0) })
        else { return false }
        return true
    }
    static func configuration(_ s: Settings, download: Bool = false) throws -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = download ? 60 : 12
        c.timeoutIntervalForResource = download ? 1800 : 25
        c.allowsExpensiveNetworkAccess = !download || !s.expensive
        c.allowsConstrainedNetworkAccess = !download || !s.expensive
        c.httpAdditionalHeaders = ["User-Agent": "PulseUpdate/" + appVersion]
        if s.proxy == "direct" {
            c.connectionProxyDictionary = [
                "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0, "ProxyAutoConfigEnable": 0,
            ]
        }
        if s.proxy == "custom" {
            guard s.proxyHost.capture(#"^([a-zA-Z0-9.-]+)$"#) != nil else { throw Problem("Invalid proxy") }
            c.connectionProxyDictionary = ["HTTPSEnable": 1, "HTTPSProxy": s.proxyHost, "HTTPSPort": s.proxyPort]
        }
        return c
    }
    static func session(_ s: Settings, download: Bool = false) throws -> URLSession {
        URLSession(
            configuration: try configuration(s, download: download), delegate: NoRedirect(), delegateQueue: nil)
    }
    static func request(_ req: URLRequest, _ settings: Settings, limit: Int = 4_000_000, loopback: Bool = false)
        async throws -> (Data, HTTPURLResponse)
    {
        guard let url = req.url, permitted(url) || (loopback && Integrations.local(url)) else {
            throw Problem("Host blocked")
        }
        var config = settings
        if loopback { config.proxy = "direct" }
        let session = try session(config)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: req)
        guard let h = response as? HTTPURLResponse, h.expectedContentLength <= limit else {
            throw Problem("Response too large")
        }
        var data = Data()
        for try await b in bytes {
            if data.count >= limit { throw Problem("Response too large") }
            data.append(b)
        }
        return (data, h)
    }
    static func retry(_ value: String?, _ failures: Int, now: Date) -> Date {
        var secs = min(6 * 3600, 60 * pow(2.0, Double(min(9, failures))))
        if let value {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
            secs = max(secs, Double(value) ?? f.date(from: value)?.timeIntervalSince(now) ?? 0)
        }
        return now.addingTimeInterval(secs)
    }
}
actor Client {
    let home: Home, settings: Settings
    var slots = [String: Date]()
    init(_ home: Home, _ settings: Settings) {
        self.home = home
        self.settings = settings
    }
    func load(_ probe: Probe, scope: String) async throws -> (Data, String) {
        guard let u = URL(string: probe.url), HTTP.permitted(u), let host = u.host else {
            throw Problem("Host blocked")
        }
        let key = Self.key(probe, scope)
        var cache = try Store(home).get(key, Cache.self) ?? Cache()
        if let next = cache.next, next > Date() { throw Problem("Backoff · " + next.formatted()) }
        let slot = max(Date(), slots[host] ?? .distantPast)
        slots[host] = slot.addingTimeInterval(1)
        if slot > Date() { try await Task.sleep(for: .seconds(max(0, slot.timeIntervalSinceNow))) }
        var req = URLRequest(url: u)
        if cache.body != nil {
            req.setValue(cache.etag, forHTTPHeaderField: "If-None-Match")
            req.setValue(cache.modified, forHTTPHeaderField: "If-Modified-Since")
        }
        var retryAfter: String?
        do {
            let (body, h) = try await HTTP.request(req, settings)
            let code = h.statusCode
            if code == 304, let previous = cache.body {
                cache.ok = Date()
                cache.failures = 0
                cache.next = nil
                try Store(home).put(key, cache)
                return (previous, "304")
            }
            if probe.kind == "redirect_header", (300...399).contains(code),
                let loc = h.value(forHTTPHeaderField: "Location"), let to = URL(string: loc), HTTP.permitted(to)
            {
                return (Data(to.lastPathComponent.utf8), String(code))
            }
            guard code == 200 else {
                retryAfter = h.value(forHTTPHeaderField: "Retry-After")
                throw Problem("HTTP \(code)")
            }
            cache = Cache(
                body: body, etag: h.value(forHTTPHeaderField: "ETag"),
                modified: h.value(forHTTPHeaderField: "Last-Modified"), ok: Date())
            try Store(home).put(key, cache)
            return (body, "200")
        } catch {
            if Task.isCancelled { throw CancellationError() }
            cache.next = HTTP.retry(retryAfter, cache.failures, now: Date())
            cache.failures += 1
            try Store(home).put(key, cache)
            throw error
        }
    }
    static func key(_ p: Probe, _ scope: String) -> String {
        "http:" + digest(p.url + "|" + p.kind + "|" + scope + "|" + Host.arch)
    }
}
