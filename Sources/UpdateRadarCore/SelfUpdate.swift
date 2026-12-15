import CryptoKit
import Foundation

package enum SelfUpdate {
    package struct Listing: Sendable {
        package var version: String, page: URL
        package var checksums: URL?
        package var asset: String?
    }
    package static func check(_ config: Settings) async throws -> Listing {
        let repo = config.selfRepo
        guard Catalog.validRepo(repo),
            let api = URL(string: "https://api.github.com/repos/" + repo + "/releases/latest")
        else { throw Problem("Set the official release repository first") }
        let (data, h) = try await HTTP.request(URLRequest(url: api), config)
        guard h.statusCode == 200 else { throw Problem("Release HTTP \(h.statusCode)") }
        return try parse(data, repo)
    }
    static func parse(_ data: Data, _ repo: String) throws -> Listing {
        struct Document: Decodable {
            struct Asset: Decodable { var name: String, browserDownloadUrl: URL }
            var tagName: String, draft: Bool, prerelease: Bool, assets: [Asset]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let document = try decoder.decode(Document.self, from: data)
        guard !document.draft, !document.prerelease, let version = document.tagName.numericVersion,
            !version.contains("-"),
            let page = URL(string: "https://github.com/" + repo + "/releases/tag/" + document.tagName)
        else { throw Problem("No stable release") }
        let filename = "PulseUpdate-" + version + "-universal.dmg"
        let prefix = "https://github.com/" + repo + "/releases/download/" + document.tagName + "/"
        let files = document.assets.filter { $0.browserDownloadUrl.absoluteString == prefix + $0.name }
        return Listing(
            version: version, page: page,
            checksums: files.first { $0.name == "SHA256SUMS.txt" }?.browserDownloadUrl,
            asset: files.first { $0.name == filename }?.name)
    }
    // Verify a user-selected disk image against a separately obtained release manifest. No execution.
    package static func verify(_ listing: Listing, _ artifact: URL, _ sums: URL) async throws {
        guard let name = listing.asset, name == artifact.lastPathComponent,
            sums.lastPathComponent == "SHA256SUMS.txt",
            let size = try artifact.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 500_000_000,
            let length = try sums.resourceValues(forKeys: [.fileSizeKey]).fileSize, length < 100000
        else { throw Problem("Select the official DMG and SHA256SUMS.txt") }
        let list = try String(contentsOf: sums, encoding: .utf8).split(separator: "\n").map {
            $0.split(whereSeparator: { $0.isWhitespace })
        }
        let entries = list.filter { $0.count == 2 && String($0[1]) == name }
        guard entries.count == 1 else { throw Problem("Missing or ambiguous checksum") }
        let expected = String(entries[0][0]).lowercased()
        try Verification.hash(
            Data(contentsOf: artifact, options: .mappedIfSafe), Release(version: listing.version, sha256: expected),
            "")
    }
}
