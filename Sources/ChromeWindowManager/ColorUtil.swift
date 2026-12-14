import AppKit
import SwiftUI

extension NSColor {
    /// "#RRGGBB" → NSColor
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255,
                  alpha: 1)
    }

    /// NSColor → "#RRGGBB"
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#888888" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    /// Chrome 在 Local State 里存的颜色是 ARGB 整数（可能是负数）。
    static func fromSkColor(_ value: Int64) -> NSColor {
        let v = UInt32(truncatingIfNeeded: value)
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: 1)
    }

    /// 菜单里用的小圆点。
    func dotImage(size: CGFloat = 10) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            self.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// 资料没设颜色时按顺序用的默认颜色。
let defaultPalette = ["#4285F4", "#EA4335", "#F9AB00", "#34A853", "#A142F4", "#E8710A", "#12A4AF", "#E52592"]
