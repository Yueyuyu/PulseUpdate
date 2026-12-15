import AppKit
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
    init(rgb: Int) {
        self.init(
            .sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}

struct Ink {
    let dark: Bool
    func color(_ light: Int, _ night: Int) -> Color { Color(rgb: dark ? night : light) }
    var paper: Color { color(0xFFFFFF, 0x181D20) }
    var fog: Color { color(0xF0F5F4, 0x20292A) }
    var mist: Color { color(0xE9F2F0, 0x182627) }
    var text: Color { color(0x182526, 0xF2F6F5) }
    var secondary: Color { color(0x5B6A6C, 0xB1C1C1) }
    var line: Color { color(0xE5EAE9, 0x313B3D) }
    var sidebarLine: Color { color(0xDCE6E3, 0x344345) }
    var gray: Color { color(0xF4F6F6, 0x273032) }
    var green: Color { color(0x006F63, 0x68DAC4) }
    var fill: Color { color(0x00786B, 0x66D9C1) }
    var onFill: Color { color(0xFFFFFF, 0x0C332B) }
    var tint: Color { color(0xE3F5EF, 0x1B3935) }
    var selected: Color { color(0xCEEAE3, 0x214941) }
    var error: Color { color(0x995717, 0xF4BC74) }
    var alert: Color { color(0xFFF4E4, 0x3D3021) }
    var star: Color { color(0xE59A19, 0xF7BC52) }
    var veil: Color { Color.black.opacity(dark ? 0.46 : 0.16) }
}

struct RadarMark: View {
    var body: some View {
        Canvas { c, s in
            let u = s.width / 100
            c.scaleBy(x: u, y: u)
            let square = Path(
                roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100), cornerRadius: 25, style: .continuous)
            c.fill(
                square,
                with: .linearGradient(
                    Gradient(colors: [Color(rgb: 0x2CC6A2), Color(rgb: 0x008C78), Color(rgb: 0x00655E)]),
                    startPoint: CGPoint(x: 12, y: 0), endPoint: CGPoint(x: 85, y: 100)))
            let pen = StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
            var ring = Path()
            ring.addArc(
                center: CGPoint(x: 50, y: 50), radius: 32, startAngle: .degrees(40), endAngle: .degrees(320),
                clockwise: false)
            ring.addLine(to: CGPoint(x: 74.5, y: 16))
            ring.move(to: CGPoint(x: 74.5, y: 29.4))
            ring.addLine(to: CGPoint(x: 61, y: 29.4))
            c.stroke(ring, with: .color(.white), style: pen)
            var wave = Path()
            wave.addLines([
                CGPoint(x: 32, y: 53), CGPoint(x: 42, y: 53), CGPoint(x: 49, y: 36), CGPoint(x: 57, y: 66),
                CGPoint(x: 64, y: 50), CGPoint(x: 82, y: 50),
            ])
            c.stroke(wave, with: .color(.white), style: pen)
        }.aspectRatio(1, contentMode: .fit)
    }
}

struct Tides: View {
    let ink: Ink
    var body: some View {
        Canvas { c, s in
            for k in 0..<20 {
                let t = CGFloat(k) / 19
                var p = Path()
                p.move(to: CGPoint(x: -2, y: s.height * (0.55 - 0.38 * t)))
                p.addCurve(
                    to: CGPoint(x: s.width * 0.53, y: s.height * (0.37 + 0.24 * t)),
                    control1: CGPoint(x: s.width * 0.22, y: s.height * (0.62 - 0.44 * t)),
                    control2: CGPoint(x: s.width * 0.31, y: s.height * (0.42 + 0.15 * t)))
                p.addCurve(
                    to: CGPoint(x: s.width + 4, y: s.height * (0.87 - 0.65 * t)),
                    control1: CGPoint(x: s.width * 0.70, y: s.height * (0.31 + 0.35 * t)),
                    control2: CGPoint(x: s.width * 0.86, y: s.height * (0.52 + 0.05 * t)))
                c.stroke(p, with: .color(ink.fill.opacity(ink.dark ? 0.13 : 0.15)), lineWidth: 0.8)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.63 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? 0.984 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

enum Emphasis { case solid, subtle, gray }
struct ActionLabel: View {
    let ink: Ink
    let text: String
    var icon = ""
    var kind: Emphasis = .subtle
    var width: CGFloat? = nil
    var tall: CGFloat = 32
    @LocalState private var over = false
    var body: some View {
        HStack(spacing: 6) {
            if !icon.isEmpty { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
            Text(text).lineLimit(1).fixedSize()
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, width == nil ? 14 : 0)
        .frame(width: width, height: tall)
        .foregroundStyle(kind == .solid ? ink.onFill : kind == .gray ? ink.text : ink.green)
        .background(kind == .solid ? ink.fill : kind == .gray ? ink.gray : ink.tint, in: Capsule())
        .overlay(Capsule().fill(ink.green.opacity(over ? 0.09 : 0)))
        .onHover { over = $0 }
    }
}

struct SymbolButton: View {
    let ink: Ink
    let sign: String
    let hint: String
    var active: Bool = false
    var action: () -> Void
    @LocalState private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: sign).font(.system(size: 15, weight: .medium))
                .foregroundStyle(active ? ink.star : ink.secondary)
                .frame(width: 32, height: 32)
                .background(over ? ink.secondary.opacity(0.09) : .clear, in: Circle())
        }.help(hint).accessibilityLabel(hint)
            .onHover { over = $0 }
    }
}
