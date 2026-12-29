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

enum ToastTone: Equatable {
    case success
    case info
    case warning
    case error

    var symbolName: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.circle.fill"
        }
    }

    func tint(_ c: Ink) -> Color {
        switch self {
        case .success: c.verified
        case .info: c.accent
        case .warning: c.warning
        case .error: c.danger
        }
    }

    func border(_ c: Ink) -> Color {
        switch self {
        case .success, .info: c.hairline
        case .warning: c.warning.opacity(c.dark ? 0.45 : 0.32)
        case .error: c.danger.opacity(c.dark ? 0.48 : 0.34)
        }
    }
}

struct Ink {
    let dark: Bool
    func color(_ light: Int, _ night: Int, opacity: Double = 1) -> Color {
        Color(rgb: dark ? night : light, opacity: opacity)
    }

    // Core Surfaces — calm Sequoia-inspired neutral canvas & crisp elevated surfaces
    var canvas: Color { color(0xF5F6F8, 0x101216) }
    var surface: Color { color(0xFFFFFF, 0x171A20) }
    var surfaceElevated: Color { color(0xFFFFFF, 0x1E222A) }
    var surfaceSubtle: Color { color(0xECEEF2, 0x20242D) }
    var sidebarFallback: Color { color(0xEFEFF4, 0x14171D) }
    var sidebarOverlay: Color { color(0xF1F2F6, 0x14171D, opacity: dark ? 0.74 : 0.66) }
    var inspectorGround: Color { color(0xFAFAFC, 0x13161C) }

    // Typography
    var text: Color { color(0x11151C, 0xF1F4F8) }
    var secondary: Color { color(0x5E6675, 0x98A2B3) }
    var tertiary: Color { color(0x8C95A6, 0x697384) }

    // Borders & Dividers — whisper-quiet hairlines instead of heavy frames
    var line: Color { color(0xE8EAF0, 0x232833) }
    var hairline: Color { color(0xE1E4EC, 0x2A303C) }
    var sidebarLine: Color { color(0xE2E5ED, 0x222731) }
    var topRim: Color { Color.white.opacity(dark ? 0.06 : 0.88) }
    var cardShadow: Color { Color.black.opacity(dark ? 0.24 : 0.032) }

    // Brand Accent — Refined Signal Cobalt
    var accent: Color { color(0x2563EB, 0x4C8EFF) }
    var accentHover: Color { color(0x1D4ED8, 0x6BA1FF) }
    var accentText: Color { color(0x1D4ED8, 0x7EB4FF) }
    var accentSoft: Color { color(0xEAF1FF, 0x1A2B4C) }
    var accentBorder: Color { color(0xC7DBFF, 0x2A467A) }
    var onAccent: Color { .white }

    // Semantic Status
    var verified: Color { color(0x0E8A5F, 0x34D399) }
    var verifiedSolid: Color { color(0x0E8A5F, 0x10B981) }
    var verifiedSolidHover: Color { color(0x0A744F, 0x34D399) }
    var verifiedSoft: Color { color(0xE7F6F0, 0x132D24) }
    var warning: Color { color(0xB45B08, 0xF59E0B) }
    var warningSoft: Color { color(0xFEF5E7, 0x2F2312) }
    var danger: Color { color(0xDC2626, 0xF87171) }
    var dangerSoft: Color { color(0xFDECEC, 0x381A1D) }
    var star: Color { color(0xDDA000, 0xFBBF24) }

