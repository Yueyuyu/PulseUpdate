import AppKit
import SwiftUI

@MainActor enum Gallery {
    enum DrawError: Error { case render }
    static var iconSourceURL: URL?
    private static var cachedIcon: NSImage?
    private static var iconLoaded = false

    static var bundledIcon: NSImage? {
        if let override = iconSourceURL {
            return NSImage(contentsOf: override)
        }
        if !iconLoaded {
            iconLoaded = true
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png") {
                cachedIcon = NSImage(contentsOf: url)
            }
        }
        return cachedIcon
    }

    static func png<V: View>(_ view: V, size: CGSize, scale: CGFloat, at url: URL) throws {
        let content = view.frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = scale
        let width = Int(size.width * scale)
        let height = Int(size.height * scale)
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw DrawError.render }
        ctx.scaleBy(x: scale, y: scale)
        renderer.render(rasterizationScale: scale) { _, draw in draw(ctx) }
        guard let result = ctx.makeImage(),
            let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
        else { throw DrawError.render }
        try png.write(to: url, options: .atomic)
    }

    static func icons(_ dir: URL, source: URL? = nil) throws {
        iconSourceURL = source
        defer { iconSourceURL = nil }
        for n in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let name = "icon_\(n)x\(n)\(suffix).png"
                let side = CGFloat(n)
                let mark =
                    RadarMark()
                    .shadow(
                        color: Color.black.opacity(side >= 32 ? 0.22 : 0),
                        radius: side * 0.024,
                        y: side * 0.012
                    )
                    .padding(side * 0.092)
                try png(
                    mark, size: CGSize(width: side, height: side),
                    scale: CGFloat(scale), at: dir.appendingPathComponent(name))
            }
        }
    }

}
