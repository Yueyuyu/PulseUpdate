import Foundation

package struct Problem: LocalizedError, CustomStringConvertible, Sendable {
    package let description: String
    package var errorDescription: String? { description }
    package init(_ text: String) { description = text }
}

extension String {
    package var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    package func capture(_ pattern: String, group: Int = 1) -> String? {
        guard let r = try? NSRegularExpression(pattern: pattern),
            let m = r.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
            m.numberOfRanges > group, let range = Range(m.range(at: group), in: self)
        else { return nil }
        return String(self[range])
    }
    package var numericVersion: String? {
        capture(#"^[vV]?([0-9]+(?:\.[0-9]+){0,7}(?:-[0-9a-zA-Z.-]+)?(?:\+[0-9a-zA-Z.-]+)?)$"#)
    }
    package func compared(to other: String) -> ComparisonResult? {
        guard let a = numericVersion, let b = other.numericVersion else { return nil }
        func parts(_ v: String) -> [String] {
            String(v.prefix { $0 != "+" }).components(separatedBy: "-")
        }
        let x = parts(a)
        let y = parts(b)
        func compare(_ p: String, _ q: String, pre: Bool) -> ComparisonResult {
            let l = p.components(separatedBy: ".")
            let r = q.components(separatedBy: ".")
            for i in 0..<max(l.count, r.count) {
                if pre && i >= min(l.count, r.count) {
                    return i >= l.count ? .orderedAscending : .orderedDescending
                }
                let m = i < l.count ? l[i] : "0"
                let n = i < r.count ? r[i] : "0"
                if m == n { continue }
                let u = UInt64(m)
                let v = UInt64(n)
                if let u, let v {
                    if u == v { continue }
                    return u < v ? .orderedAscending : .orderedDescending
                }
                if u != nil || v != nil { return u != nil ? .orderedAscending : .orderedDescending }
                return m.compare(n, options: .literal)
            }
            return .orderedSame
        }
        let rel = compare(x[0], y[0], pre: false)
        if rel != .orderedSame { return rel }
        if (x.count > 1) != (y.count > 1) { return x.count > 1 ? .orderedAscending : .orderedDescending }
        return compare(x.dropFirst().joined(separator: "-"), y.dropFirst().joined(separator: "-"), pre: true)
    }
}

package enum Owner: String, Codable, Sendable {
    case store, managed, helper, brew, vendor, unknown, independent, subscription, tool
}
package enum Status: String, Codable, Sendable {
    case unchecked, current, available, published, newerLocal, unavailable, failed, conflict, incompatible, paused,
        held, unknown, withdrawn
}
package struct App: Codable, Identifiable, Sendable {
    package var name: String, bundle: String, path: String, version: String
    package var build = "", team = "", arch = "", component = "", identity = "", publicKey = ""
    package var owner: Owner = .unknown
    package var feed = "", channel = "", github = "", sparkle = "", packageName = ""
    package var id: String { path.isEmpty ? "watch:" + bundle : path }
    package var installed: Bool { !path.isEmpty }

    package init(
        name: String, bundle: String, path: String, version: String, build: String = "", team: String = "",
        arch: String = "", component: String = "", identity: String = "", publicKey: String = "",
        owner: Owner = .unknown, feed: String = "", channel: String = "", github: String = "", sparkle: String = "",
        packageName: String = ""
    ) {
        self.name = name
        self.bundle = bundle
        self.path = path
        self.version = version
        self.build = build
        self.team = team
        self.arch = arch
        self.component = component
        self.identity = identity
        self.publicKey = publicKey
        self.owner = owner
        self.feed = feed
        self.channel = channel
        self.github = github
        self.sparkle = sparkle
        self.packageName = packageName
    }

    enum CodingKeys: String, CodingKey {
        case name, bundle, path, version, build, team, arch, component, identity, publicKey, owner, feed, channel,
            github, sparkle, packageName
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        bundle = try c.decode(String.self, forKey: .bundle)
        path = try c.decode(String.self, forKey: .path)
        version = try c.decode(String.self, forKey: .version)
        build = try c.decodeIfPresent(String.self, forKey: .build) ?? ""
        team = try c.decodeIfPresent(String.self, forKey: .team) ?? ""
        arch = try c.decodeIfPresent(String.self, forKey: .arch) ?? ""
        component = try c.decodeIfPresent(String.self, forKey: .component) ?? ""
        identity = try c.decodeIfPresent(String.self, forKey: .identity) ?? ""
        publicKey = try c.decodeIfPresent(String.self, forKey: .publicKey) ?? ""
        owner = try c.decodeIfPresent(Owner.self, forKey: .owner) ?? .unknown
        feed = try c.decodeIfPresent(String.self, forKey: .feed) ?? ""
        channel = try c.decodeIfPresent(String.self, forKey: .channel) ?? ""
        github = try c.decodeIfPresent(String.self, forKey: .github) ?? ""
        sparkle = try c.decodeIfPresent(String.self, forKey: .sparkle) ?? ""
        packageName = try c.decodeIfPresent(String.self, forKey: .packageName) ?? ""
    }

    package static func sameFileIdentity(_ lhs: String, _ rhs: String) -> Bool {
        if lhs.isEmpty || rhs.isEmpty { return false }
        if lhs == rhs { return true }
        let aParts = lhs.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let bParts = rhs.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard aParts.count == 2, bParts.count == 2 else { return false }
        let volA = String(aParts[0])
        let inoA = String(aParts[1])
        let volB = String(bParts[0])
        let inoB = String(bParts[1])
        guard !inoA.isEmpty, inoA == inoB else { return false }
        if volA.caseInsensitiveCompare(volB) == .orderedSame { return true }
        let aIsLegacyDev = !volA.isEmpty && volA.allSatisfy(\.isNumber)
        let bIsLegacyDev = !volB.isEmpty && volB.allSatisfy(\.isNumber)
        return aIsLegacyDev || bIsLegacyDev
    }
}

package struct Policy: Codable, Sendable, Equatable {
    package init() {}
    package var star = false, paused = false, locked = false, prerelease = false, early = false
    package var frequency = 0, delayDays = 0, notify = "all", skip = ""
    package var snooze: Date? = nil, afterExit = false, remindHour = -1
}
package struct Settings: Codable, Sendable {
    package init() {}
    package var schemaVersion = 1, language = "system", appearance = "system", region = "cn"
    package var onboarded = false, automatic = false, focus = false, privacy = false, notifications = false,
        shortcut = false, ignoreAppStore = false, watchlistOnly = false
    package var starMinutes = 30, quietStart = 23, quietEnd = 8, quiet = false, lowPower = true, expensive = true
    package var backupDays = 14, backupGB = 5, proxy = "system", proxyHost = "", proxyPort = 8080
    package var watches = [String](), policies = [String: Policy]()
    package var webhook = false, ai = false, deep = false, selfRepo = ""
    package var rulesURL = "", ruleKey = "", sync = false
    package func policy(_ id: String) -> Policy { policies[id] ?? Policy() }
    package func watched(_ app: App) -> Bool { policy(app.id).star || watches.contains(app.bundle) }
    package func excludedByWatchlist(_ app: App) -> Bool { watchlistOnly && !watched(app) }
    package func ignored(_ app: App) -> Bool {
        let p = policy(app.id)
        return p.paused || (ignoreAppStore && app.owner == .store && !p.star)
    }
    package func interval(_ p: Policy) -> TimeInterval {
        TimeInterval(max(15, p.frequency > 0 ? p.frequency : (p.star ? starMinutes : 1440)) * 60)
    }
    package func interval(_ app: App) -> TimeInterval {
        let p = policy(app.id)
        return TimeInterval(max(15, p.frequency > 0 ? p.frequency : (watched(app) ? starMinutes : 1440)) * 60)
    }
    package func muted(_ p: Policy, at now: Date) -> Bool {
        let h = Calendar.current.component(.hour, from: now)
        let time = quietStart < quietEnd ? h >= quietStart && h < quietEnd : h >= quietStart || h < quietEnd
        return privacy || p.paused || p.locked || p.notify == "off" || (focus && !p.star) || (quiet && time)
            || (p.snooze ?? .distantPast) > now
    }
    package static func decode(_ data: Data) throws -> Settings {
        guard data.count < 4_000_000, var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let base = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as? [String: Any],
            let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Policy())) as? [String: Any]
        else { throw Problem("Invalid configuration") }
        json.merge(base) { a, _ in a }
        if let policies = json["policies"] as? [String: [String: Any]] {
            json["policies"] = policies.mapValues { $0.merging(defaults) { a, _ in a } }
        }
        let s = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: json))
        guard s.schemaVersion == 1, ["cn", "us", "hk", "jp", "gb", "sg"].contains(s.region), s.watches.count <= 200,
            s.policies.count < 5000, (1...65535).contains(s.proxyPort), (1...365).contains(s.backupDays),
            (1...1000).contains(s.backupGB),
            [15, 30, 60].contains(s.starMinutes),
            s.policies.values.allSatisfy({
                (0...10080).contains($0.frequency) && (0...365).contains($0.delayDays)
                    && (-1...23).contains($0.remindHour)
            })
        else { throw Problem("Unsupported configuration") }
        return s
    }
}
package struct Release: Codable, Sendable {
    package var version: String, build = "", notes = "", url = "", sha256 = "", sha512 = "", ed = "", minOS = "",
        date = "", trackId = ""
    package var size: Int64 = 0, phased = false, security = false, compatible = true
    package var key: String { version + (build.isEmpty ? "" : "#" + build) }

    package init(
        version: String, build: String = "", notes: String = "", url: String = "", sha256: String = "",
        sha512: String = "", ed: String = "", minOS: String = "", date: String = "", trackId: String = "",
        size: Int64 = 0, phased: Bool = false, security: Bool = false, compatible: Bool = true
    ) {
        self.version = version
        self.build = build
        self.notes = notes
        self.url = url
        self.sha256 = sha256
        self.sha512 = sha512
        self.ed = ed
        self.minOS = minOS
        self.date = date
        self.trackId = trackId
        self.size = size
        self.phased = phased
        self.security = security
        self.compatible = compatible
    }

    enum CodingKeys: String, CodingKey {
        case version, build, notes, url, sha256, sha512, ed, minOS, date, trackId, size, phased, security,
            compatible
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(String.self, forKey: .version)
        build = try c.decodeIfPresent(String.self, forKey: .build) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        sha256 = try c.decodeIfPresent(String.self, forKey: .sha256) ?? ""
        sha512 = try c.decodeIfPresent(String.self, forKey: .sha512) ?? ""
        ed = try c.decodeIfPresent(String.self, forKey: .ed) ?? ""
        minOS = try c.decodeIfPresent(String.self, forKey: .minOS) ?? ""
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        trackId = try c.decodeIfPresent(String.self, forKey: .trackId) ?? ""
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        phased = try c.decodeIfPresent(Bool.self, forKey: .phased) ?? false
        security = try c.decodeIfPresent(Bool.self, forKey: .security) ?? false
        compatible = try c.decodeIfPresent(Bool.self, forKey: .compatible) ?? true
    }
}

