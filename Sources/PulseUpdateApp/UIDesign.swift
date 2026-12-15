import AppKit
import SwiftUI
import UpdateRadarCore

typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
    init(rgb: Int, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255,
            opacity: opacity
        )
    }
}

struct Ink {
    let dark: Bool
    func color(_ light: Int, _ night: Int, opacity: Double = 1) -> Color {
        Color(rgb: dark ? night : light, opacity: opacity)
    }

    // Core Surfaces
    var canvas: Color { color(0xF7F8FB, 0x12151A) }
    var surface: Color { color(0xFFFFFF, 0x191D24) }
    var surfaceElevated: Color { color(0xFFFFFF, 0x20252E) }
    var surfaceSubtle: Color { color(0xEEF1F6, 0x222832) }
    var sidebarFallback: Color { color(0xF1F3F8, 0x161A20) }
    var sidebarOverlay: Color { color(0xF2F5FA, 0x151920, opacity: dark ? 0.72 : 0.62) }
    var inspectorGround: Color { color(0xFBFCFE, 0x151920) }

    // Typography
    var text: Color { color(0x111827, 0xF3F5F9) }
    var secondary: Color { color(0x5B6474, 0x9CA6B8) }
    var tertiary: Color { color(0x8A94A6, 0x6C7688) }

    // Borders & Dividers
    var line: Color { color(0xE5E8EF, 0x262C36) }
    var hairline: Color { color(0xDCE1EB, 0x2E3542) }
    var sidebarLine: Color { color(0xDFE4ED, 0x252B35) }
    var topRim: Color { Color.white.opacity(dark ? 0.06 : 0.85) }
    var cardShadow: Color { Color.black.opacity(dark ? 0.28 : 0.045) }

    // Brand Accent — Signal Cobalt
    var accent: Color { color(0x2563EB, 0x3B82F6) }
    var accentHover: Color { color(0x1D4ED8, 0x60A5FA) }
    var accentText: Color { color(0x1D4ED8, 0x7AB4FF) }
    var accentSoft: Color { color(0xE9F0FF, 0x1A2C4E) }
    var accentBorder: Color { color(0xBFD4FF, 0x29467A) }
    var onAccent: Color { .white }

    // Semantic Status
    var verified: Color { color(0x0D8A63, 0x34D399) }
    var verifiedSoft: Color { color(0xE6F6F0, 0x132E26) }
    var warning: Color { color(0xB86209, 0xFBBF24) }
    var warningSoft: Color { color(0xFEF3E2, 0x332512) }
    var danger: Color { color(0xDC2626, 0xF87171) }
    var dangerSoft: Color { color(0xFDECEC, 0x381A1D) }
    var star: Color { color(0xE08E00, 0xFBBF24) }

    // Scrim & Hover
    var hover: Color { color(0x0F172A, 0xFFFFFF, opacity: dark ? 0.055 : 0.042) }
    var pressed: Color { color(0x0F172A, 0xFFFFFF, opacity: dark ? 0.09 : 0.075) }
    var veil: Color { Color.black.opacity(dark ? 0.54 : 0.22) }
}

// MARK: - Native macOS Vibrancy

struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let dark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }
}

// MARK: - Refreshed Cobalt RadarMark Icon

struct RadarMark: View {
    var body: some View {
        Canvas { c, s in
            let u = s.width / 100
            c.scaleBy(x: u, y: u)
            let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
            let squircle = Path(roundedRect: rect, cornerRadius: 23.5, style: .continuous)

            // Deep Cobalt to Indigo metallic base
            c.fill(
                squircle,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(rgb: 0x4F8EF7),
                        Color(rgb: 0x2563EB),
                        Color(rgb: 0x1D42A8),
                    ]),
                    startPoint: CGPoint(x: 16, y: 0),
                    endPoint: CGPoint(x: 84, y: 100)
                )
            )

            // Soft top specular radial aura
            c.fill(
                squircle,
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0)]),
                    center: CGPoint(x: 34, y: 18),
                    startRadius: 2,
                    endRadius: 68
                )
            )

            // Subtle inner radar ring
            let innerHalo = Path(ellipseIn: CGRect(x: 14, y: 14, width: 72, height: 72))
            c.stroke(innerHalo, with: .color(.white.opacity(0.14)), lineWidth: 1.4)

            // Crisp update orbit arc + precision aligned arrow head
            let pen = StrokeStyle(lineWidth: 5.8, lineCap: .round, lineJoin: .round)
            let radius: CGFloat = 30.5
            let endDeg: CGFloat = -42
            let endRad = endDeg * .pi / 180
            let tip = CGPoint(x: 50 + radius * cos(endRad), y: 50 + radius * sin(endRad))

            var ring = Path()
            ring.addArc(
                center: CGPoint(x: 50, y: 50),
                radius: radius,
                startAngle: .degrees(36),
                endAngle: .degrees(Double(endDeg)),
                clockwise: false
            )
            ring.move(to: CGPoint(x: tip.x - 1.5, y: tip.y - 11.2))
            ring.addLine(to: tip)
            ring.addLine(to: CGPoint(x: tip.x - 11.4, y: tip.y + 0.8))
            c.stroke(ring, with: .color(.white), style: pen)

            // Precision ECG pulse waveform
            var wave = Path()
            wave.addLines([
                CGPoint(x: 29, y: 52),
                CGPoint(x: 40, y: 52),
                CGPoint(x: 47, y: 34),
                CGPoint(x: 55.5, y: 66),
                CGPoint(x: 63, y: 50),
                CGPoint(x: 78, y: 50),
            ])
            c.stroke(wave, with: .color(.white), style: pen)

            // Luminous emerald signal spark at pulse exit
            let spark = Path(ellipseIn: CGRect(x: 74.5, y: 46.5, width: 7, height: 7))
            c.fill(spark, with: .color(Color(rgb: 0x5EEAD4)))

            // Delicate outer rim highlight
            let rim = Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 22.5, style: .continuous)
            c.stroke(
                rim,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.36), Color.white.opacity(0.05)]),
                    startPoint: CGPoint(x: 50, y: 0),
                    endPoint: CGPoint(x: 50, y: 100)
                ),
                lineWidth: 1.2
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Unified Interactive Buttons

