import AppKit
import SwiftUI
import UpdateRadarCore

// MARK: - Unified Custom Modal Backdrop & Card Container

struct PulseModalShell<Content: View>: View {
    let ink: Ink
    var width: CGFloat = 432
    var onDismiss: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            ink.veil
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 16) {
                content()
            }
            .padding(22)
            .frame(width: width, alignment: .leading)
            .background(ink.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(ink.hairline, lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17.5, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [ink.topRim, .clear],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 1
                    )
                    .padding(0.5)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(ink.dark ? 0.56 : 0.18), radius: 30, y: 12)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

private struct ModalAppBadgeIcon: View {
    @EnvironmentObject var m: Desk
    let app: App
    let badgeSymbol: String
    let badgeColor: Color

    private var iconImage: NSImage? {
        if let cached = m.icons[app.path] { return cached }
        guard !app.path.isEmpty, FileManager.default.fileExists(atPath: app.path) else { return nil }
        return NSWorkspace.shared.icon(forFile: app.path)
    }

    var body: some View {
        let c = m.ink
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let img = iconImage {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 46, height: 46)
                        .shadow(color: Color.black.opacity(c.dark ? 0.32 : 0.12), radius: 3, y: 1.5)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(c.accentSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(c.accentBorder, lineWidth: 1)
                            )
                        Image(systemName: "app.badge.checkmark")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(c.accent)
                    }
                    .frame(width: 46, height: 46)
                }
            }

            ZStack {
                Circle()
                    .fill(c.surface)
                    .frame(width: 21, height: 21)
                Circle()
                    .fill(badgeColor)
                    .frame(width: 17, height: 17)
                Image(systemName: badgeSymbol)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .offset(x: 3, y: 3)
        }
        .frame(width: 48, height: 48)
    }
}

// MARK: - 1. Install Confirmation Modal

