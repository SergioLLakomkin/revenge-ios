import SwiftUI

enum Theme {
    static let cyan = Color(red: 0.25, green: 0.85, blue: 1.0)
    static let violet = Color(red: 0.55, green: 0.40, blue: 1.0)
    static let blood = Color(red: 0.80, green: 0.06, blue: 0.10)
    static let pink = Color(red: 1.0, green: 0.25, blue: 0.6)
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.11), Color(red: 0.12, green: 0.07, blue: 0.20)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.violet.opacity(0.35), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 440)
            RadialGradient(colors: [Theme.blood.opacity(0.18), .clear], center: .topLeading, startRadius: 10, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

struct GlassModifier: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.05)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
    }
}

extension View {
    func glass(_ radius: CGFloat = 22) -> some View { modifier(GlassModifier(radius: radius)) }
}

func fmtTime(_ t: Double) -> String {
    guard t.isFinite, t >= 0 else { return "0:00" }
    let s = Int(t)
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// Лого «Revenge»: пульсирующее свечение и стекающая кровь, как в версии для ПК
struct DripLogo: View {
    private let text = "Revenge"
    private let fontSize: CGFloat = 44
    private let spec: [(Int, CGFloat, CGFloat, Double, Double)] = [
        (0, 0.2, 15, 7.6, -1), (2, 0.5, 23, 9.2, -4.2), (3, 0.46, 12, 6.4, -2.4),
        (4, 0.8, 19, 8.2, -6.1), (6, 0.52, 14, 7, -3.1)
    ]

    private func interp(_ pts: [(Double, CGFloat)], _ p: Double) -> CGFloat {
        for k in 1..<pts.count where p <= pts[k].0 {
            let (p0, v0) = pts[k - 1], (p1, v1) = pts[k]
            return v0 + (v1 - v0) * CGFloat((p - p0) / max(p1 - p0, 0.0001))
        }
        return pts.last!.1
    }

    var body: some View {
        let font = UIFont(name: "Gloock-Regular", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
        let chars = Array(text)
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let pulse = (1 - cos(2 * Double.pi * t / 5)) / 2
            Text(text)
                .font(.custom("Gloock-Regular", size: fontSize))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.35, blue: 0.42), Color(red: 0.82, green: 0.07, blue: 0.12), Color(red: 0.56, green: 0.04, blue: 0.09)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: Color(red: 1, green: 0.12, blue: 0.2).opacity(0.45 + 0.3 * pulse), radius: 12 + 10 * pulse)
                .fixedSize()
                .overlay(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        let sc = fontSize / 46
                        let y0 = font.ascender - 3
                        for (i, f, l0, per, delay) in spec where i < chars.count {
                            let prefix = String(chars[0..<i]) as NSString
                            let lw = String(chars[i]).size(withAttributes: [.font: font]).width
                            let x = prefix.size(withAttributes: [.font: font]).width + lw * f
                            let L = l0 * sc
                            var p = (t - delay).truncatingRemainder(dividingBy: per)
                            if p < 0 { p += per }
                            p /= per
                            let scale = interp([(0, 0.15), (0.7, 1), (0.85, 0.45), (1, 0.15)], p)
                            let dy = interp([(0, -0.85 * L), (0.7, 0), (0.84, 34 * sc), (0.85, -0.55 * L), (1, -0.85 * L)], p)
                            let op = interp([(0, 1), (0.7, 1), (0.84, 0), (0.85, 0), (1, 1)], p)
                            let red = Color(red: 0.82, green: 0.07, blue: 0.12)
                            let stem = CGRect(x: x - 1.2 * sc, y: y0, width: 2.4 * sc, height: L * scale)
                            ctx.fill(Path(roundedRect: stem, cornerRadius: 1.2 * sc), with: .color(red))
                            let r = 3.2 * sc
                            let drop = CGRect(x: x - r, y: y0 + L + dy - r, width: r * 2, height: r * 2)
                            ctx.fill(Path(ellipseIn: drop), with: .color(red.opacity(Double(op))))
                        }
                    }
                    .frame(width: width, height: font.lineHeight + 40)
                    .allowsHitTesting(false)
                }
        }
        .frame(width: width, height: font.lineHeight + 14, alignment: .topLeading)
    }
}