    // Scrim & Hover
    var hover: Color { color(0x0F172A, 0xFFFFFF, opacity: dark ? 0.05 : 0.036) }
    var pressed: Color { color(0x0F172A, 0xFFFFFF, opacity: dark ? 0.085 : 0.068) }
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

// MARK: - Sculpted Cobalt Radar Beacon App Icon

struct RadarMark: View {
    var body: some View {
        Group {
            if let img = Gallery.bundledIcon {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(1, contentMode: .fit)
            } else {
                fallbackCanvas
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var fallbackCanvas: some View {
        Canvas { c, s in
            let u = s.width / 100
            c.scaleBy(x: u, y: u)
            let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
            let squircle = Path(roundedRect: rect, cornerRadius: 23.5, style: .continuous)

            // 1. Deep Sapphire-to-Cobalt dimensional base
            c.fill(
                squircle,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(rgb: 0x3B82F6),
                        Color(rgb: 0x1D4ED8),
                        Color(rgb: 0x0F2259),
                    ]),
                    startPoint: CGPoint(x: 18, y: 0),
                    endPoint: CGPoint(x: 82, y: 100)
                )
            )

            // Soft top-left ambient lift
            c.fill(
                squircle,
                with: .radialGradient(
                    Gradient(colors: [Color(rgb: 0x93C5FD, opacity: 0.42), Color.clear]),
                    center: CGPoint(x: 28, y: 16),
                    startRadius: 2,
                    endRadius: 68
                )
            )

            // Subtle cyan energy glow behind center beacon
            c.fill(
                squircle,
                with: .radialGradient(
                    Gradient(colors: [Color(rgb: 0x38BDF8, opacity: 0.28), Color.clear]),
                    center: CGPoint(x: 52, y: 48),
                    startRadius: 4,
                    endRadius: 46
                )
            )

            // 2. Radar sweep beam sector (upper-right quadrant, clipped to outer radar disc)
            let outerRadius: CGFloat = 35.5
            let center = CGPoint(x: 50, y: 50)
            var sweep = Path()
            sweep.move(to: center)
            sweep.addArc(
                center: center,
                radius: outerRadius,
                startAngle: .degrees(-120),
                endAngle: .degrees(-28),
                clockwise: false
            )
            sweep.closeSubpath()
            c.fill(
                sweep,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(rgb: 0x5EEAD4, opacity: 0.34),
                        Color(rgb: 0x38BDF8, opacity: 0.14),
                        Color(rgb: 0x38BDF8, opacity: 0.0),
                    ]),
                    startPoint: CGPoint(x: 80, y: 28),
                    endPoint: CGPoint(x: 34, y: 20)
                )
            )

            // 3. Precision concentric orbital radar rings
            let outerRing = Path(
                ellipseIn: CGRect(
                    x: center.x - outerRadius, y: center.y - outerRadius,
                    width: outerRadius * 2, height: outerRadius * 2
                )
            )
            c.stroke(outerRing, with: .color(.white.opacity(0.22)), lineWidth: 1.5)

            let innerRadius: CGFloat = 23.5
            let innerRing = Path(
                ellipseIn: CGRect(
                    x: center.x - innerRadius, y: center.y - innerRadius,
                    width: innerRadius * 2, height: innerRadius * 2
                )
            )
            c.stroke(innerRing, with: .color(.white.opacity(0.16)), lineWidth: 1.3)

            // Subtle glowing radar highlight arc leading into the blip
            var leadArc = Path()
            leadArc.addArc(
                center: center,
                radius: outerRadius,
                startAngle: .degrees(-98),
                endAngle: .degrees(-30),
                clockwise: false
            )
            c.stroke(
                leadArc,
                with: .linearGradient(
                    Gradient(colors: [Color(rgb: 0x5EEAD4, opacity: 0.05), Color(rgb: 0x5EEAD4, opacity: 0.92)]),
                    startPoint: CGPoint(x: 42, y: 15),
                    endPoint: CGPoint(x: 81, y: 32)
                ),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
            )

