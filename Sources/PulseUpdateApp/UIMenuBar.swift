import AppKit
import SwiftUI
import UpdateRadarCore

struct MenuBarPopover: View {
    @EnvironmentObject var m: Desk
    let onOpenMain: () -> Void
    let onSelectApp: (String) -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    private var visibleUpdates: [Finding] {
        m.updates
            .filter { !m.config.focus || m.config.watched($0.app) }
            .sorted { m.config.watched($0.app) && !m.config.watched($1.app) }
    }

    var body: some View {
        let c = m.ink
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                RadarMark()
                    .frame(width: 26, height: 26)
                    .shadow(color: c.accent.opacity(c.dark ? 0.3 : 0.2), radius: 4, y: 1.5)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("PulseUpdate")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(c.text)
                    Text(statusSubtitle)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(m.hasLiveActivity ? c.accentText : c.secondary)
                        .lineLimit(1)
                }

                Spacer()

                SymbolButton(
                    ink: c,
                    sign: "arrow.clockwise",
                    hint: m.t("立即检查", "Check now"),
                    size: 26,
                    loading: m.busy
                ) {
                    m.refresh(online: true)
                }

                SymbolButton(
                    ink: c,
                    sign: "macwindow",
                    hint: m.t("打开主窗口", "Open main window"),
                    size: 26
                ) {
                    onOpenMain()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(c.surface)

            Rectangle().fill(c.line).frame(height: 1)

            // Body Content
            if m.config.privacy {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(c.secondary)
                    Text(m.t("隐私模式已开启", "Privacy mode active"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(c.text)
                    Text(m.t("菜单栏已隐藏应用更新列表，打开主窗口查看详情。", "App list hidden in menu bar. Open PulseUpdate to view."))
                        .font(.system(size: 12))
                        .foregroundStyle(c.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
            } else if visibleUpdates.isEmpty {
                VStack(spacing: 8) {
                    Image(
                        systemName: m.lastCheck == nil ? "antenna.radiowaves.left.and.right" : "checkmark.seal.fill"
                    )
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(m.lastCheck == nil ? c.accent : c.verified)
                    Text(
                        m.lastCheck == nil
                            ? m.t("尚未联网检查", "Not checked online yet")
                            : m.t("所有关注应用均已最新", "All watched apps up to date")
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(c.text)
                    if let checked = m.lastCheck {
                        Text(m.t("上次检查 ", "Checked ") + DateFormatHelper.stamp(checked, zh: m.zh))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(c.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
            } else {
                VStack(spacing: 2) {
                    ForEach(visibleUpdates.prefix(6)) { f in
                        PopoverAppRow(f: f) {
                            onSelectApp(f.id)
                        }
                    }

                    if visibleUpdates.count > 6 {
                        Button(action: onOpenMain) {
                            HStack {
                                Text(
                                    m.t(
                                        "查看全部 \(visibleUpdates.count) 项更新",
                                        "View all \(visibleUpdates.count) updates")
                                )
                                .font(.system(size: 12, weight: .medium))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(c.accentText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            if !m.issues.isEmpty && !m.config.privacy {
                Rectangle().fill(c.line).frame(height: 1)
                Button {
                    m.go(.sources)
                    onOpenMain()
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(c.warning).frame(width: 5.5, height: 5.5)
                        Text(m.t("\(m.issues.count) 项来源待查", "\(m.issues.count) source notices"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(c.secondary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(c.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7.5)
                    .background(c.surfaceSubtle.opacity(0.6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(c.line).frame(height: 1)

            // Footer Quick Controls
            HStack(spacing: 6) {
                Button {
                    m.change { $0.focus.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: m.config.focus ? "moon.fill" : "moon")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(m.config.focus ? m.t("仅星标", "Starred") : m.t("专注", "Focus"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(m.config.focus ? c.accentText : c.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(
                        m.config.focus ? c.accentSoft : c.surfaceSubtle,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                SymbolButton(ink: c, sign: "gearshape", hint: m.t("设置…", "Settings…"), size: 26) {
                    onOpenSettings()
                }
                SymbolButton(ink: c, sign: "power", hint: m.t("退出 PulseUpdate", "Quit PulseUpdate"), size: 26) {
                    onQuit()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(c.surface)
        }
        .frame(width: 356)
        .fixedSize(horizontal: false, vertical: true)
        .background(c.canvas)
        .foregroundStyle(c.text)
        .environment(\.colorScheme, m.night ? .dark : .light)
        .tint(c.accent)
    }

    private var statusSubtitle: String {
        if m.installing {
            return m.t("正在安装 \(m.installingName)…", "Installing \(m.installingName)…")
        }
        if m.quittingAppId != nil {
            return m.t("正在退出 \(m.quittingAppName)…", "Quitting \(m.quittingAppName)…")
        }
        if m.active != nil {
            return m.t("正在更新 \(m.activeAppName)…", "Updating \(m.activeAppName)…")
        }
        if m.busy {
            if m.scanTotal > 1 {
                return m.t(
                    "正在检查更新（\(m.scanCompleted)/\(m.scanTotal)）…", "Checking (\(m.scanCompleted)/\(m.scanTotal))…")
            }
            return m.t("正在检查更新…", "Checking for updates…")
        }
        if m.config.privacy { return m.t("隐私模式", "Privacy mode") }
        let n = visibleUpdates.count
        if n == 0 { return m.t("无待处理更新", "Up to date") }
        return m.t("发现 \(n) 项可更新", "\(n) updates available")
    }
}

private struct PopoverAppRow: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    let action: () -> Void
    @LocalState private var hovered = false

    var body: some View {
        let c = m.ink
        let starred = m.config.watched(f.app)

        Button(action: action) {
            HStack(spacing: 10) {
                CleanAppIcon(f: f, size: 26)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(f.app.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(c.text)
                            .lineLimit(1)
                        if starred {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(c.star)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(f.app.version.isEmpty ? "—" : f.app.version)
                            .foregroundStyle(c.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(c.tertiary)
                        Text(f.release?.version ?? "")
                            .foregroundStyle(c.accentText)
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                if f.upgradeMethod.isLocalInstall {
                    SemanticPill(
                        text: m.t("可更新", "Update"),
                        foreground: c.verified,
                        background: c.verifiedSoft
                    )
                } else if f.upgradeMethod.isDownloadOnly {
                    SemanticPill(
                        text: m.t("可下载", "Download"),
                        foreground: c.accentText,
                        background: c.accentSoft
                    )
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(c.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(hovered ? c.surface : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hovered ? c.hairline : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
