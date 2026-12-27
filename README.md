# PulseUpdate

[English](README_EN.md) · [产品方案](docs/PLAN.md) · [验收记录](docs/VERIFICATION.md) · [安全与恢复](SECURITY.md) · [规则说明](CONTRIBUTING.md)

macOS 14 及以上版本的软件更新与版本管理中心。原生菜单栏与命令行共享检测、历史和安装策略。当前版本 `v0.2.0`（Apple Silicon 与 Intel 通用版，已发布于 [GitHub Releases](https://github.com/Yueyuyu/PulseUpdate/releases)），采用本地临时签名，尚未进行 Apple Developer ID 公证。

## 第一次使用

1. 可从 [GitHub Releases](https://github.com/Yueyuyu/PulseUpdate/releases) 下载 `PulseUpdate-0.2.0-universal.dmg`（附 `SHA256SUMS.txt` 校验和）拖入 `/Applications`，或从本地构建目录打开 `dist/PulseUpdate.app`。首次启动只读本机应用元数据，跳过引导也能使用全部应用和搜索。因未公证，首次通过 DMG 打开如遇系统拦截，请在「系统设置 → 隐私与安全性」中确认放行。
2. 在「全部应用」或「我的关注」中管理关注软件与工具。支持开启 **「仅监控我的关注列表（专注清单）」**，让「更新中心」、后台定时检查与菜单栏只跟踪关注清单中的项目。按 ⌘R 或点「检查更新」访问相应的公开来源。内置目录覆盖常见桌面软件及 `CuaDriver`、`Antigravity Tools`、`Termius`、`WPS Office Global`、`uv`、`dbx-cli` 等，同时自动识别 Homebrew Cask、任意已关注的 Homebrew Formula、任意 npm 包（含 npx 缓存只读匹配）与 GitHub Monorepo 定向标签前缀（`gh:owner/repo#前缀`）；详情页「检测依据」还支持为任意本机应用绑定自定义 GitHub 或 Homebrew Cask 更新源。
3. 在「来源管理」查看失败、备用来源、版本不一致与上次成功时间。版本来自公开清单，商店地区、系统、架构及发布通道会影响结果。首屏仅列出确认有更新或新发布的项目。
4. 详情支持独立检查间隔、正式版或预发布、延迟天数、退出后提醒、指定时段、锁定与跳过。更新中心每行悬停或右键可一键忽略（暂停检查）或跳过当前版本，底部提示条支持即时撤销；若不想关注预装商店软件，可在「商店与官网渠道」标题栏或「设置 → 检查与通知」开启「忽略 Mac App Store 应用」（已星标应用除外），随时可在「全部应用 → 已暂停或锁定」实时查看与恢复。星标默认 30 分钟，普通应用每天一次。自动检查默认关闭，开启后由菜单栏常驻进程调度。睡眠、断网、低电量和限流会延后检查。
5. 「更新中心」按「可直接更新」与「商店与官网渠道」分段归类并仅在左侧导航保留单处待更新计数，顶部提供统一的「一键更新」或「安装已就绪」主操作，内置行内本地更新，覆盖官方可核验包（含散列/Ed25519）、官方签名直装（.dmg/.zip，支持多路并发分段下载、瞬时网络重试/断点续传、`ditto` 保留公证票据与 Apple 签名/公证核验）、官方发布页开源直装（严格校验官方仓库/域名来源、官方重定向白名单、GitHub SHA-256 摘要、Bundle ID 与 CPU 架构，来源不确定自动阻断）、Homebrew Cask/Formula、全局 npm CLI 及官方自更新 CLI（`uv`、`cua-driver`），并自动将 macOS 系统代理或自定义代理桥接至所有包管理器与 CLI 子进程；对来自 GitHub 的来源清晰展示 `GitHub` 标识（悬停查看仓库）。点击「更新」后，未运行的应用在下载与核验通过后直接自动备份旧版并完成原子替换，运行中的应用则安全暂存并提示「退出并安装」。「备份与恢复」专注管理已核验待安装包与替换留存的旧版回滚包，重要应用建议先核对数据兼容性和备份。
6. 「版本历史」记录首次发现、本机变化、组件、来源、问题与操作。外部升级只记录发现时间。查看「设置」可切换主题、语言和代理。⌘, 打开设置，⌘0 找回主窗口，⌘Q 完全退出。可选全局快捷键为 ⌃⌥U。

## 构建

需具备 Swift 6、macOS SDK 和系统命令行开发工具。核心无第三方运行时依赖。版本以 `VERSION` 为准，打包时同步 Swift 常量、界面、CLI、Info.plist 和安装包名称。

```sh
./scripts/test.sh
./scripts/build.sh debug
./scripts/build_universal.sh
./scripts/self_test.sh
./scripts/self_test.sh --online
```

调试版输出至 `dist/debug`。通用版位于 `dist`，包含应用、独立 CLI、通用 DMG 和 `SHA256SUMS.txt`。在线自检会访问公开元数据，并对本机的 Notion 运行只读升级计划。没有安装 Notion 的机器请使用离线自检及 `verify-recipes`。测试数据在构建缓存或系统临时目录，测试不允许替换真实软件。

默认用临时签名。`SIGN_IDENTITY` 可选择本机已配置的签名身份。可选开发证书脚本 `./scripts/setup_dev_cert.sh --generate` 只生成受口令保护的本地材料，手动选择是否导入。签名身份、证书与仓库发布流程相互独立。提供可信的 `RELEASE_REPO=owner/repo` 后，通用构建额外生成本地 Homebrew Cask 草稿。构建不创建仓库、不推送、不发布。

## 命令行

```sh
dist/pulseupdate scan --json
dist/pulseupdate check --json
dist/pulseupdate check --app com.openai.codex --early --json
dist/pulseupdate check --app notion.id
dist/pulseupdate upgrade --app notion.id --dry-run --json
dist/pulseupdate watch --once
dist/pulseupdate verify-recipes
dist/pulseupdate doctor
dist/pulseupdate history
dist/pulseupdate backups
dist/pulseupdate subscribe --app gh:owner/project
dist/pulseupdate subscribe --app gh:trycua/cua#cua-driver-rs-v
dist/pulseupdate subscribe --app npm:chrome-devtools-mcp
dist/pulseupdate subscribe --app brew:gh
dist/pulseupdate unsubscribe --app gh:owner/project
dist/pulseupdate export > settings-export.json
dist/pulseupdate import --file settings-export.json
```

`scan` 不联网，会在 PulseUpdate 自己的数据库记录版本观察并可返回带时间的历史结果。`check` 检测当前副本，`--app` 可指定 Bundle ID 或精确路径。`watch` 每分钟核对到期策略，终端输出结果，系统通知由 GUI 负责。`verify-recipes` 主动访问内置和本机已配置的来源，包括可选的公开通道。使用 `--data-dir` 隔离本地记录时禁止安装。JSON 的 `canStage` 表示严格独立通道可进入暂存，`upgradeMethod` 描述应用内支持的本地升级方式，均不代表已验证安装成功。

真实写操作与恢复条件见 [安全说明](SECURITY.md)。请先在自有测试环境验证开发版。应用内入口比直接运行写入命令更适合检查每一步。

## 数据与可选服务

- 默认目录为 `~/Library/Application Support/PulseUpdate`。`settings.json` 为版本化设置，`radar.sqlite` 存放本地缓存和历史，`vault` 保存应用包。事件最多保留 5,000 条，界面和 CLI 返回最近 500 条。缓存超过 48 小时会提示过期。
- 配置导入会备份原文件。导出剔除代理地址、远端规则信息与敏感授权，用户目录以 `~/` 表示。应用名、规则订阅和自定义路径仍可能属于隐私，分享前需审阅。密钥和 Webhook 地址只存本机钥匙串。
- 「设置 → 网络与来源」可启用本机 Ollama 或自选 HTTPS Chat Completions 服务。摘要仅在手动点击后发送公开更新说明，可能产生费用。Webhook 单独开启，只发送软件名、版本和检测状态。隐私模式会静音并禁用摘要。默认不上传遥测。
- 官方发布仓库为 `Yueyuyu/PulseUpdate`（默认未自动联网检查自身）。在「设置 → 网络与来源」填入该仓库后，可查询稳定版、前往发布页，并对照 `SHA256SUMS.txt` 校验下载的 DMG。应用不会热替换自身。
- 卸载前先关闭登录启动、删除可选凭据，确认不再需要备份后退出。移除应用不会自动删除历史数据。应用只修改自己的连接设置，不修改系统代理。

采用 [MIT](LICENSE) 许可证。第三方应用、图标和商标归各权利人所有。
