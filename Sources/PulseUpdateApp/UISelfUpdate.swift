import SwiftUI
import UpdateRadarCore

struct SelfCheck: View {
    @EnvironmentObject var m: Desk
    @LocalState private var release: SelfUpdate.Listing?
    @LocalState private var loading = false
    var body: some View {
        HStack {
            TextField(m.t("本应用发布仓库  owner/repo", "Release repository  owner/repo"), text: m.set(\.selfRepo))
                .onChange(of: m.config.selfRepo) { release = nil }
            Button(m.t("检查自身更新", "Check PulseUpdate")) {
                loading = true
                let repo = m.config.selfRepo
                Task {
                    defer { loading = false }
                    do {
                        let result = try await SelfUpdate.check(m.config)
                        if repo == m.config.selfRepo { release = result }
                    } catch { m.fail(error) }
                }
            }.disabled(loading || !Catalog.validRepo(m.config.selfRepo))
        }
        if let release {
            HStack {
                let newer = release.version.compared(to: appVersion) == .orderedDescending
                Text(
                    (newer ? m.t("发现新版 ", "New version ") : m.t("未发现更高版本 · ", "Latest release · "))
                        + release.version)
                Link(m.t("查看发布页", "Release page"), destination: release.page)
                if release.asset != nil && release.checksums != nil {
                    Button(m.t("核对本地 DMG 和校验文件", "Verify DMG and checksums")) {
                        let panel = NSOpenPanel()
                        panel.allowsMultipleSelection = true
                        guard panel.runModal() == .OK,
                            let dmg = panel.urls.first(where: { $0.pathExtension == "dmg" }),
                            let sums = panel.urls.first(where: { $0.lastPathComponent == "SHA256SUMS.txt" })
                        else { return }
                        Task {
                            do {
                                try await SelfUpdate.verify(release, dmg, sums)
                                m.message(m.t("SHA-256 一致，请另核对签名", "SHA-256 matches. Also check signature."))
                            } catch { m.fail(error) }
                        }
                    }
                }
            }
        } else if m.config.selfRepo.isEmpty {
            Text(m.t("未绑定发布仓库。仅填写你确认的官方仓库。", "No release origin configured. Only use the official repository."))
                .font(.caption).foregroundStyle(m.ink.secondary)
        }
    }
}
