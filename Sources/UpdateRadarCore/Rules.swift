import CryptoKit
import Foundation

package struct RulePack: Codable, Sendable {
    package var revision: Int, expires: Date, rules: [String: Recipe], revoked: [String]
}
package enum Rules {
    static func valid(_ rules: [String: Recipe]) throws {
        guard rules.count <= 300 else { throw Problem("Too many rules") }
        for (key, r) in rules {
            guard key.capture(#"^([A-Za-z0-9._:@/-]{2,150})$"#) != nil, !key.contains(".."),
                [
                    "github_release", "github_tag", "sparkle_appcast", "json_path", "regex_page", "redirect_header",
                    "electron", "brew_cask", "brew", "npm",
                ]
                .contains(r.kind),
                let u = URL(string: r.source), HTTP.permitted(u), u.query == nil,
                let page = URL(string: r.page), HTTP.permitted(page), page.query == nil,
                (r.field ?? "").count <= 100
            else { throw Problem("Invalid rule") }
        }
    }
    static func verified(_ data: Data, key: String, minimum: Int) throws -> RulePack {
        struct Envelope: Decodable { var payload: Data, signature: Data }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let bytes = Data(base64Encoded: key),
            let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes),
            publicKey.isValidSignature(envelope.signature, for: envelope.payload)
        else { throw Problem("Invalid rule signature") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pack = try decoder.decode(RulePack.self, from: envelope.payload)
        guard pack.revision > minimum, pack.expires > Date() else { throw Problem("Expired or replayed rules") }
        try valid(pack.rules)
        return pack
    }
    static func load(_ home: Home, _ settings: Settings) throws -> [String: Recipe] {
        var rules = [String: Recipe]()
        if settings.sync, let raw = try Store(home).get("rules:" + settings.ruleKey, Data.self),
            let pack = try? verified(raw, key: settings.ruleKey, minimum: 0)
        {
            rules = pack.rules.filter { !pack.revoked.contains($0.key) }
        }
        let file = home.file("recipes.json")
        if FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            guard data.count <= 500000 else { throw Problem("Rules too large") }
            let local = try JSONDecoder().decode([String: Recipe].self, from: data)
            try valid(local)
            rules.merge(local) { _, new in new }
        }
        let folder = home.file("recipes")
        if FileManager.default.fileExists(atPath: folder.path) {
            let urls = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
            ).filter { $0.pathExtension == "yaml" }
            guard urls.count <= 200 else { throw Problem("Too many local recipes") }
            for url in urls {
                let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard flags.isRegularFile == true, flags.isSymbolicLink != true, (flags.fileSize ?? 0) < 16384
                else { throw Problem("Unsafe recipe file") }
                let y = Fields(try String(contentsOf: url, encoding: .utf8))
                guard y["schema_version"] == "1", !y["name"].isEmpty,
                    y["bundle"] == url.deletingPathExtension().lastPathComponent,
                    Set(y.lines.keys).isSubset(of: [
                        "schema_version", "name", "bundle", "page", "kind", "source", "field",
                    ])
                else { throw Problem("Invalid recipe fields") }
                var recipe = Recipe(y["name"], y["page"], y["kind"], y["source"])
                recipe.field = y["field"]
                try valid([y["bundle"]: recipe])
                rules[y["bundle"]] = recipe
            }
        }
        return rules
    }
    package static func sync(_ home: Home, _ settings: Settings) async throws {
        guard let url = URL(string: settings.rulesURL), settings.sync, !settings.ruleKey.isEmpty, url.query == nil
        else { throw Problem("Configure rules first") }
        let (raw, h) = try await HTTP.request(URLRequest(url: url), settings, limit: 1_000_000)
        guard h.statusCode == 200 else { throw Problem("Rule download failed") }
        let store = try Store(home)
        let id = "rules:" + settings.ruleKey
        try store.transaction {
            let rev = try store.get("revision:" + id, Int.self) ?? 0
            let pack = try verified(raw, key: settings.ruleKey, minimum: rev)
            try store.put("revision:" + id, pack.revision)
            try store.put(id, raw)
        }
    }
}