enum PulseButtonKind {
    case primary
    case secondary
    case subtle
    case ghost
    case verified
    case danger
}

enum PulseButtonSize {
    case small
    case regular
    case large

    var height: CGFloat {
        switch self {
        case .small: 26
        case .regular: 30
        case .large: 34
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: 12
        case .regular: 13
        case .large: 13.5
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: 10
        case .regular: 12
        case .large: 15
        }
    }

    var radius: CGFloat {
        switch self {
        case .small: 7
        case .regular: 8
        case .large: 9
        }
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.985 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct PulseButton: View {
    let ink: Ink
    let title: String
    var icon: String = ""
    var trailingIcon: String = ""
    var kind: PulseButtonKind = .secondary
    var size: PulseButtonSize = .regular
    var fullWidth: Bool = false
    var disabled: Bool = false
    var action: () -> Void

    @LocalState private var hovered = false

    private var foreground: Color {
        switch kind {
        case .primary: ink.onAccent
        case .secondary, .ghost: ink.text
        case .subtle: ink.accentText
        case .verified: ink.verified
        case .danger: ink.danger
        }
    }

    private var background: Color {
        switch kind {
        case .primary: hovered && !disabled ? ink.accentHover : ink.accent
        case .secondary: hovered && !disabled ? ink.surfaceSubtle : ink.surface
        case .subtle: hovered && !disabled ? ink.accentSoft.opacity(0.95) : ink.accentSoft
        case .ghost: hovered && !disabled ? ink.hover : .clear
        case .verified: hovered && !disabled ? ink.verifiedSoft.opacity(0.95) : ink.verifiedSoft
        case .danger: hovered && !disabled ? ink.dangerSoft.opacity(0.95) : ink.dangerSoft
        }
    }

    private var border: Color {
        switch kind {
        case .primary: Color.white.opacity(ink.dark ? 0.12 : 0.18)
        case .secondary: hovered && !disabled ? ink.tertiary.opacity(0.45) : ink.hairline
        case .subtle: ink.accentBorder.opacity(hovered && !disabled ? 0.85 : 0.55)
        case .ghost: .clear
        case .verified: ink.verified.opacity(0.24)
        case .danger: ink.danger.opacity(0.24)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if !icon.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: size.fontSize - 1, weight: .semibold))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: size.fontSize, weight: kind == .primary ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: !fullWidth, vertical: true)
                }
                if !trailingIcon.isEmpty {
                    Image(systemName: trailingIcon)
                        .font(.system(size: size.fontSize - 1, weight: .semibold))
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, size.horizontalPadding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: size.height)
            .background(background, in: RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .shadow(
                color: kind == .primary ? ink.accent.opacity(ink.dark ? 0.25 : 0.18) : .clear,
                radius: 4, y: 1.5
            )
        }
        .buttonStyle(Press())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .onHover { hovered = $0 }
    }
}

struct SymbolButton: View {
    let ink: Ink
    let sign: String
    let hint: String
    var active: Bool = false
    var activeColor: Color? = nil
    var size: CGFloat = 28
    var action: () -> Void
    @LocalState private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: sign)
                .font(.system(size: size * 0.48, weight: .medium))
                .foregroundStyle(active ? (activeColor ?? ink.star) : (over ? ink.text : ink.secondary))
                .frame(width: size, height: size)
                .background(
                    over ? ink.hover : .clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
        }
        .buttonStyle(Press())
        .help(hint)
        .accessibilityLabel(hint)
        .onHover { over = $0 }
    }
}

