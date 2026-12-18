import SwiftUI

/// 开屏动画：Logo 口袋与 AI 星光先入场，文字逐字浮现，
/// 全部颜色取自 App 图标配色（天蓝渐变 + 白色口袋 + 星光）。
struct SplashView: View {
    @State private var logoScale: CGFloat = 0.6
    @State private var logoOpacity: Double = 0
    @State private var sparkScale: CGFloat = 0
    @State private var sparkRotation: Double = -40
    @State private var ringScale: CGFloat = 0.5
    @State private var ringOpacity: Double = 0
    @State private var lettersShown = 0
    @State private var taglineOpacity: Double = 0

    private let letters = ["口", "袋", "A", "I"]
    private let sky = Color(red: 0.055, green: 0.647, blue: 0.914)
    private let deepSky = Color(red: 0.008, green: 0.518, blue: 0.780)
    private let lightSky = Color(red: 0.878, green: 0.949, blue: 0.996)

    var body: some View {
        ZStack {
            LinearGradient(colors: [lightSky, .white, lightSky.opacity(0.6)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                ZStack {
                    Circle()
                        .stroke(sky.opacity(0.35), lineWidth: 2)
                        .frame(width: 168, height: 168)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                    Circle()
                        .stroke(deepSky.opacity(0.18), lineWidth: 10)
                        .frame(width: 196, height: 196)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)

                    RoundedRectangle(cornerRadius: 38, style: .continuous)
                        .fill(LinearGradient(colors: [sky, deepSky],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 128, height: 128)
                        .shadow(color: deepSky.opacity(0.35), radius: 24, x: 0, y: 12)

                    // 白色口袋
                    PocketShape()
                        .fill(Color.white)
                        .frame(width: 72, height: 58)
                        .offset(y: 22)
                    Capsule()
                        .fill(lightSky)
                        .frame(width: 72, height: 10)
                        .offset(y: -6)

                    // AI 四角星光
                    SparkShape()
                        .fill(Color.white)
                        .frame(width: 44, height: 44)
                        .shadow(color: .white.opacity(0.9), radius: 10)
                        .scaleEffect(sparkScale)
                        .rotationEffect(.degrees(sparkRotation))
                        .offset(y: -34)
                }
                .scaleEffect(logoScale)
                .opacity(logoOpacity)

                HStack(spacing: 4) {
                    ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                        Text(letter)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(index < 2 ? Color(red: 0.094, green: 0.094, blue: 0.106) : deepSky)
                            .opacity(index < lettersShown ? 1 : 0)
                            .offset(y: index < lettersShown ? 0 : 16)
                    }
                }

                Text("本地智能 · 装进口袋")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(deepSky.opacity(0.75))
                    .opacity(taglineOpacity)
                    .offset(y: taglineOpacity == 0 ? 8 : 0)
            }
        }
        .onAppear { animate() }
    }

    private func animate() {
        withAnimation(.spring(response: 0.65, dampingFraction: 0.72)) {
            logoScale = 1
            logoOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.9).delay(0.15)) {
            ringScale = 1.15
            ringOpacity = 1
        }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.35)) {
            sparkScale = 1
            sparkRotation = 0
        }
        for index in letters.indices {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7).delay(0.55 + Double(index) * 0.13)) {
                lettersShown = index + 1
            }
        }
        withAnimation(.easeOut(duration: 0.5).delay(1.15)) {
            taglineOpacity = 1
        }
    }
}

private struct PocketShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.75),
                      control2: CGPoint(x: rect.midX + rect.width * 0.32, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY),
                      control1: CGPoint(x: rect.midX - rect.width * 0.32, y: rect.maxY),
                      control2: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.75))
        path.closeSubpath()
        return path
    }
}

private struct SparkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = rect.width / 2
        let inner = outer * 0.22
        var path = Path()
        for i in 0..<8 {
            let radius = i % 2 == 0 ? outer : inner
            let angle = Double(i) * .pi / 4 - .pi / 2
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
