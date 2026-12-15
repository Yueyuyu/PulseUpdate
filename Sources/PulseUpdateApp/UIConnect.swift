import SwiftUI
import UpdateRadarCore

struct Connections: View {
    @EnvironmentObject var m: Desk
    @LocalState private var address = ""
    @LocalState private var token = ""
    @LocalState private var model = ""
    @LocalState private var kind = "ai"

    var body: some View {
        let c = m.ink
        let enabled = kind == "ai" ? m.config.ai : m.config.webhook

        SurfaceCard(ink: c, padding: 15) {
            HStack {
                Text(m.t("可选服务集成", "Optional integrations"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(c.text)
                Spacer()
                if enabled {
                    SemanticPill(
                        text: m.t("已启用", "Enabled"),
                        foreground: c.verified,
                        background: c.verifiedSoft,
                        dot: true
                    )
                }
            }

            PulseSegmentedControl(
                ink: c,
                options: [
                    PulseSegmentOption(value: "ai", label: m.t("中文更新摘要", "Chinese summary"), icon: "sparkles"),
                    PulseSegmentOption(value: "webhook", label: "Webhook", icon: "paperplane"),
                ],
                selection: $kind,
                expand: true
            )
            .onChange(of: kind) {
                address = ""
                model = ""
                token = ""
            }

            if kind == "ai" {
                Text(
                    m.t(
                        "仅在手动点击摘要后发送公开版本说明。支持本机 Ollama 或自选 HTTPS Chat Completions 接口，可能产生费用。",
                        "Only release notes are sent on demand. Local Ollama or HTTPS Chat Completions. Charges may apply."
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(c.secondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    PulseTextField(
                        ink: c, placeholder: m.t("模型名（如 qwen2.5:7b）", "Model name"), text: $model, monospaced: true)
                    PulseButton(
                        ink: c,
                        title: m.t("填入本机 Ollama", "Use local Ollama"),
                        kind: .secondary,
                        size: .regular
                    ) {
                        address = "http://127.0.0.1:11434/api/generate"
                        token = ""
                    }
                }
            } else {
                Text(
                    m.t(
                        "启用后将符合通知策略的软件名、新版本和状态推送至指定 Webhook 地址。",
                        "Send app name, version, and status for eligible updates to your endpoint."
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(c.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            PulseTextField(ink: c, placeholder: "Endpoint URL", text: $address, secure: true, monospaced: true)
            PulseTextField(
                ink: c,
                placeholder: m.t("Bearer 令牌（选填）", "Bearer token (optional)"),
                text: $token,
                secure: true,
                monospaced: true
            )

            HStack(spacing: 8) {
                PulseButton(
                    ink: c,
                    title: m.t("保存到钥匙串并启用", "Save in Keychain & enable"),
                    icon: "key.fill",
                    kind: .primary,
                    size: .regular,
                    disabled: address.isEmpty || m.testing
                ) {
                    let service = kind
                    Task {
                        do {
                            try await Integrations.save(service, url: address.trimmed, token: token, model: model)
                            token = ""
                            address = ""
                            m.change { if service == "ai" { $0.ai = true } else { $0.webhook = true } }
                            m.message(m.t("已启用", "Enabled"))
                        } catch { m.fail(error) }
                    }
                }

                if enabled {
                    PulseButton(
                        ink: c,
                        title: m.t("关闭并删除凭据", "Disable & remove"),
                        kind: .danger,
                        size: .regular,
                        disabled: m.testing
                    ) {
                        let service = kind
                        m.change { if service == "ai" { $0.ai = false } else { $0.webhook = false } }
                        Task { do { try await Secrets.remove(service) } catch { m.fail(error) } }
                    }
                }
            }
        }
    }
}