package enum UpgradeMethod: Equatable, Sendable {
    case verifiedPackage
    case signedDirect
    case officialDirect
    case homebrewCask(String)
    case homebrewFormula(String)
    case npmGlobal(String)
    case selfUpdateCLI(String)
    case masCLI(String)
    case appStore
    case manual

    package var isLocalInstall: Bool {
        switch self {
        case .verifiedPackage, .signedDirect, .officialDirect, .homebrewCask, .homebrewFormula, .npmGlobal,
            .selfUpdateCLI, .masCLI:
            true
        case .appStore, .manual: false
        }
    }

    package var isPackageDownload: Bool {
        switch self {
        case .verifiedPackage, .signedDirect, .officialDirect: true
        default: false
        }
    }

    package var canEnqueue: Bool { isLocalInstall }
}
package struct Evidence: Codable, Sendable {
    package var origin: String, host: String, code: String, version = "", detail = ""
    package var lastOK: Date?
}
package struct Finding: Codable, Identifiable, Sendable {
    package var app: App, status: Status = .unchecked, release: Release? = nil, page = ""
    package var sources: [Evidence] = [], checked: Date? = nil, firstSeen: Date? = nil, reason = ""
    package var id: String { app.id }
    package var outdated: Bool { Date().timeIntervalSince(checked ?? .distantFuture) > 86400 * 2 }
    package var canStage: Bool {
        guard !outdated, reason != "custom", let r = release,
            status == .available || (app.bundle == Catalog.codex && status == .published),
            app.owner == .independent, !r.phased,
            !app.team.isEmpty, !r.url.isEmpty
        else { return false }
        return Catalog.trustedPackage(app, r)
    }
    package var isFromGitHub: Bool {
        sources.contains { $0.origin == "github_release" || $0.origin == "github_tag" }
            || page.hasPrefix("https://github.com/")
            || app.bundle.hasPrefix("gh:")
    }
    package var githubRepo: String? {
        if let repo = page.capture(#"^https://github\.com/([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)"#) {
            return repo
        }
        if app.bundle.hasPrefix("gh:"),
            let parsed = Catalog.parseGitHubWatch(String(app.bundle.dropFirst(3)))
        {
            return parsed.repo
        }
        if Catalog.validRepo(app.github) { return app.github }
        return nil
    }
    package var upgradeMethod: UpgradeMethod {
        guard app.installed, !outdated, reason != "custom",
            status == .available || (app.bundle == Catalog.codex && status == .published),
            let r = release, !r.phased
        else { return .manual }
        if canStage { return .verifiedPackage }
        if app.owner == .brew, !app.packageName.isEmpty, Installer.findExecutable("brew") != nil {
            return .homebrewCask(app.packageName)
        }
        if app.owner == .tool, app.bundle.hasPrefix("brew:"), Installer.findExecutable("brew") != nil {
            let formula = String(app.bundle.dropFirst(5))
            if formula.capture(#"^([a-z0-9@._+-]+)$"#) != nil { return .homebrewFormula(formula) }
        }
        if app.owner == .tool, app.bundle.hasPrefix("npm:"), !app.path.contains("/_npx/"),
            Installer.findExecutable("npm") != nil
        {
            let pkg = String(app.bundle.dropFirst(4))
            if Catalog.validNpmPackage(pkg) { return .npmGlobal(pkg) }
        }
        if app.bundle == "tool:uv", FileManager.default.isExecutableFile(atPath: app.path) {
            return .selfUpdateCLI("uv")
        }
        if app.bundle == "com.trycua.driver", Installer.findExecutable("cua-driver") != nil {
            return .selfUpdateCLI("cua-driver")
        }
        if app.owner == .store {
            if !r.trackId.isEmpty, Installer.findExecutable("mas") != nil { return .masCLI(r.trackId) }
            return .appStore
        }
        if [.independent, .vendor, .helper].contains(app.owner), !app.team.isEmpty,
            let u = URL(string: r.url), HTTP.permitted(u),
            ["dmg", "zip"].contains(u.pathExtension.lowercased()),
            Scanner.roots.contains(where: {
                URL(fileURLWithPath: app.path).standardizedFileURL.deletingLastPathComponent().path
                    == $0.standardizedFileURL.path
            })
        {
            return .signedDirect
        }
        if app.owner == .unknown, app.team.isEmpty, app.bundle != Catalog.own,
            let recipe = Catalog.builtins[app.bundle],
            let u = URL(string: r.url),
            Catalog.officialDownloadAllowed(url: u, sources: sources, recipe: recipe),
            Scanner.roots.contains(where: {
                URL(fileURLWithPath: app.path).standardizedFileURL.deletingLastPathComponent().path
                    == $0.standardizedFileURL.path
            })
        {
            return .officialDirect
        }
        return .manual
    }
    package func alert(_ p: Policy, at now: Date) -> Bool {
        guard !outdated, let r = release, [.available, .published].contains(status), !p.paused, !p.locked,
            p.skip != r.key, now.timeIntervalSince(firstSeen ?? now) >= Double(p.delayDays) * 86400
        else { return false }
        if p.remindHour >= 0 && Calendar.current.component(.hour, from: now) != p.remindHour { return false }
        if p.notify == "major" && app.installed {
            return r.version.split(separator: ".").first != app.version.split(separator: ".").first
        }
        if p.notify == "security" { return r.security }
        return p.notify != "off"
    }
}
package struct Event: Codable, Identifiable, Sendable {
    package var id = UUID(), at = Date()
    package var app: String, name: String, kind: String, message: String
}
package enum Host {
    package static let arch: String = {
        var arm: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.optional.arm64", &arm, &size, nil, 0)
        return arm == 1 ? "arm64" : "x86_64"
    }()
    package static let os: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()
}
