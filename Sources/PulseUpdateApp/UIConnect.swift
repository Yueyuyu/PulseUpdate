import SwiftUI
import UpdateRadarCore

struct Connections: View {
    @EnvironmentObject var m: Desk
    @LocalState private var address = ""
    @LocalState private var token = ""
    @LocalState private var model = ""
    @LocalState private var kind = "ai"
    var body: some View {
        Surface {
            Text(m.t("可选服务", "Optional services")).font(.headline)
            Picker("", selection: $kind) {
                Text(m.t("中文更新摘要", "Chinese summary")).tag("ai")
                Text("Webhook").tag("webhook")
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of: kind) {
                    address = ""
                    model = ""
                    token = ""
                }
            if kind == "ai" {
                Text(
                    m.t(
                        "仅在点按摘要后发送公开版本说明。支持本机 Ollama 或自选的 HTTPS Chat Completions 接口，可能产生费用。",
                        "Only release notes are sent on demand. Local Ollama or HTTPS Chat Completions. Charges may apply."
                    )
                ).foregroundStyle(m.ink.secondary)
                Button(m.t("使用本机 Ollama", "Use local Ollama")) {
                    address = "http://127.0.0.1:11434/api/generate"
                    token = ""
                }
                TextField(m.t("模型名", "Model"), text: $model)
            } else {
                Text(
                    m.t("启用后将符合通知策略的软件名、新版本和状态发送给指定地址。", "Send app name, version and status for eligible updates.")
                ).foregroundStyle(m.ink.secondary)
            }
            SecureField("Endpoint URL", text: $address)
            SecureField(m.t("Bearer 令牌（选填）", "Bearer token (optional)"), text: $token)
            HStack {
                Button(m.t("保存到钥匙串并启用", "Save in Keychain & enable")) {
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
                }.disabled(address.isEmpty || m.testing)
                if kind == "ai" ? m.config.ai : m.config.webhook {
                    Button(m.t("关闭并删除凭据", "Disable and remove")) {
                        let service = kind
                        m.change { if service == "ai" { $0.ai = false } else { $0.webhook = false } }
                        Task { do { try await Secrets.remove(service) } catch { m.fail(error) } }
                    }.disabled(m.testing)
                }
            }
        }
    }
}
