import Foundation

package struct ScanProgress: Sendable {
    package enum Phase: String, Sendable {
        case scanning
        case checking
        case finalizing
    }
    package var phase: Phase
    package var completed: Int
    package var total: Int
    package var currentApp: String
    package init(phase: Phase, completed: Int = 0, total: Int = 0, currentApp: String = "") {
        self.phase = phase
        self.completed = completed
        self.total = total
        self.currentApp = currentApp
    }
}

package enum Radar {
    static let parserRevision = 9

    static func hydrateFromHTTPCache(
        _ finding: Finding, _ settings: Settings, _ db: Store, _ extra: Recipe?
    ) -> Finding {
        let p = settings.policy(finding.id)
        let (_, probes) = Catalog.probes(finding.app, settings, extra: extra)
        let activeHosts = Set(probes.compactMap { URL(string: $0.url)?.host })
        var base = finding
        if !activeHosts.isEmpty && base.sources.contains(where: { !activeHosts.contains($0.host) }) {
            base.sources.removeAll { !activeHosts.contains($0.host) }
        }
        let scope = appVersion + "|" + settings.region + "|" + String(p.prerelease)
        for probe in probes {
            guard let cache = try? db.get(Client.key(probe, scope), Cache.self),
                let body = cache.body,
                let parsed = try? Parser.read(body, probe: probe, app: base.app, policy: p)
            else { continue }
            var updated = base
            if updated.release == nil {
                updated.release = parsed
                updated.status = classify(updated.app, parsed, policy: p, source: probe.kind)
                if probe.kind == "store", let u = URL(string: parsed.url), HTTP.permitted(u) {
                    updated.page = parsed.url
                }
                let host = URL(string: probe.url)?.host ?? "?"
                updated.sources = [
                    Evidence(origin: probe.kind, host: host, code: "200", version: parsed.version, lastOK: cache.ok)
                ]
                return updated
            }
            if updated.release?.version == parsed.version || updated.release?.key == parsed.key {
                var merged = updated.release ?? parsed
                if merged.url.isEmpty && !parsed.url.isEmpty { merged.url = parsed.url }
                if merged.sha256.isEmpty && !parsed.sha256.isEmpty { merged.sha256 = parsed.sha256 }
                if merged.date.isEmpty && !parsed.date.isEmpty { merged.date = parsed.date }
                if merged.size == 0 && parsed.size > 0 { merged.size = parsed.size }
                if merged.trackId.isEmpty && !parsed.trackId.isEmpty { merged.trackId = parsed.trackId }
                updated.release = merged
                return updated
            }
        }
        return base
    }

    static func classify(_ app: App, _ r: Release, policy: Policy, source: String) -> Status {
        if !r.compatible
            || (!r.minOS.isEmpty && ![.orderedSame, .orderedAscending].contains(r.minOS.compared(to: Host.os)))
        {
            return .incompatible
        }
        if !policy.prerelease && r.version.contains("-") { return .unavailable }
        if policy.locked || policy.skip == r.key { return .held }
        if !app.installed { return .published }
        if app.bundle == "tool:agy" && app.version.isEmpty { return .unknown }
        if source == "lark" && (Int(app.version.split(separator: ".").first ?? "") ?? 0) > 100 { return .unknown }
        let build =
            (source == "sparkle_appcast" || (source == "meeting" && app.version == r.version)) && !r.build.isEmpty
        let rel = build ? r.build.compared(to: app.build) : r.version.compared(to: app.version)
        switch rel {
        case .orderedDescending:
            if build && r.version.compared(to: app.version) == .orderedAscending { return .conflict }
            return r.phased || app.bundle == Catalog.codex ? .published : .available
        case .orderedSame: return .current
        case .orderedAscending: return .newerLocal
        default: return .unknown
        }
    }
    static func inspect(_ a: App, _ s: Settings, _ client: Client, _ home: Home, _ extra: Recipe?) async -> Finding
    {
        let p = s.policy(a.id)
        let (page, probes) = Catalog.probes(a, s, extra: extra)
        var result = Finding(app: a, page: page, checked: Date())
        if s.ignored(a) {
            result.status = .paused
            return result
        }
        if probes.isEmpty {
            result.status = .unavailable
            let hasOptionalFeed =
                Catalog.builtins[a.bundle] == nil && extra == nil && a.owner != .store && a.owner != .managed
                && (!a.feed.isEmpty || !a.sparkle.isEmpty || !a.github.isEmpty)
            result.reason = hasOptionalFeed ? "opt-in" : (page.isEmpty ? "unknown" : "manual")
            return result
        }
        var releases = [(Release, String)]()
        let scope = appVersion + "|" + s.region + "|" + String(p.prerelease)
        for probe in probes {
            let host = URL(string: probe.url)?.host ?? "?"
            var evidence = Evidence(origin: probe.kind, host: host, code: "")
            do {
                let (data, code) = try await client.load(probe, scope: scope)
                evidence.code = code
                let r = try Parser.read(data, probe: probe, app: a, policy: p)
                if probe.kind == "store", let u = URL(string: r.url), HTTP.permitted(u) { result.page = r.url }
                releases.append((r, probe.kind))
                evidence.version = r.version
                evidence.lastOK = Date()
                try Store(home).put("ok:" + digest(probe.url), Date())
            } catch {
                evidence.detail =
                    (error as? Problem)?.description ?? "Network or parse error \((error as NSError).code)"
                evidence.lastOK = try? Store(home).get("ok:" + digest(probe.url), Date.self)
            }
            result.sources.append(evidence)
        }
        if let (release, kind) = releases.first {
            result.release = release
            result.status = classify(a, release, policy: p, source: kind)
            if releases.contains(where: { $0.0.key != release.key }) { result.status = .conflict }
            if extra != nil { result.reason = "custom" }
        } else {
            result.status = .failed
        }
        return result
    }

    package static func run(
        home: Home, online: Bool = false, due: Bool = false, only: String? = nil, verify: Bool = false,
        early: Bool = false, progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> [Finding] {
        let lock = try home.lock("scan")
        defer { lock.unlock() }
        progress?(ScanProgress(phase: .scanning))
        var settings = try home.settings()
        let db = try Store(home)
        let ext = try Rules.load(home, settings)
        var apps = Scanner.scan(settings)
        if verify {
            apps = Set(Catalog.builtins.keys).union(ext.keys).sorted().map { key in
                apps.first { $0.bundle == key } ?? Catalog.watch(key)
            }
        }
        if let only { apps = apps.filter { $0.bundle == only || $0.id == only || $0.name == only } }
        if early || verify {
            for a in apps where a.bundle == Catalog.codex {
                settings.policies[a.id, default: Policy()].early = true
            }
        }
        if !verify { try db.transaction { for a in apps where a.installed { try db.observe(a) } } }
        let client = Client(home, settings)
        var output = [Finding]()
        var pending = [App]()
        let old = try db.get("results", [Finding].self) ?? []
        let storedRevision = (try? db.get("parserRevision", Int.self)) ?? 1
        let needsMigration = storedRevision < parserRevision
        let previous = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var pendingOnlineMigration = false
        for a in apps {
            let policy = settings.policy(a.id)
            var cached = previous[a.id]
            let sameIdentity =
                (cached?.app.identity.isEmpty == true && a.identity.isEmpty)
                || App.sameFileIdentity(cached?.app.identity ?? "", a.identity)
            if cached?.app.bundle != a.bundle || cached?.app.version != a.version || cached?.app.build != a.build
                || !sameIdentity || cached?.app.owner != a.owner
            {
                cached = nil
            }
            if let prior = cached {
                let disabledOptionalFeed =
                    Catalog.builtins[prior.app.bundle] == nil && ext[prior.app.bundle] == nil
                    && prior.app.owner != .store && !policy.early && prior.release != nil
                if prior.status == .paused && !settings.ignored(a) || disabledOptionalFeed {
                    cached = nil
                }
                if let r = prior.release, let origin = prior.sources.first(where: { !$0.version.isEmpty })?.origin,
                    ![.conflict, .withdrawn, .failed].contains(prior.status)
                {
                    cached?.status = classify(a, r, policy: policy, source: origin)
                }
            }
            if needsMigration, let prior = cached {
                var migrated = prior
                migrated.app = a
                cached = hydrateFromHTTPCache(migrated, settings, db, ext[a.bundle])
            }
            let elapsed = Date().timeIntervalSince(cached?.checked ?? .distantPast)
            let missingDirectURL =
                needsMigration && (cached?.release?.url.isEmpty == true || cached?.release?.sha256.isEmpty == true)
                && [.available, .published].contains(cached?.status)
                && [.independent, .vendor, .helper, .unknown].contains(a.owner)
            var feedChanged = false
            if needsMigration && cached != nil {
                let (_, probes) = Catalog.probes(a, settings, extra: ext[a.bundle])
                let scope = appVersion + "|" + settings.region + "|" + String(policy.prerelease)
                feedChanged =
                    cached?.status == .failed
                    || (cached?.status == .unavailable && !probes.isEmpty)
                    || (!probes.isEmpty
                        && probes.allSatisfy { (try? db.get(Client.key($0, scope), Cache.self)) == nil })
            }
            if !online && (missingDirectURL || feedChanged) {
                pendingOnlineMigration = true
            }
            let skippedByWatchlist = only == nil && !verify && settings.excludedByWatchlist(a)
            if online && !skippedByWatchlist
                && (!due || elapsed >= settings.interval(a) || missingDirectURL || feedChanged)
            {
                pending.append(a)
            } else {
                var finding = cached ?? Finding(app: a, page: Catalog.probes(a, settings, extra: ext[a.bundle]).0)
                finding.app = a
                if settings.ignored(a) { finding.status = .paused }
                output.append(finding)
            }
        }
        let snapshot = settings
        let pendingTotal = pending.count
        if online && pendingTotal > 0 {
            progress?(
                ScanProgress(
                    phase: .checking, completed: 0, total: pendingTotal, currentApp: pending.first?.name ?? ""))
        }
        var completed = 0
        await withTaskGroup(of: Finding.self) { group in
            for (i, a) in pending.enumerated() {
                if i >= 4, let f = await group.next() {
                    output.append(f)
                    completed += 1
                    progress?(
                        ScanProgress(
                            phase: .checking, completed: completed, total: pendingTotal, currentApp: f.app.name))
                }
                group.addTask { await inspect(a, snapshot, client, home, ext[a.bundle]) }
            }
            for await f in group {
                output.append(f)
                completed += 1
                progress?(
                    ScanProgress(
                        phase: .checking, completed: completed, total: pendingTotal, currentApp: f.app.name))
            }
        }
        try Task.checkCancellation()
        progress?(ScanProgress(phase: .finalizing, completed: pendingTotal, total: pendingTotal))
        output.sort { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
        if verify { return output }
        try db.transaction {
            for i in output.indices {
                var f = output[i]
                let before = previous[f.id]
                guard let r = f.release else { continue }
                if f.status == .withdrawn && before?.status == .withdrawn { continue }
                let key = "latest:" + digest(f.id)
                let last = try db.get(key, Finding.self)
                if last?.release?.key == r.key {
                    f.firstSeen = last?.firstSeen ?? Date()
                } else {
                    f.firstSeen = Date()
                    if [.available, .published].contains(f.status) { try db.event(f.app, "found", r.key) }
                    if !needsMigration,
                        let old = last?.release, old.version.compared(to: r.version) == .orderedDescending,
                        last?.sources.first?.host == f.sources.first?.host && !old.version.contains("-")
                    {
                        f.status = .withdrawn
                        if before?.status != .withdrawn || before?.release?.key != r.key {
                            try db.event(f.app, "withdrawn", old.version + " → " + r.version)
                        }
                    }
                }
                if let from = before?.sources.first(where: { !$0.version.isEmpty })?.host,
                    let to = f.sources.first(where: { !$0.version.isEmpty })?.host, from != to
                {
                    try db.event(f.app, "source", from + " → " + to)
                }
                if f.status != .withdrawn { try db.put(key, f) }
                output[i] = f
            }
            let ids = Set(output.map(\.id))
            let retained = only == nil ? [] : old.filter { !ids.contains($0.id) }
            try db.put("results", output + retained)
            if needsMigration && only == nil && (online || !pendingOnlineMigration) {
                try db.put("parserRevision", parserRevision)
            }
        }
        return output
    }
    package static func history(_ home: Home) async throws -> [Event] { try Store(home).history() }
    package static func saveNote(_ home: Home, _ app: App, _ text: String) async throws {
        try Store(home).event(app, "issue", String(text.prefix(500)))
    }
}
