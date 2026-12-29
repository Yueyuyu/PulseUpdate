import Foundation
import Security

package enum Scanner {
    static var fm: FileManager { FileManager.default }
    static let roots = [
        URL(fileURLWithPath: "/Applications"),
        fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]
    static func plist(_ u: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count < 4_000_000 else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
    }
    static func json(_ u: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count < 2_000_000 else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    static func team(_ url: URL) -> String {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess
        else { return "" }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String ?? ""
    }
    package static func inspect(_ url: URL, brew: [String: String] = [:]) -> App? {
        guard let info = plist(url.appendingPathComponent("Contents/Info.plist")),
            let bid = info["CFBundleIdentifier"] as? String, !bid.isEmpty
        else { return nil }
        func str(_ k: String) -> String { info[k] as? String ?? "" }
        let name = Catalog.builtins[bid]?.name ?? url.deletingPathExtension().lastPathComponent
        let build = str("CFBundleVersion")
        var short = str("CFBundleShortVersionString")
        if !build.isEmpty,
            let clean = short.capture(#"^([0-9]+(?:\.[0-9]+){1,6})\s*\(build\s+[0-9]+\)$"#)
        {
            short = clean
        }
        var a = App(
            name: name, bundle: bid, path: url.path, version: short.isEmpty ? build : short, build: build,
            team: team(url))
        if let attr = try? fm.attributesOfItem(atPath: url.path),
            let ino = attr[.systemFileNumber]
        {
            let vol =
                (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)?
                .uppercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = (vol?.isEmpty == false) ? vol! : "\(attr[.systemNumber] ?? "")"
            a.identity = "\(prefix)/\(ino)"
        }
        if let xs = Bundle(url: url)?.executableArchitectures {
            a.arch = xs.map { $0.intValue == 0x100000c ? "arm64" : $0.intValue == 0x1000007 ? "x86_64" : "other" }
                .joined(separator: ",")
        }
        a.publicKey = str("SUPublicEDKey")
        let resource = url.appendingPathComponent("Contents/Resources")
        if bid == "com.openai.codex",
            let v = json(resource.appendingPathComponent("codex-cli/codex-package.json"))?["version"] as? String
        {
            a.component = "codex-cli " + v
        }
        if !str("WeChatBundleVersion").isEmpty { a.component = str("WeChatBundleVersion") }
        if let yaml = try? String(contentsOf: resource.appendingPathComponent("app-update.yml"), encoding: .utf8),
            yaml.count < 32768
        {
            let y = Fields(yaml)
            a.channel = y["channel"]
            if y["provider"] == "generic" { a.feed = Catalog.cleanFeed(y["url"]) }
            if y["provider"] == "github" { a.github = y["owner"] + "/" + y["repo"] }
        }
        a.sparkle = Catalog.cleanFeed(str("SUFeedURL"))
        let prefs = "/Library/Managed Preferences/"
        if bid.contains("/") || fm.fileExists(atPath: prefs + bid + ".plist")
            || fm.fileExists(atPath: prefs + NSUserName() + "/" + bid + ".plist")
        {
            a.owner = .managed
        } else if fm.fileExists(atPath: url.appendingPathComponent("Contents/_MASReceipt/receipt").path) {
            a.owner = .store
        } else if info["SMPrivilegedExecutables"] != nil
            || fm.fileExists(atPath: url.path + "/Contents/Library/LaunchDaemons")
        {
            a.owner = .helper
        } else if let cask = brew[url.lastPathComponent] {
            a.owner = .brew
            a.packageName = cask
        } else if url.resolvingSymlinksInPath().path.contains("/Caskroom/") {
            a.owner = .brew
            let parts = url.resolvingSymlinksInPath().pathComponents
            if let idx = parts.firstIndex(of: "Caskroom"), parts.indices.contains(idx + 1) {
                a.packageName = parts[idx + 1]
            }
        } else if a.team.isEmpty {
            a.owner = .unknown
        } else if Catalog.identities[bid] == a.team {
            a.owner = .independent
        } else {
            a.owner = .vendor
        }
        return a
    }
    static func brewApps() -> [String: String] {
        var names = [String: String]()
        for base in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            guard let children = try? fm.contentsOfDirectory(atPath: base) else { continue }
            for c in children where !c.hasPrefix(".") {
                let path = base + "/" + c
                for v in (try? fm.contentsOfDirectory(atPath: path)) ?? [] where !v.hasPrefix(".") {
                    for file in (try? fm.contentsOfDirectory(atPath: path + "/" + v)) ?? []
                    where file.hasSuffix(".app") { names[file] = c }
                }
            }
        }
        return names
    }
    package static func scan(_ s: Settings, roots custom: [URL]? = nil) -> [App] {
        let brew = brewApps()
        var list = [App]()
        var seen = Set<String>()
        for root in custom ?? roots {
            guard
                let e = fm.enumerator(
                    at: root, includingPropertiesForKeys: [.isSymbolicLinkKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            for case let u as URL in e {
                if e.level > (s.deep ? 4 : 2) {
                    e.skipDescendants()
                    continue
                }
                guard u.pathExtension.lowercased() == "app", seen.insert(u.path).inserted else { continue }
                e.skipDescendants()
                if let a = inspect(u, brew: brew) { list.append(a) }
            }
        }
        if custom == nil { list += tools(s) }
        for w in Set(s.watches) where !list.contains(where: { $0.bundle == w }) && Catalog.validWatch(w) {
            list.append(Catalog.watch(w))
        }
        return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    // Read only package manifests. Never execute binaries discovered on PATH.
    static func tools(_ settings: Settings = Settings()) -> [App] {
        var result = [App]()
        var seenBundles = Set<String>()
        let homeDir = fm.homeDirectoryForCurrentUser
        let agy = homeDir.appendingPathComponent(".local/bin/agy")
        if fm.fileExists(atPath: agy.path), team(agy) == "EQHXZ8M8AV" {
            let v = (try? agy.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?
                .timeIntervalSince1970
            result.append(
                App(
                    name: "Antigravity CLI", bundle: "tool:agy", path: agy.path, version: "",
                    identity: v.map { String($0) } ?? "", owner: .tool))
            seenBundles.insert("tool:agy")
        }
        let uvBin = homeDir.appendingPathComponent(".local/bin/uv")
        let uvReceipt = homeDir.appendingPathComponent(".config/uv/uv-receipt.json")
        if fm.fileExists(atPath: uvBin.path), let j = json(uvReceipt),
            let v = j["version"] as? String, v.numericVersion != nil
        {
            result.append(
                App(name: "uv", bundle: "tool:uv", path: uvBin.path, version: v, owner: .tool))
            seenBundles.insert("tool:uv")
        }
        let watchedNpm = Set(
            settings.watches.compactMap { $0.hasPrefix("npm:") ? String($0.dropFirst(4)) : nil }
        )
        var npmPackages = Set(Catalog.tools.keys).union(watchedNpm)
        let npmPrefixes = ["/opt/homebrew", "/usr/local", homeDir.path + "/.npm-global"]
        for prefix in npmPrefixes {
            let root = prefix + "/lib/node_modules"
            for entry in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where !entry.hasPrefix(".") {
                if entry.hasPrefix("@") {
                    for sub in (try? fm.contentsOfDirectory(atPath: root + "/" + entry)) ?? []
                    where !sub.hasPrefix(".") {
                        let full = entry + "/" + sub
                        if Catalog.validNpmPackage(full) { npmPackages.insert(full) }
                    }
                } else if entry != "npm" && entry != "corepack" && Catalog.validNpmPackage(entry) {
                    npmPackages.insert(entry)
                }
            }
        }
        for key in npmPackages.sorted() {
            let bundle = "npm:" + key
            guard !seenBundles.contains(bundle) else { continue }
            var found: (String, String)?
            for prefix in npmPrefixes {
                let file = prefix + "/lib/node_modules/" + key + "/package.json"
                if let j = json(URL(fileURLWithPath: file)), j["name"] as? String == key,
                    let v = j["version"] as? String
                {
                    found = (file, v)
                    break
                }
            }
            if found == nil, watchedNpm.contains(key) || Catalog.tools[key] != nil {
                let npxRoot = homeDir.path + "/.npm/_npx"
                var best: (String, String)?
                for hash in (try? fm.contentsOfDirectory(atPath: npxRoot)) ?? [] where !hash.hasPrefix(".") {
                    let file = npxRoot + "/" + hash + "/node_modules/" + key + "/package.json"
                    if let j = json(URL(fileURLWithPath: file)), j["name"] as? String == key,
                        let v = j["version"] as? String
                    {
                        if best == nil || v.compared(to: best!.1) == .orderedDescending {
                            best = (file, v)
                        }
                    }
                }
                found = best
            }
            if let (file, v) = found {
                let title = Catalog.tools[key] ?? key
                result.append(App(name: title, bundle: bundle, path: file, version: v, owner: .tool))
                seenBundles.insert(bundle)
            }
        }
        let watchedBrew = Set(
            settings.watches.compactMap { $0.hasPrefix("brew:") ? String($0.dropFirst(5)) : nil }
        )
        let defaultBrewPrefixes = ["node", "python", "openjdk"]
        let defaultBrewExact: Set<String> = ["gh", "dbx-cli", "uv", "shellcheck", "actionlint"]
        for folder in ["/opt/homebrew/Cellar", "/usr/local/Cellar"] {
            for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let matches =
                    watchedBrew.contains(name) || defaultBrewExact.contains(name)
                    || defaultBrewPrefixes.contains(where: { name == $0 || name.hasPrefix($0 + "@") })
                guard matches, Catalog.validBrewFormula(name) else { continue }
                let bundle = "brew:" + name
                guard !seenBundles.contains(bundle) else { continue }
                let dir = folder + "/" + name
                let versions = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter {
                    $0.first?.isNumber == true
                }
                guard
                    let bestDir = versions.max(by: {
                        String($0.prefix { $0 != "_" }).compared(to: String($1.prefix { $0 != "_" }))
                            == .orderedAscending
                    })
                else { continue }
                let cleanVersion = String(bestDir.prefix { $0 != "_" })
                result.append(
                    App(
                        name: Catalog.builtins[bundle]?.name ?? name, bundle: bundle, path: dir + "/" + bestDir,
                        version: cleanVersion, owner: .tool))
                seenBundles.insert(bundle)
            }
        }
        return result
    }
}
