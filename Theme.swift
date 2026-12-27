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