            // 4. Sculpted floating upward update beacon arrow (with soft grounded shadow)
            let arrowColor = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [.white, Color(rgb: 0xE2EEFF)]),
                startPoint: CGPoint(x: 50, y: 24),
                endPoint: CGPoint(x: 50, y: 74)
            )
            let arrowStroke = StrokeStyle(lineWidth: 8.6, lineCap: .round, lineJoin: .round)

            var arrowPath = Path()
            // Vertical precision stem
            arrowPath.move(to: CGPoint(x: 50, y: 69))
            arrowPath.addLine(to: CGPoint(x: 50, y: 33))
            // Crisp ascending chevron head
            arrowPath.move(to: CGPoint(x: 33.5, y: 47.5))
            arrowPath.addLine(to: CGPoint(x: 50, y: 31))
            arrowPath.addLine(to: CGPoint(x: 66.5, y: 47.5))

            // Grounded shadow beneath floating arrow
            c.drawLayer { layer in
                layer.addFilter(.shadow(color: Color(rgb: 0x09163A, opacity: 0.45), radius: 5, x: 0, y: 3.5))
                layer.stroke(arrowPath, with: arrowColor, style: arrowStroke)
            }

            // Crisp horizontal launch baseline below arrow
            var pulseBase = Path()
            pulseBase.move(to: CGPoint(x: 37, y: 77))
            pulseBase.addLine(to: CGPoint(x: 63, y: 77))
            c.stroke(
                pulseBase,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(rgb: 0x5EEAD4, opacity: 0.35),
                        Color(rgb: 0x5EEAD4, opacity: 0.95),
                        Color(rgb: 0x5EEAD4, opacity: 0.35),
                    ]),
                    startPoint: CGPoint(x: 37, y: 77),
                    endPoint: CGPoint(x: 63, y: 77)
                ),
                style: StrokeStyle(lineWidth: 4.4, lineCap: .round)
            )

            // 5. Luminous radar detection blip on the upper-right orbit (-30 deg)
            let blipAngle: CGFloat = -30 * .pi / 180
            let blip = CGPoint(
                x: center.x + outerRadius * cos(blipAngle), y: center.y + outerRadius * sin(blipAngle))
            let blipHalo = Path(ellipseIn: CGRect(x: blip.x - 8.5, y: blip.y - 8.5, width: 17, height: 17))
            c.fill(
                blipHalo,
                with: .radialGradient(
                    Gradient(colors: [Color(rgb: 0x5EEAD4, opacity: 0.55), Color.clear]),
                    center: blip,
                    startRadius: 1,
                    endRadius: 8.5
                )
            )
            let blipDot = Path(ellipseIn: CGRect(x: blip.x - 4.3, y: blip.y - 4.3, width: 8.6, height: 8.6))
            c.fill(blipDot, with: .color(Color(rgb: 0x5EEAD4)))
            let blipCore = Path(ellipseIn: CGRect(x: blip.x - 2.1, y: blip.y - 2.1, width: 4.2, height: 4.2))
            c.fill(blipCore, with: .color(.white.opacity(0.92)))

            // 6. Crisp glass outer rim highlight
            let rim = Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 22.5, style: .continuous)
            c.stroke(
                rim,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.06)]),
                    startPoint: CGPoint(x: 50, y: 0),
                    endPoint: CGPoint(x: 50, y: 100)
                ),
                lineWidth: 1.3
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Unified Interactive Buttons

enum PulseButtonKind {
    case primary
    case ready
    case secondary
    case subtle
    case ghost
    case verified
    case danger
    case dangerSolid
}

enum PulseButtonSize {
    case small
    case regular
    case large

    var height: CGFloat {
        switch self {
        case .small: 27
        case .regular: 30
        case .large: 34
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: 12
        case .regular: 12.5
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
        case .small: 7.5
        case .regular: 8.5
        case .large: 9.5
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

struct PulseSpinner: View {
    let color: Color
    var size: CGFloat = 12
    var lineWidth: CGFloat = 1.75
    @LocalState private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.24), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduced else { return }
            spinning = false
            withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                spinning = true
            }
        }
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
    var fixedWidth: CGFloat? = nil
    var disabled: Bool = false
    var loading: Bool = false
    var action: () -> Void

    @LocalState private var hovered = false

    private var isInteractive: Bool { !disabled && !loading }

    private var foreground: Color {
        switch kind {
        case .primary, .ready, .dangerSolid: ink.onAccent
        case .secondary: ink.text.opacity(0.88)
        case .ghost: ink.secondary
        case .subtle: ink.accentText
        case .verified: ink.verified
        case .danger: ink.danger
        }
    }

    private var background: Color {
        switch kind {
        case .primary: hovered && isInteractive ? ink.accentHover : ink.accent
        case .ready: hovered && isInteractive ? ink.verifiedSolidHover : ink.verifiedSolid
        case .secondary: hovered && isInteractive ? ink.surfaceSubtle : ink.surface
        case .subtle:
            hovered && isInteractive ? ink.accentSoft.opacity(0.95) : ink.accentSoft.opacity(ink.dark ? 0.85 : 0.78)
        case .ghost: hovered && isInteractive ? ink.hover : .clear
        case .verified: hovered && isInteractive ? ink.verifiedSoft.opacity(0.95) : ink.verifiedSoft
        case .danger: hovered && isInteractive ? ink.dangerSoft.opacity(0.95) : ink.dangerSoft
        case .dangerSolid: hovered && isInteractive ? ink.danger.opacity(0.88) : ink.danger
        }
    }

