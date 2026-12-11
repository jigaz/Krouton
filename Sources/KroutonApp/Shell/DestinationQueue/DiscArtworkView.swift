import SwiftUI

struct DiscArtworkView: View {
    let mediaType: String
    let isMediaPresent: Bool
    let isErasable: Bool
    let isBlank: Bool

    var discPalette: [Color] {
        let u = mediaType.uppercased()
        if !isMediaPresent { return [Color.secondary.opacity(0.25), Color.secondary.opacity(0.10), Color.secondary.opacity(0.25)] }
        if u.contains("MDISC") || u.contains("M-DISC") { return [Color(white: 0.72), Color(white: 0.44), Color(white: 0.80), Color(white: 0.46), Color(white: 0.72)] }
        if u.contains("RAM") { return [.yellow, .orange, .yellow, .brown, .yellow] }
        if u.contains("BD") { return [.blue, .indigo, .cyan, .indigo, .blue] }
        if u.contains("DVD") { return isErasable ? [.purple.opacity(0.7), .indigo, .purple, .indigo, .purple.opacity(0.7)] : [.purple, .indigo, .pink.opacity(0.8), .indigo, .purple] }
        if isErasable { return [.teal.opacity(0.6), .gray, .cyan.opacity(0.6), .gray, .teal.opacity(0.6)] }
        return u.contains("ROM") ? [Color(white: 0.78), Color(white: 0.52), Color(white: 0.90), Color(white: 0.55), Color(white: 0.78)] : [.mint, .yellow.opacity(0.8), .cyan, .green.opacity(0.7), .mint]
    }

    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(gradient: Gradient(colors: discPalette), center: .center))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
            if isMediaPresent && !isBlank {
                Circle().strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 3, dash: [6, 3])).padding(6)
            }
            Circle().fill(Color.kroutonWindowSurface).frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
        }
        .frame(width: 42, height: 42)
    }
}
