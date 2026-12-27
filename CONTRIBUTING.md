# 贡献规则与验证

内置来源及安装身份见 `Sources/UpdateRadarCore/Catalog.swift`。优先使用厂商公开元数据，禁止用网页中第一个版本号推断客户端版本。每个变体独立匹配 Bundle ID、架构、区域与通道。提交时提供脱敏的成功、空结果、失败和版本回退样本。

本地可在应用数据目录建立 `recipes/<bundle>.yaml`。参考 [最小示例](recipes/com.example.reader.yaml)。只接受单层标量子集，文件名与 `bundle` 一致。支持 `json_path`、`regex_page`、`redirect_header`、`github_release`、`github_tag`、`sparkle_appcast`、`electron`、`brew_cask`、`brew` 和 `npm`。`field` 用于点分隔 JSON 路径、网页版本之前的固定文字，或 GitHub Monorepo 的标签前缀（如 `cua-driver-rs-v`）。拒绝脚本、动态正则、其他授权字段。也可使用以 Bundle ID 为键的 `recipes.json`（或在界面详情页直接绑定自定义来源）。本地 YAML 优先于 JSON 和扩展包。添加扩展不能提高安装权限。已有内置来源会继续展示，冲突时禁止安装。

远端同步默认关闭。仅在知道独立渠道提供的 Ed25519 公钥时启用。外层 JSON 含 Base64 的 `payload` 和 `signature`，后者对原始 payload 字节签名。内容为 JSON 对象，含递增整数 `revision`、ISO 8601 格式 `expires`、`rules` 字典、`revoked` 列表。每条规则含 `name`、`page`、`kind`、`source` 和可选 `field`。撤销只影响扩展映射，内置安装权限修改需发布新版程序。签名失败保留仍在有效期内的旧规则。`pulseupdate sync-rules` 可手动同步。

运行 `./scripts/test.sh`、`./scripts/build_universal.sh`、`./scripts/self_test.sh`。在线验证时使用独立 `--data-dir`。不要用真实第三方应用测试写操作。CI 仅做构建与验证，公开源巡检每天单独运行。