struct InstallConfirmModal: View {
    @EnvironmentObject var m: Desk
    let backup: Backup
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        let c = m.ink
        PulseModalShell(ink: c, width: 452, onDismiss: onCancel) {
            HStack(alignment: .top, spacing: 13) {
                ModalAppBadgeIcon(app: backup.app, badgeSymbol: "checkmark", badgeColor: c.verifiedSolid)

                VStack(alignment: .leading, spacing: 4) {
                    Text(m.t("确认本地安装", "Confirm installation"))
                        .font(.system(size: 16.5, weight: .bold))
                        .tracking(-0.2)
                        .foregroundStyle(c.text)

                    HStack(spacing: 7) {
                        let isSigned = !backup.replacement.team.isEmpty
                        Text(backup.app.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                        SemanticPill(
                            text: isSigned
                                ? m.t("签名与公证已核验", "Verified & notarized")
                                : m.t("官方发布源已核验", "Official release verified"),
                            foreground: c.verified,
                            background: c.verifiedSoft,
                            dot: true
                        )
                    }
                }

                Spacer(minLength: 4)

                SymbolButton(ink: c, sign: "xmark", hint: m.t("关闭", "Close"), size: 26) {
                    onCancel()
                }
            }

            // Structured version & path comparison card
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(m.t("当前版本", "Current"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.app.version.isEmpty ? "—" : backup.app.version)
                            .font(.system(size: 14.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(c.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    ZStack {
                        Circle()
                            .fill(c.accentSoft)
                            .frame(width: 24, height: 24)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(c.accent)
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(m.t("安装版本", "New version"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.replacement.version)
                            .font(.system(size: 14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(c.accentText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    Spacer(minLength: 6)

                    if backup.bytes > 0 {
                        VStack(alignment: .trailing, spacing: 2.5) {
                            Text(m.t("应用包大小", "Bundle size"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(c.tertiary)
                            Text(ByteCountFormatter.string(fromByteCount: backup.bytes, countStyle: .file))
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(c.secondary)
                        }
                        .fixedSize()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if !m.config.privacy {
                    Rectangle().fill(c.line).frame(height: 1)

                    HStack(spacing: 7) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.app.path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .help(backup.app.path)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
            }
            .background(
                c.surfaceSubtle.opacity(c.dark ? 0.82 : 0.72),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(c.line, lineWidth: 1)
            )

            // Scannable safety checklist
            VStack(alignment: .leading, spacing: 8) {
                let isSigned = !backup.replacement.team.isEmpty
                modalFact(
                    icon: "checkmark.shield.fill",
                    tint: c.verified,
                    text: isSigned
                        ? m.t(
                            "已通过官方签名、Team ID 与 Apple 公证核验",
                            "Passed official signature, Team ID & Apple notarization checks")
                        : m.t(
                            "已核验官方发布页来源、SHA-256 摘要、Bundle ID 与系统架构（无 Apple 公证）",
                            "Verified official release origin, SHA-256 digest, Bundle ID & CPU architecture (unsigned)"
                        )
                )
                modalFact(
                    icon: "arrow.uturn.backward.circle.fill",
                    tint: c.accent,
                    text: m.t(
                        "原子替换应用包，旧版自动保留在「备份与恢复」，不修改用户数据",
                        "Swaps the app bundle atomically and keeps the previous copy in Backups without touching user data"
                    )
                )
            }
            .padding(.horizontal, 2)

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 9) {
                Spacer()
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .secondary, size: .regular) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                PulseButton(
                    ink: c,
                    title: m.t("确认安装", "Install now"),
                    icon: "checkmark.circle.fill",
                    kind: .ready,
                    size: .regular
                ) {
                    onConfirm()
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("confirmInstall")
            }
        }
    }

    private func modalFact(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(m.ink.secondary)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 2. Restore Backup Confirmation Modal

struct RestoreConfirmModal: View {
    @EnvironmentObject var m: Desk
    let backup: Backup
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        let c = m.ink
        PulseModalShell(ink: c, width: 432, onDismiss: onCancel) {
            HStack(alignment: .top, spacing: 13) {
                ModalAppBadgeIcon(app: backup.app, badgeSymbol: "arrow.uturn.backward", badgeColor: c.warning)

                VStack(alignment: .leading, spacing: 4) {
                    Text(m.t("确认恢复旧版应用包", "Restore previous version"))
                        .font(.system(size: 16.5, weight: .bold))
                        .tracking(-0.2)
                        .foregroundStyle(c.text)

                    HStack(spacing: 7) {
                        Text(backup.app.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                        SemanticPill(
                            text: m.t("原子回滚", "Atomic rollback"),
                            foreground: c.warning,
                            background: c.warningSoft,
                            dot: true
                        )
                    }
                }

                Spacer(minLength: 4)

                SymbolButton(ink: c, sign: "xmark", hint: m.t("关闭", "Close"), size: 26) {
                    onCancel()
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(m.t("当前新版", "Current"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.replacement.version)
                            .font(.system(size: 14.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(c.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    ZStack {
                        Circle()
                            .fill(c.warningSoft)
                            .frame(width: 24, height: 24)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(c.warning)
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(m.t("恢复至旧版", "Restore to"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.app.version)
                            .font(.system(size: 14.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(c.warning)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if !m.config.privacy {
                    Rectangle().fill(c.line).frame(height: 1)

                    HStack(spacing: 7) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(c.tertiary)
                        Text(backup.app.path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(c.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
            }
            .background(
                c.surfaceSubtle.opacity(c.dark ? 0.82 : 0.72),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(c.line, lineWidth: 1)
            )

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(c.warning)
                    .padding(.top, 1)
                Text(
                    m.t(
                        "仅交换应用包本体，无法撤销新版启动后已执行的用户数据或配置迁移。",
                        "Only the app bundle is restored. Data or preference migrations already performed by the newer version cannot be reversed."
                    )
                )
                .font(.system(size: 12.5))
                .foregroundStyle(c.text)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(c.warningSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(c.warning.opacity(0.24), lineWidth: 1)
            )

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 9) {
                Spacer()
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .secondary, size: .regular) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                PulseButton(
                    ink: c,
                    title: m.t("恢复旧包", "Restore bundle"),
                    icon: "arrow.uturn.backward",
                    kind: .primary,
                    size: .regular
                ) {
                    onConfirm()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: - 3. Delete Backups Confirmation Modal

struct DeleteBackupsModal: View {
    @EnvironmentObject var m: Desk
    let backups: [Backup]
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var totalBytes: Int64 { backups.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        let c = m.ink
        PulseModalShell(ink: c, width: 420, onDismiss: onCancel) {
            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(c.dangerSoft)
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(c.danger.opacity(0.22), lineWidth: 1)
                        )
                    Image(systemName: "trash.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(c.danger)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        backups.count == 1
                            ? m.t("确认删除本地备份", "Delete local backup")
                            : m.t("确认删除 \(backups.count) 项本地备份", "Delete \(backups.count) local backups")
                    )
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(c.text)

                    Text(
                        m.t(
                            "永久删除后将释放 \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)) 空间，无法撤销。",
                            "Permanently removes the selected bundles and frees \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)). This cannot be undone."
                        )
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(c.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                SymbolButton(ink: c, sign: "xmark", hint: m.t("关闭", "Close"), size: 26) {
                    onCancel()
                }
            }

            let listBody = VStack(spacing: 0) {
                ForEach(Array(backups.enumerated()), id: \.element.id) { idx, b in
                    HStack(spacing: 10) {
                        Text(b.app.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(c.text)
                            .lineLimit(1)
                        Text(b.state == "staged" ? b.replacement.version : b.app.version)
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(c.secondary)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: b.bytes, countStyle: .file))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(c.tertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)

                    if idx < backups.count - 1 {
                        Rectangle().fill(c.line).frame(height: 1).padding(.leading, 12)
                    }
                }
            }

            Group {
                if backups.count > 4 {
                    ScrollView { listBody }.frame(height: 156)
                } else {
                    listBody
                }
            }
            .background(
                c.surfaceSubtle.opacity(c.dark ? 0.82 : 0.72),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(c.line, lineWidth: 1)
            )

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 9) {
                Spacer()
                PulseButton(ink: c, title: m.t("取消", "Cancel"), kind: .secondary, size: .regular) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                PulseButton(
                    ink: c,
                    title: m.t("确认删除", "Delete"),
                    icon: "trash",
                    kind: .dangerSolid,
                    size: .regular
                ) {
                    onConfirm()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: - 4. Attention / Error Notice Modal

struct AttentionModal: View {
    @EnvironmentObject var m: Desk
    let message: String
    let actionTitle: String
    let actionURL: URL?
    let onDismiss: () -> Void
    let onAction: () -> Void

    var body: some View {
        let c = m.ink
        let isSettingsGuide = actionURL != nil
        PulseModalShell(ink: c, width: 408, onDismiss: onDismiss) {
            HStack(alignment: .top, spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSettingsGuide ? c.accentSoft : c.warningSoft)
                        .frame(width: 42, height: 42)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    (isSettingsGuide ? c.accent : c.warning).opacity(0.24), lineWidth: 1)
                        )
                    Image(systemName: isSettingsGuide ? "gearshape.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isSettingsGuide ? c.accent : c.warning)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(m.t("需要处理", "Attention"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(c.text)

                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(c.secondary)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)
            }

            Rectangle().fill(c.line).frame(height: 1)

            HStack(spacing: 9) {
                Spacer()
                if !actionTitle.isEmpty, actionURL != nil {
                    PulseButton(ink: c, title: m.t("稍后", "Later"), kind: .secondary, size: .regular) {
                        onDismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    PulseButton(
                        ink: c,
                        title: actionTitle,
                        trailingIcon: "arrow.up.right",
                        kind: .primary,
                        size: .regular
                    ) {
                        onAction()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    PulseButton(ink: c, title: m.t("知道了", "OK"), kind: .primary, size: .regular) {
                        onDismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}
