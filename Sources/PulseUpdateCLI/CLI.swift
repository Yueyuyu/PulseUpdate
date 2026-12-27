import Foundation
import UpdateRadarCore

@main struct CLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let cmd = args.first ?? "help"
        func option(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { return nil }
            return args[i + 1]
        }
        let root = option("--data-dir").map { URL(fileURLWithPath: $0, isDirectory: true) }
        let home = Home(root)
        func output<T: Encodable>(_ value: T) throws {
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            e.dateEncodingStrategy = .iso8601
            print(String(decoding: try e.encode(value), as: UTF8.self))
        }
        do {
            switch cmd {
            case "--version": print(appVersion)
            case "scan", "check", "watch", "verify-recipes", "upgrade":
                let target = option("--app")
                if cmd == "upgrade" && target == nil { throw Problem("Select one --app BUNDLE_OR_PATH") }
                repeat {
                    let findings = try await Radar.run(
                        home: home, online: cmd != "scan", due: cmd == "watch", only: target,
                        verify: cmd == "verify-recipes", early: args.contains("--early"))
                    if target != nil && findings.isEmpty { throw Problem("App not found") }
                    if cmd == "upgrade" {
                        guard findings.count == 1, let f = findings.first else {
                            throw Problem("Select a unique copy")
                        }
                        if args.contains("--dry-run") {
                            if !args.contains("--json") {
                                print(f.canStage ? "Eligible for package verification" : "Official channel only")
                            }
                        } else {
                            guard root == nil, args.contains("--prepare") || args.contains("--install") else {
                                throw Problem("Use --dry-run, --prepare or --install")
                            }
                            if args.contains("--install") && !args.contains("--confirm-independent") {
                                throw Problem("Verify independent ownership and pass --confirm-independent")
                            }
                            let b = try await Installer.prepare(f, home)
                            if args.contains("--install") { try await Installer.apply(b.id, home, release: f) }
                            try output(try await Installer.backups(home).first(where: { $0.id == b.id }) ?? b)
                            return
                        }
                    }
                    if args.contains("--json") {
                        let encoder = JSONEncoder()
                        encoder.dateEncodingStrategy = .iso8601
                        let records = try findings.map { f -> [String: Any] in
                            var row =
                                try JSONSerialization.jsonObject(with: encoder.encode(f)) as? [String: Any] ?? [:]
                            row["canStage"] = f.canStage
                            row["outdated"] = f.outdated
                            row["id"] = f.id
                            row["action"] =
                                f.canStage
                                ? "verify-package"
                                : (f.app.owner == .managed
                                    ? "administrator"
                                    : f.app.owner == .brew ? "homebrew" : f.page.isEmpty ? "observe" : "official")
                            return row
                        }
                        let data = try JSONSerialization.data(
                            withJSONObject: records,
                            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                        print(String(decoding: data, as: UTF8.self))
                    } else {
                        for f in findings {
                            let evidence = f.sources.map {
                                $0.host + " " + ($0.detail.isEmpty ? $0.code : $0.detail)
                            }.joined(separator: ", ")
                            print(
                                [
                                    f.app.name, f.app.bundle, f.app.version, f.release?.key ?? "-",
                                    f.status.rawValue, f.app.owner.rawValue, evidence,
                                ].joined(separator: "\t"))
                        }
                    }
                    if cmd != "watch" || args.contains("--once") { break }
                    try await Task.sleep(for: .seconds(60))
                } while !Task.isCancelled
            case "backups": try output(try await Installer.backups(home))
            case "restore":
                guard let id = option("--id"), root == nil, args.contains("--confirm-data-risk") else {
                    throw Problem("Use --id UUID --confirm-data-risk")
                }
                try await Installer.apply(id, home, restore: true)
            case "history": try output(try await Radar.history(home))
            case "sync-rules": try await Rules.sync(home, home.settings())
            case "doctor":
                let s = try home.settings()
                _ = try Store(home)
                try output([
                    "version": appVersion, "arch": Host.arch, "system": Host.os, "database": "ok", "proxy": s.proxy,
                    "region": s.region,
                ])
            case "export": print(String(decoding: try home.export(), as: UTF8.self))
            case "import":
                guard let file = option("--file") else { throw Problem("--file required") }
                try home.restore(Data(contentsOf: URL(fileURLWithPath: file)))
            case "subscribe", "unsubscribe":
                guard let name = option("--app"), Catalog.validWatch(name) else {
                    throw Problem("Expected a supported bundle ID, gh:owner/repo[#prefix], npm:pkg or brew:formula")
                }
                try home.edit { s in
                    s.watches.removeAll { $0 == name }
                    if cmd == "subscribe" { s.watches.append(name) }
                }
            case "help", "-h", "--help":
                print(
                    "pulseupdate scan | check [--early] | watch [--once] | verify-recipes | history | backups | doctor | upgrade --app ID --dry-run/--prepare/--install --confirm-independent | restore --id UUID --confirm-data-risk | subscribe/unsubscribe --app ID | sync-rules | export | import --file PATH\nOptions  --app ID_OR_PATH  --json  --data-dir DIR"
                )
            default: throw Problem("Unknown command. Use --help.")
            }
        } catch {
            FileHandle.standardError.write(Data(("pulseupdate · " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
