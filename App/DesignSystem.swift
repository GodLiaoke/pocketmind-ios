import SwiftUI

/// Tailwind-inspired design tokens for a clean white theme.
/// (Tailwind itself is a web CSS framework; here the same palette, spacing
/// and radius scale are expressed as native SwiftUI tokens.)
enum TW {
    // zinc / slate neutrals
    static let white = Color.white
    static let zinc50 = Color(red: 0.984, green: 0.984, blue: 0.988)
    static let zinc100 = Color(red: 0.957, green: 0.957, blue: 0.965)
    static let zinc200 = Color(red: 0.894, green: 0.894, blue: 0.914)
    static let zinc300 = Color(red: 0.827, green: 0.827, blue: 0.859)
    static let zinc400 = Color(red: 0.631, green: 0.631, blue: 0.667)
    static let zinc500 = Color(red: 0.443, green: 0.443, blue: 0.478)
    static let zinc700 = Color(red: 0.247, green: 0.247, blue: 0.275)
    static let zinc900 = Color(red: 0.094, green: 0.094, blue: 0.106)

    // sky / blue accents
    static let sky50 = Color(red: 0.941, green: 0.976, blue: 1.0)
    static let sky100 = Color(red: 0.878, green: 0.949, blue: 0.996)
    static let sky500 = Color(red: 0.055, green: 0.647, blue: 0.914)
    static let sky600 = Color(red: 0.008, green: 0.518, blue: 0.780)
    static let blue600 = Color(red: 0.145, green: 0.388, blue: 0.922)
    static let emerald500 = Color(red: 0.063, green: 0.725, blue: 0.506)
    static let rose500 = Color(red: 0.957, green: 0.247, blue: 0.369)

    // spacing scale (Tailwind: 1 = 4pt)
    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space5: CGFloat = 20
    static let space6: CGFloat = 24
    static let space8: CGFloat = 32

    // radius scale
    static let radiusLg: CGFloat = 12
    static let radiusXl: CGFloat = 16
    static let radius2Xl: CGFloat = 20
    static let radius3Xl: CGFloat = 28
}

extension View {
    /// Tailwind `bg-white border border-zinc-200 rounded-3xl shadow-sm`
    func twCard(radius: CGFloat = TW.radius3Xl) -> some View {
        self
            .background(TW.white, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(TW.zinc200, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.05), radius: 12, x: 0, y: 4)
    }

    /// Native iOS 26 Liquid Glass for floating controls.
    /// Deployment target is iOS 26, so no availability fallback is needed.
    func liquidGlass(cornerRadius: CGFloat = 24, tint: Color? = nil, interactive: Bool = true) -> some View {
        let glass: Glass = tint.map { Glass.regular.tint($0).interactive(interactive) }
            ?? Glass.regular.interactive(interactive)
        return self.glassEffect(
            glass,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}