// MARK: - Segmented Control

struct PulseSegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var icon: String = ""
    var badge: Int = 0
    var id: Value { value }
}

struct PulseSegmentedControl<Value: Hashable>: View {
    let ink: Ink
    let options: [PulseSegmentOption<Value>]
    @Binding var selection: Value
    var expand: Bool = false
    var compact: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { item in
                let isSelected = selection == item.value
                Button {
                    if reduced {
                        selection = item.value
                    } else {
                        withAnimation(.easeOut(duration: 0.16)) { selection = item.value }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if !item.icon.isEmpty {
                            Image(systemName: item.icon)
                                .font(.system(size: compact ? 11 : 12, weight: .medium))
                        }
                        Text(item.label)
                            .font(.system(size: compact ? 12 : 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: !expand, vertical: true)
                        if item.badge > 0 {
                            Text("\(item.badge)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? ink.accentText : ink.secondary)
                        }
                    }
                    .foregroundStyle(isSelected ? ink.text : ink.secondary)
                    .padding(.horizontal, compact ? 10 : 12)
                    .frame(maxWidth: expand ? .infinity : nil)
                    .frame(height: compact ? 24 : 26)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: compact ? 6 : 7, style: .continuous)
                                .fill(ink.surfaceElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: compact ? 6 : 7, style: .continuous)
                                        .strokeBorder(ink.hairline.opacity(ink.dark ? 0.9 : 0.7), lineWidth: 0.75)
                                )
                                .shadow(color: ink.cardShadow, radius: 2, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(ink.surfaceSubtle, in: RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                .strokeBorder(ink.line.opacity(0.8), lineWidth: 0.75)
        )
    }
}

// MARK: - Inputs & Fields

struct PulseSearchField: View {
    let ink: Ink
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(focused ? ink.accent : ink.tertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(ink.text)
                .focused($focused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(ink.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(ink.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? ink.accent : ink.hairline, lineWidth: focused ? 1.5 : 1)
        )
    }
}

struct PulseTextField: View {
    let ink: Ink
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var monospaced: Bool = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: 13, design: monospaced ? .monospaced : .default))
        .foregroundStyle(ink.text)
        .focused($focused)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(ink.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? ink.accent : ink.hairline, lineWidth: focused ? 1.5 : 1)
        )
    }
}

struct PulseMenuOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

private final class MenuAnchorView: NSView {
    private var callbacks = [Int: () -> Void]()

    func showMenu(items: [(title: String, selected: Bool, action: () -> Void)], dark: Bool) {
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        callbacks.removeAll()
        for (idx, item) in items.enumerated() {
            let menuItem = NSMenuItem(title: item.title, action: #selector(pick(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.tag = idx
            menuItem.state = item.selected ? .on : .off
            callbacks[idx] = item.action
            menu.addItem(menuItem)
        }
        menu.minimumWidth = bounds.width
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }

    @objc private func pick(_ sender: NSMenuItem) {
        callbacks[sender.tag]?()
    }
}

private struct MenuAnchorRepresentable: NSViewRepresentable {
    let onReady: (MenuAnchorView) -> Void

    func makeNSView(context: Context) -> MenuAnchorView {
        let view = MenuAnchorView()
        DispatchQueue.main.async { onReady(view) }
        return view
    }

    func updateNSView(_ view: MenuAnchorView, context: Context) {}
}

struct PulseMenuPicker<Value: Hashable>: View {
    let ink: Ink
    let options: [PulseMenuOption<Value>]
    @Binding var selection: Value
    var width: CGFloat? = nil
    @LocalState private var hovered = false
    @LocalState private var anchor: MenuAnchorView?

    private var currentLabel: String {
        options.first(where: { $0.value == selection })?.label ?? ""
    }

    var body: some View {
        Button {
            anchor?.showMenu(
                items: options.map { option in
                    (
                        title: option.label,
                        selected: option.value == selection,
                        action: { selection = option.value }
                    )
                },
                dark: ink.dark
            )
        } label: {
            HStack(spacing: 6) {
                Text(currentLabel)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ink.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ink.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: 30)
            .background(
                hovered ? ink.surfaceSubtle : ink.surface,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hovered ? ink.tertiary.opacity(0.5) : ink.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .background(
            MenuAnchorRepresentable { view in
                if anchor !== view { anchor = view }
            }
        )
        .onHover { hovered = $0 }
    }
}

struct PrecisionStepper: View {
    let ink: Ink
    @Binding var value: Int
    let range: ClosedRange<Int>
    let display: String

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if value > range.lowerBound { value -= 1 }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .foregroundStyle(value > range.lowerBound ? ink.text : ink.tertiary)
            }
            .buttonStyle(.plain)
            .disabled(value <= range.lowerBound)

            Rectangle().fill(ink.line).frame(width: 1, height: 14)

            Text(display)
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(ink.text)
                .padding(.horizontal, 10)
                .frame(minWidth: 52)

            Rectangle().fill(ink.line).frame(width: 1, height: 14)

            Button {
                if value < range.upperBound { value += 1 }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .foregroundStyle(value < range.upperBound ? ink.text : ink.tertiary)
            }
            .buttonStyle(.plain)
            .disabled(value >= range.upperBound)
        }
        .background(ink.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(ink.hairline, lineWidth: 1)
        )
    }
}

