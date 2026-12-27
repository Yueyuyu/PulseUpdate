import Foundation

enum Parser {
    static func read(_ data: Data, probe: Probe, app: App, policy: Policy) throws -> Release {
        let text = String(decoding: data, as: UTF8.self)
        let invalid = Problem("Missing or invalid version")
        func release(_ version: String?) throws -> Release {
            guard let v = version?.numericVersion, v.count <= 90 else { throw invalid }
            return Release(version: v)
        }
        switch probe.kind {
        case "sparkle_appcast":
            let xml = Appcast()
            guard !text.localizedCaseInsensitiveContains("<!DOCTYPE"),
                !text.localizedCaseInsensitiveContains("<!ENTITY")
            else { throw invalid }
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            parser.delegate = xml
            guard parser.parse() else { throw invalid }
            let items = xml.items.filter { item in
                (policy.prerelease || (item.1.isEmpty && !item.0.version.contains("-")))
                    && item.0.build.numericVersion != nil
            }.map { $0.0 }.sorted { $0.build.compared(to: $1.build) == .orderedDescending }
            guard var best = items.first(where: { $0.compatible }) ?? items.first else { throw invalid }
            best.notes = String(
                items.filter {
                    $0.compatible && $0.build.compared(to: app.build) == .orderedDescending && !$0.notes.isEmpty
                }.map { $0.version + "\n" + $0.notes }.joined(separator: "\n\n").prefix(20000))
            return best
        case "electron":
            let y = Fields(text)
            var r = try release(y["version"])
            r.minOS = y["minimumSystemVersion"]
            r.date = y["releaseDate"]
            if !y["stagingPercentage"].isEmpty { r.phased = (Int(y["stagingPercentage"]) ?? 0) < 100 }
            if !y["path"].isEmpty,
                let url = URL(string: y["path"], relativeTo: URL(string: probe.url))?.absoluteURL,
                HTTP.permitted(url)
            {
                r.url = url.absoluteString
                r.sha512 = y["sha512"]
            }
            r.notes = String(y["releaseNotes"].prefix(10000))
            return r
        case "agy":
            return try release(
                text.capture(#"(?is)>\s*Antigravity CLI\s*</h[1-6]>.{0,1000}?>\s*v(\d+\.\d+\.\d+)\s*<"#))
        case "antigravity":
            let arch = Catalog.silicon ? "arm" : "x64"
            let pattern =
                #"(https://storage\.googleapis\.com/antigravity-public/antigravity-hub/(\d+\.\d+\.\d+)-\d+/darwin-"#
                + arch + #"/Antigravity\.dmg)"#
            var r = try release(text.capture(pattern, group: 2))
            r.url = text.capture(pattern, group: 1) ?? ""
            return r
        case "qqmusic":
            return try release(text.capture(#""ID":2,"Ftype":2,"Ftitle":"Mac","Fversion":"最新版:\s*([0-9.]+)""#))
        case "wechat":
            var r = try release(text.capture(#"/Mac/WeChatMac_([0-9.]+)\.dmg"#))
            if let link = text.capture(#"(https://[^"'\s<>]+/Mac/WeChatMac_[0-9.]+\.dmg)"#),
                let u = URL(string: link), HTTP.permitted(u)
            {
                r.url = link
            }
            return r
        case "redirect_header":
            return try release(text.capture(#"(?:^|[-_v])([0-9]+(?:\.[0-9]+){1,6})\.(?:zip|dmg)$"#))
        case "regex_page":
            guard !probe.field.isEmpty else { throw invalid }
            return try release(
                text.capture(
                    NSRegularExpression.escapedPattern(for: probe.field) + #"\s*[vV]?([0-9]+(?:\.[0-9]+){1,6})\b"#))
        default: break
        }
        let object = try JSONSerialization.jsonObject(with: data)
        typealias Map = [String: Any]
        let json = object as? Map ?? [:]
        switch probe.kind {
        case "github_release":
            var versions = [Release]()
            let rawPrefix = probe.field
            let ignorePreFlag = rawPrefix.hasPrefix("stable:")
            let prefix = ignorePreFlag ? String(rawPrefix.dropFirst(7)) : rawPrefix
            for value in object as? [Map] ?? [] {
                guard value["draft"] as? Bool == false, let tag = value["tag_name"] as? String else { continue }
                let candidate: String
                if !prefix.isEmpty {
                    guard tag.hasPrefix(prefix) else { continue }
                    candidate = String(tag.dropFirst(prefix.count))
                } else {
                    candidate = tag
                }
                guard let v = candidate.numericVersion else { continue }
                let isPre = (value["prerelease"] as? Bool == true)
                let allowedStable = ignorePreFlag ? !v.contains("-") : (!isPre && !v.contains("-"))
                guard policy.prerelease || allowedStable else { continue }
                var r = try release(v)
                r.date = value["published_at"] as? String ?? ""
                r.notes = String((value["body"] as? String ?? "").prefix(6000))
                if let assets = value["assets"] as? [Map] {
                    let candidates = assets.compactMap { asset -> (String, String, Int64, String)? in
                        guard let name = asset["name"] as? String,
                            let link = asset["browser_download_url"] as? String,
                            let u = URL(string: link), HTTP.permitted(u),
                            ["dmg", "zip"].contains(u.pathExtension.lowercased())
                        else { return nil }
                        let lower = name.lowercased()
                        guard !lower.contains("windows"), !lower.contains("win32"), !lower.contains("linux"),
                            !lower.contains("android"), !lower.contains("ios"), !lower.contains("blockmap")
                        else { return nil }
                        let size = (asset["size"] as? NSNumber)?.int64Value ?? 0
                        let rawDigest = (asset["digest"] as? String ?? "").lowercased()
                        let sha256: String =
                            rawDigest.hasPrefix("sha256:")
                            ? (String(rawDigest.dropFirst(7)).capture(#"^([0-9a-f]{64})$"#) ?? "")
                            : ""
                        return (lower, link, size, sha256)
                    }
                    let isStable = !v.contains("-")
                    let cleanPool = candidates.filter {
                        !$0.0.contains("plugin") && !$0.0.contains("portable")
                            && (!isStable
                                || (!$0.0.contains("-beta") && !$0.0.contains("-alpha") && !$0.0.contains("-rc")
                                    && !$0.0.contains("nightly")))
                    }
                    let pool = cleanPool.isEmpty ? candidates : cleanPool
                    func pick(from list: [(String, String, Int64, String)]) -> (String, String, Int64, String)? {
                        if Catalog.silicon {
                            return list.first {
                                $0.0.hasSuffix(".dmg") && ($0.0.contains("arm64") || $0.0.contains("aarch64"))
                            }
                                ?? list.first { $0.0.contains("arm64") || $0.0.contains("aarch64") }
                                ?? list.first { $0.0.hasSuffix(".dmg") && $0.0.contains("universal") }
                                ?? list.first { $0.0.contains("universal") }
                                ?? list.first {
                                    $0.0.hasSuffix(".dmg") && !$0.0.contains("x64") && !$0.0.contains("amd64")
                                        && !$0.0.contains("intel")
                                }
                        } else {
                            return list.first {
                                $0.0.hasSuffix(".dmg")
                                    && ($0.0.contains("x64") || $0.0.contains("x86_64") || $0.0.contains("amd64")
                                        || $0.0.contains("intel"))
                            }
                                ?? list.first {
                                    $0.0.contains("x64") || $0.0.contains("x86_64") || $0.0.contains("amd64")
                                        || $0.0.contains("intel")
                                }
                                ?? list.first { $0.0.hasSuffix(".dmg") && $0.0.contains("universal") }
                                ?? list.first { $0.0.contains("universal") }
                                ?? list.first {
                                    $0.0.hasSuffix(".dmg") && !$0.0.contains("arm64") && !$0.0.contains("aarch64")
                                }
                        }
                    }
                    let preferred = pick(from: pool) ?? pick(from: candidates)
                    if let best = preferred {
                        r.url = best.1
                        r.size = best.2
                        r.sha256 = best.3
                    }
                }
                versions.append(r)
            }
            versions.sort { $0.version.compared(to: $1.version) == .orderedDescending }
            guard var r = versions.first else { throw Problem("No matching release") }
            r.notes = String(
                versions.filter { !app.installed || $0.version.compared(to: app.version) == .orderedDescending }.map
                { $0.version + "\n" + $0.notes }.joined(separator: "\n\n").prefix(24000))
            return r
        case "store":
            guard
                let item = (json["results"] as? [Map])?.first(where: { entry in
                    guard entry["bundleId"] as? String == app.bundle else { return false }
                    let kind = entry["kind"] as? String
                    if kind == "mac-software" { return true }
                    let devices = entry["supportedDevices"] as? [String] ?? []
                    return kind == "software" && devices.contains { $0.hasPrefix("MacDesktop") }
                })
            else { throw Problem("No result in this region") }
            var r = try release(item["version"] as? String)
            r.minOS = item["minimumOsVersion"] as? String ?? ""
            r.date = item["currentVersionReleaseDate"] as? String ?? ""
            if let tid = item["trackId"] as? NSNumber { r.trackId = tid.stringValue }
            if let link = item["trackViewUrl"] as? String, URL(string: link)?.host == "apps.apple.com" {
                r.url = link
            }
            r.notes = String((item["releaseNotes"] as? String ?? "").prefix(10000))
            return r
        case "vscode":
            var r = try release(json["productVersion"] as? String)
            r.url = json["url"] as? String ?? ""
            r.sha256 = json["sha256hash"] as? String ?? ""
            return r
        case "lark":
            let versions = json["versions"] as? Map
            let entry = versions?[Catalog.silicon ? "MacOS_m1" : "MacOS"] as? Map
            let link = entry?["download_link"] as? String ?? ""
            var r = try release(link.capture(#"Feishu-darwin_(?:arm64|x64)-([0-9.]+)-signed\.dmg"#))
            if let u = URL(string: link), HTTP.permitted(u) { r.url = link }
            return r
        case "meeting":
            let first = (json["info-list"] as? [Map])?.first
            let raw = try release(first?["version"] as? String)
            let parts = raw.version.split(separator: ".")
            var r =
                parts.count == 4
                ? Release(version: parts.prefix(3).joined(separator: "."), build: String(parts[3])) : raw
            if let link = first?["url"] as? String, let u = URL(string: link), HTTP.permitted(u),
                ["dmg", "zip"].contains(u.pathExtension.lowercased())
            {
                r.url = link
            }
            return r
        case "chrome":
            var r: Release
            if let releases = json["releases"] as? [Map], !releases.isEmpty {
                let active = releases.filter {
                    let fraction = ($0["fraction"] as? NSNumber)?.doubleValue ?? 0
                    let pinnable = ($0["pinnable"] as? Bool) == true
                    return fraction >= 0.5 || pinnable
                }
                let pool = active.isEmpty ? releases : active
                let picked =
                    pool.compactMap { entry -> (Release, Map)? in
                        guard let rel = try? release(entry["version"] as? String) else { return nil }
                        return (rel, entry)
                    }
                    .max { $0.0.version.compared(to: $1.0.version) == .orderedAscending }
                guard let picked else { throw invalid }
                r = picked.0
                r.date = (picked.1["serving"] as? Map)?["startTime"] as? String ?? ""
            } else {
                r = try release((json["versions"] as? [Map])?.first?["version"] as? String)
            }
            r.url = "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg"
            return r
        case "github_tag":
            var versions = [Release]()
            let prefix = probe.field
            for value in object as? [Map] ?? [] {
                guard let ref = value["ref"] as? String, ref.hasPrefix("refs/tags/") else { continue }
                let tag = String(ref.dropFirst("refs/tags/".count))
                let candidate: String
                if !prefix.isEmpty {
                    guard tag.hasPrefix(prefix) else { continue }
                    candidate = String(tag.dropFirst(prefix.count))
                } else {
                    candidate = tag
                }
                guard let v = candidate.numericVersion, policy.prerelease || !v.contains("-") else { continue }
                versions.append(try release(v))
            }
            versions.sort { $0.version.compared(to: $1.version) == .orderedDescending }
            guard let best = versions.first else { throw Problem("No matching release") }
            return best
        case "brew_cask":
            let raw = (json["version"] as? String ?? "").trimmed
            let parts = raw.split(separator: ",", maxSplits: 1).map(String.init)
            var r = try release(parts.first)
            if parts.count > 1, !parts[1].isEmpty { r.build = parts[1] }
            if let link = json["url"] as? String, let u = URL(string: link), HTTP.permitted(u),
                ["dmg", "zip"].contains(u.pathExtension.lowercased())
            {
                r.url = link
            }
            return r
        case "npm": return try release(json["version"] as? String)
        case "brew": return try release((json["versions"] as? Map)?["stable"] as? String)
        case "jetbrains":
            let entry = (json.values.first as? [Map])?.first
            var r = try release(entry?["version"] as? String)
            r.date = entry?["date"] as? String ?? ""
            let downloads = entry?["downloads"] as? Map
            let mac = (downloads?[Catalog.silicon ? "macM1" : "mac"] ?? downloads?["mac"]) as? Map
            if let link = mac?["link"] as? String, let u = URL(string: link), HTTP.permitted(u),
                ["dmg", "zip"].contains(u.pathExtension.lowercased())
            {
                r.url = link
                r.size = (mac?["size"] as? NSNumber)?.int64Value ?? 0
            }
            return r
        case "json_path":
            var curr: Any? = object
            for k in probe.field.split(separator: ".") {
                if let list = curr as? [Any], let index = Int(k), list.indices.contains(index) {
                    curr = list[index]
                } else {
                    curr = (curr as? Map)?[String(k)]
                }
            }
            return try release(curr as? String)
        default: throw invalid
        }
    }
}

private final class Appcast: NSObject, XMLParserDelegate {
    var items = [(Release, String)]()
    var item = Release(version: ""), value = "", channel = "", arch = "", maxOS = "", minBuild = ""
    var delta = false
    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes a: [String: String] = [:]
    ) {
        value = ""
        switch name {
        case "item":
            item = Release(version: "")
            channel = ""
            arch = ""
            maxOS = ""
            minBuild = ""
        case "sparkle:criticalUpdate": item.security = true
        case "sparkle:deltas": delta = true
        case "enclosure":
            if delta || a["sparkle:deltaFrom"] != nil || !["macos", "osx"].contains(a["sparkle:os"] ?? "macos") {
                return
            }
            item.url = a["url"] ?? ""
            item.ed = a["sparkle:edSignature"] ?? ""
            item.size = Int64(a["length"] ?? "") ?? 0
            item.build = a["sparkle:version"] ?? item.build
            item.version = a["sparkle:shortVersionString"] ?? item.version
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if value.count < 24000 { value += string } }
    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        value += String(decoding: data.prefix(24000), as: UTF8.self)
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = value.trimmed
        switch name {
        case "sparkle:deltas": delta = false
        case "sparkle:version": item.build = t
        case "sparkle:shortVersionString": item.version = t
        case "sparkle:minimumSystemVersion": item.minOS = t
        case "sparkle:maximumSystemVersion": maxOS = t
        case "sparkle:minimumAutoupdateVersion": minBuild = t
        case "sparkle:hardwareRequirements": arch = t
        case "sparkle:phasedRolloutInterval": item.phased = true
        case "sparkle:channel": channel = t
        case "pubDate": item.date = t
        case "description":
            item.notes = t.replacingOccurrences(of: "<[^>]{1,256}>", with: " ", options: .regularExpression)
        case "item":
            if item.version.isEmpty { item.version = item.build }
            if !minBuild.isEmpty { item.phased = true }
            item.compatible =
                (arch.isEmpty || arch.contains(Host.arch))
                && (item.minOS.isEmpty
                    || [.orderedSame, .orderedAscending].contains(item.minOS.compared(to: Host.os)))
                && (maxOS.isEmpty || [.orderedSame, .orderedDescending].contains(maxOS.compared(to: Host.os)))
            if items.count < 500 && !item.url.isEmpty && item.version.numericVersion != nil {
                items.append((item, channel))
            }
        default: break
        }
    }
}