    private var border: Color {
        switch kind {
        case .primary, .ready, .dangerSolid: Color.white.opacity(ink.dark ? 0.12 : 0.18)
        case .secondary: hovered && isInteractive ? ink.tertiary.opacity(0.42) : ink.line
        case .subtle: ink.accentBorder.opacity(hovered && isInteractive ? 0.8 : 0.45)
        case .ghost: .clear
        case .verified: ink.verified.opacity(0.22)
        case .danger: ink.danger.opacity(0.22)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if loading {
                    PulseSpinner(color: foreground, size: size == .small ? 11.5 : 13, lineWidth: 1.75)
                } else if !icon.isEmpty {
                    Image(systemName: icon)
                        .font(.system(size: size.fontSize - 1, weight: .semibold))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(
                            .system(
                                size: size.fontSize,
                                weight: (kind == .primary || kind == .ready || kind == .dangerSolid)
                                    ? .semibold : .medium
                            )
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: !fullWidth, vertical: true)
                }
                if !loading && !trailingIcon.isEmpty {
                    Image(systemName: trailingIcon)
                        .font(.system(size: size.fontSize - 1, weight: .semibold))
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, fixedWidth == nil ? size.horizontalPadding : 8)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(width: fixedWidth, height: size.height)
            .background(background, in: RoundedRectangle(cornerRadius: size.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .shadow(
                color: kind == .primary
                    ? ink.accent.opacity(ink.dark ? 0.24 : 0.16)
                    : (kind == .ready
                        ? ink.verifiedSolid.opacity(ink.dark ? 0.24 : 0.16)
                        : (kind == .dangerSolid ? ink.danger.opacity(ink.dark ? 0.24 : 0.16) : .clear)),
                radius: 4, y: 1.5
            )
        }
        .buttonStyle(Press())
        .disabled(!isInteractive)
        .opacity(disabled && !loading ? 0.45 : (loading ? 0.92 : 1))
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
    var loading: Bool = false
    var action: () -> Void
    @LocalState private var over = false

    var body: some View {
        Button(action: action) {
            Group {
                if loading {
                    PulseSpinner(color: ink.accent, size: size * 0.48, lineWidth: 1.75)
                } else {
                    Image(systemName: sign)
                        .font(.system(size: size * 0.48, weight: .medium))
                        .foregroundStyle(active ? (activeColor ?? ink.star) : (over ? ink.text : ink.secondary))
                }
            }
            .frame(width: size, height: size)
            .background(
                over && !loading ? ink.hover : .clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
        }
        .buttonStyle(Press())
        .disabled(loading)
        .help(hint)
        .accessibilityLabel(hint)
        .onHover { over = $0 }
    }
}

struct ActivityProgressBar: View {
    let ink: Ink
    var value: Double? = nil
    var tint: Color? = nil
    var height: CGFloat = 3
    var rounded: Bool = true
    @LocalState private var sweep = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let color = tint ?? ink.accent
        let corner = rounded ? height / 2 : 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(ink.surfaceSubtle)

                if let value, value > 0 {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(color)
                        .frame(width: max(height * 2, geo.size.width * min(1, max(0, value))))
                        .animation(reduced ? nil : .easeOut(duration: 0.22), value: value)
                } else {
                    let barWidth = max(44, geo.size.width * 0.28)
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.25), color, color.opacity(0.25)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barWidth)
                        .offset(x: sweep ? geo.size.width : -barWidth)
                        .onAppear {
                            guard !reduced else { return }
                            sweep = false
                            withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: false)) {
                                sweep = true
                            }
                        }
                }
            }
            .clipped()
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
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
    override var isFlipped: Bool { true }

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
        .background(ink.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(ink.line, lineWidth: 1)
        )
        .shadow(color: ink.cardShadow, radius: 4, y: 1.5)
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
            .background(ink.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(ink.line, lineWidth: 1)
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
    var actionIcon: String = "arrow.clockwise"
    var actionLoading: Bool = false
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
                PulseButton(
                    ink: ink, title: actionTitle, icon: actionIcon, kind: .primary, loading: actionLoading,
                    action: action
                )
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 68)
    }
}

// MARK: - Wrapping Flow Layout

struct WrapFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
            }
            x += size.width
            usedWidth = max(usedWidth, x)
            x += spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, usedWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + lineSpacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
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