// MARK: - Containers & Grouped macOS Settings

struct SurfaceCard<Content: View>: View {
    let ink: Ink
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(ink.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ink.hairline, lineWidth: 1)
        )
        .shadow(color: ink.cardShadow, radius: 5, y: 2)
    }
}

struct SettingsGroup<Content: View>: View {
    let ink: Ink
    var title: String = ""
    var footer: String = ""
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(ink.secondary)
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ink.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(ink.hairline, lineWidth: 1)
            )
            .shadow(color: ink.cardShadow, radius: 4, y: 1.5)
            if !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 12))
                    .foregroundStyle(ink.secondary)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingRow<Trailing: View>: View {
    let ink: Ink
    let title: String
    var subtitle: String = ""
    var divider: Bool = true
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ink.text)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                trailing()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            if divider {
                Rectangle()
                    .fill(ink.line)
                    .frame(height: 1)
                    .padding(.leading, 14)
            }
        }
    }
}

// MARK: - Semantic Indicators & Clean App Icon

struct SemanticPill: View {
    let text: String
    let foreground: Color
    let background: Color
    var dot: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if dot {
                Circle().fill(foreground).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct CleanAppIcon: View {
    @EnvironmentObject var m: Desk
    let f: Finding
    var size: CGFloat = 38

    var body: some View {
        Group {
            if let image = m.icons[f.id] {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: Color.black.opacity(m.ink.dark ? 0.32 : 0.1), radius: 2.5, y: 1.5)
            } else {
                let isSub = f.app.owner == .subscription
                let bg = isSub ? m.ink.accentSoft : m.ink.surfaceSubtle
                let fg = isSub ? m.ink.accentText : m.ink.secondary
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(bg)
                        .overlay(
                            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                                .strokeBorder(m.ink.hairline, lineWidth: 0.75)
                        )
                    Image(systemName: isSub ? "antenna.radiowaves.left.and.right" : "terminal")
                        .font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(fg)
                }
                .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }
}

struct EmptyStateView: View {
    let ink: Ink
    let icon: String
    let title: String
    let subtitle: String
    var actionTitle: String = ""
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(ink.accentSoft)
                    .frame(width: 52, height: 52)
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ink.accent)
            }
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ink.text)
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(ink.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
                .fixedSize(horizontal: false, vertical: true)
            if !actionTitle.isEmpty, let action {
                PulseButton(ink: ink, title: actionTitle, icon: "arrow.clockwise", kind: .primary, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 68)
    }
}

// MARK: - Date Formatting Helpers

enum DateFormatHelper {
    static func published(_ raw: String, zh: Bool) -> String {
        guard let date = parse(raw) else {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "—" : trimmed
        }
        let out = DateFormatter()
        out.locale = Locale(identifier: zh ? "zh_CN" : "en_US")
        out.dateStyle = .medium
        out.timeStyle = raw.trimmingCharacters(in: .whitespacesAndNewlines).count <= 10 ? .none : .short
        return out.string(from: date)
    }

    static func compactPublished(_ raw: String, zh: Bool) -> String {
        guard let date = parse(raw) else {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "—" : trimmed
        }
        let out = DateFormatter()
        out.locale = Locale(identifier: zh ? "zh_CN" : "en_US")
        out.setLocalizedDateFormatFromTemplate(zh ? "MdHm" : "MMMd")
        return out.string(from: date)
    }

    private static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        if let date = isoFrac.date(from: trimmed) ?? isoBasic.date(from: trimmed) { return date }
        let formats = [
            "yyyy-MM-dd",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "yyyy-MM-dd HH:mm:ss",
        ]
        for format in formats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = format
            if let d = df.date(from: trimmed) { return d }
        }
        return nil
    }

    static func stamp(_ date: Date, zh: Bool) -> String {
        let out = DateFormatter()
        out.locale = Locale(identifier: zh ? "zh_CN" : "en_US")
        out.dateStyle = .medium
        out.timeStyle = .short
        return out.string(from: date)
    }
}
