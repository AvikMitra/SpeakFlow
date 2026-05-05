import SwiftUI

extension Color {
    init?(hex: String) {
        var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        clean = clean.hasPrefix("#") ? String(clean.dropFirst()) : clean
        guard clean.count == 6 || clean.count == 8 else { return nil }
        let scanner = Scanner(string: clean)
        var hexValue: UInt64 = 0
        guard scanner.scanHexInt64(&hexValue) else { return nil }
        let r, g, b, a: Double
        if clean.count == 8 {
            r = Double((hexValue >> 24) & 0xFF) / 255
            g = Double((hexValue >> 16) & 0xFF) / 255
            b = Double((hexValue >> 8)  & 0xFF) / 255
            a = Double(hexValue & 0xFF) / 255
        } else {
            r = Double((hexValue >> 16) & 0xFF) / 255
            g = Double((hexValue >> 8)  & 0xFF) / 255
            b = Double(hexValue & 0xFF) / 255
            a = 1.0
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    func toHex() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0; var g: CGFloat = 0; var b: CGFloat = 0; var a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

extension Color {
    static let speakAccent   = Color(hex: "#FF6B35")!   // Vibrant orange
    static let speakBG       = Color(hex: "#0F0F14")!   // Near-black
    static let speakCard     = Color(hex: "#1A1A24")!   // Card bg
    static let speakSurface  = Color(hex: "#252535")!   // Elevated surface
    static let speakText     = Color(hex: "#F0EFFF")!   // Soft white text
    static let speakSubtext  = Color(hex: "#8B8BA0")!   // Muted text
    static let speakHighlight = Color(hex: "#FF6B35")!  // Word highlight = accent
}
