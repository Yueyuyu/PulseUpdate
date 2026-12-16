import SwiftUI
import UpdateRadarCore

struct SelfCheck: View {
    @EnvironmentObject var m: Desk
    @LocalState private var release: SelfUpdate.Listing?
    @LocalState private var loading = false

    var body: some View {
        let c = m.ink
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                PulseTextField(
                    ink: c,
                    placeholder: m.t("本应用发布仓库 owner/repo", "Release repository owner/repo"),
                    text: m.set(\.selfRepo),
                    monospaced: true
                )
                .onChange(of: m.config.selfRepo) { release = nil }

                PulseButton(
                    ink: c,
                    title: loading ? m.t("检查中…", "Checking…") : m.t("检查自身更新", "Check PulseUpdate"),
                    kind: .secondary,
                    size: .regular,
                    disabled: !Catalog.validRepo(m.config.selfRepo),
                    loading: loading
                ) {
                    loading = true
                    let repo = m.config.selfRepo
                    Task {
                        defer { loading = false }
                        do {
                            let result = try await SelfUpdate.check(m.config)
                            if repo == m.config.selfRepo { release = result }
                        } catch { m.fail(error) }
                    }
                }
            }

            if let release {
                HStack(spacing: 10) {
                    let newer = release.version.compared(to: appVersion) == .orderedDescending
                    SemanticPill(
                        text: (newer ? m.t("发现新版 ", "New version ") : m.t("已是最新 · ", "Latest · "))
                            + release.version,
                        foreground: newer ? c.accentText : c.verified,
                        background: newer ? c.accentSoft : c.verifiedSoft,
                        dot: true
                    )
                    Link(m.t("查看发布页 ↗", "Release page ↗"), destination: release.page)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(c.accentText)
                    Spacer()
                    if release.asset != nil && release.checksums != nil {
                        PulseButton(
                            ink: c,
                            title: m.t("核对本地 DMG 校验和", "Verify DMG checksum"),
                            icon: "checkmark.seal",
                            kind: .subtle,
                            size: .small
                        ) {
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
                Text(
                    m.t(
                        "未绑定发布仓库。仅填写你确认的官方仓库，应用不会自动热替换自身。",
                        "No release origin configured. Only use the official repository.")
                )
                .font(.system(size: 12))
                .foregroundStyle(c.secondary)
            }
        }
    }
}
