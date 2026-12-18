import SwiftUI

/// 高端开场动画，同时承担模型预加载等待页：
/// 深海蓝幕布、星尘粒子、光环扩散、玻璃 Logo 3D 入场、星光爆发、
/// 品牌字逐字浮现；底部实时显示模型预加载状态，加载完成才淡出进主界面。
struct SplashView: View {
    @ObservedObject var viewModel: ChatViewModel
    @State private var logoScale: CGFloat = 0.55
    @State private var logoOpacity: Double = 0
    @State private var logoRotationY: Double = -55
    @State private var sparkScale: CGFloat = 0
    @State private var sparkRotation: Double = -60
    @State private var ringScale: CGFloat = 0.4
    @State private var ringOpacity: Double = 0
    @State private var sweepOffset: CGFloat = -260
    @State private var lettersShown = 0
    @State private var taglineOpacity: Double = 0
    @State private var burst = false
    @State private var glowPulse = false

    private let letters = ["口", "袋", "A", "I"]
    private let sky = Color(red: 0.055, green: 0.647, blue: 0.914)
    private let deepSky = Color(red: 0.008, green: 0.518, blue: 0.780)
    private let lightSky = Color(red: 0.878, green: 0.949, blue: 0.996)
    private let navy = Color(red: 0.016, green: 0.063, blue: 0.145)
    private let midnight = Color(red: 0.004, green: 0.027, blue: 0.078)

    var body: some View {
        ZStack {
            LinearGradient(colors: [midnight, navy, deepSky.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            // 星尘粒子
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    for i in 0..<70 {
                        let seed = Double(i) * 37.7
                        let x = (sin(seed) * 0.5 + 0.5) * size.width
                        let speed = 6.0 + Double(i % 7) * 3.0
                        let y = (Double(i * 53 % 100) / 100 * size.height + time * speed)
                            .truncatingRemainder(dividingBy: size.height + 20) - 10
                        let twinkle = 0.35 + 0.65 * abs(sin(time * 1.6 + seed))
                        let radius = 0.8 + Double(i % 3) * 0.7
                        context.fill(
                            Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                            with: .color(lightSky.opacity(0.55 * twinkle))
                        )
                    }
                }
            }
            .ignoresSafeArea()

            // 中心光晕
            Circle()
                .fill(RadialGradient(colors: [sky.opacity(0.5), .clear],
                                     center: .center, startRadius: 10, endRadius: 260))
                .frame(width: 520, height: 520)
                .scaleEffect(glowPulse ? 1.12 : 0.92)
                .offset(y: -90)

            VStack(spacing: 30) {
                Spacer()

                ZStack {
                    Circle()
                        .stroke(LinearGradient(colors: [lightSky.opacity(0.9), sky.opacity(0.15)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                        .frame(width: 186, height: 186)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                    Circle()
                        .stroke(sky.opacity(0.28), lineWidth: 12)
                        .frame(width: 218, height: 218)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                        .blur(radius: 6)

                    // 星光爆发粒子
                    ForEach(0..<12, id: \.self) { i in
                        SparkShape()
                            .fill(lightSky)
                            .frame(width: i % 2 == 0 ? 14 : 9, height: i % 2 == 0 ? 14 : 9)
                            .offset(x: burst ? cos(Double(i) * .pi / 6) * 118 : 0,
                                    y: burst ? sin(Double(i) * .pi / 6) * 118 - 20 : -20)
                            .opacity(burst ? 0 : 0.95)
                    }

                    RoundedRectangle(cornerRadius: 42, style: .continuous)
                        .fill(LinearGradient(colors: [sky, deepSky, navy],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 140, height: 140)
                        .overlay {
                            RoundedRectangle(cornerRadius: 42, style: .continuous)
                                .stroke(Color.white.opacity(0.45), lineWidth: 1)
                        }
                        .overlay {
                            // 流光扫过
                            LinearGradient(colors: [.clear, Color.white.opacity(0.55), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 70)
                                .rotationEffect(.degrees(18))
                                .offset(x: sweepOffset)
                                .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
                        }
                        .shadow(color: sky.opacity(0.65), radius: 34, x: 0, y: 16)

                    PocketShape()
                        .fill(LinearGradient(colors: [.white, lightSky],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 80, height: 64)
                        .offset(y: 25)
                    Capsule()
                        .fill(lightSky)
                        .frame(width: 80, height: 11)
                        .offset(y: -7)

                    SparkShape()
                        .fill(Color.white)
                        .frame(width: 50, height: 50)
                        .shadow(color: lightSky, radius: 14)
                        .scaleEffect(sparkScale)
                        .rotationEffect(.degrees(sparkRotation))
                        .offset(y: -38)
                }
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
                .rotation3DEffect(.degrees(logoRotationY), axis: (x: 0.25, y: 1, z: 0), perspective: 0.55)

                VStack(spacing: 12) {
                    HStack(spacing: 5) {
                        ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                            Text(letter)
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .foregroundStyle(
                                    index < 2
                                        ? AnyShapeStyle(Color.white)
                                        : AnyShapeStyle(LinearGradient(colors: [lightSky, sky],
                                                                       startPoint: .top, endPoint: .bottom))
                                )
                                .shadow(color: sky.opacity(0.6), radius: 12)
                                .opacity(index < lettersShown ? 1 : 0)
                                .offset(y: index < lettersShown ? 0 : 22)
                                .scaleEffect(index < lettersShown ? 1 : 0.7)
                        }
                    }
                    Capsule()
                        .fill(LinearGradient(colors: [.clear, sky, lightSky, .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: lettersShown >= 4 ? 168 : 0, height: 2.5)
                    Text("本地智能 · 装进口袋")
                        .font(.subheadline.weight(.medium))
                        .tracking(4)
                        .foregroundStyle(lightSky.opacity(0.85))
                        .opacity(taglineOpacity)
                }

                Spacer()

                // 预加载状态
                VStack(spacing: 10) {
                    if viewModel.isModelResident {
                        Label("模型已就绪", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(lightSky)
                    } else if viewModel.isLoadingModel {
                        HStack(spacing: 8) {
                            ProgressView().tint(lightSky)
                            Text("正在预加载模型…")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(lightSky)
                        }
                    } else {
                        Text(viewModel.modelStatusText)
                            .font(.footnote)
                            .foregroundStyle(lightSky.opacity(0.7))
                    }
                    Text(viewModel.modelManager.activeModelDisplayName)
                        .font(.caption)
                        .foregroundStyle(lightSky.opacity(0.55))
                    Text("WhyJ1ng × MuseAI")
                        .font(.caption2)
                        .tracking(2)
                        .foregroundStyle(lightSky.opacity(0.4))
                        .padding(.top, 6)
                }
                .padding(.bottom, 42)
            }
        }
        .onAppear { animate() }
    }

    private func animate() {
        withAnimation(.spring(response: 0.85, dampingFraction: 0.68)) {
            logoScale = 1
            logoOpacity = 1
            logoRotationY = 0
        }
        withAnimation(.easeOut(duration: 1.1).delay(0.15)) {
            ringScale = 1.08
            ringOpacity = 1
        }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.5).delay(0.45)) {
            sparkScale = 1
            sparkRotation = 0
        }
        withAnimation(.easeOut(duration: 0.9).delay(0.6)) {
            burst = true
        }
        withAnimation(.easeInOut(duration: 0.85).delay(0.75)) {
            sweepOffset = 260
        }
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
            glowPulse = true
        }
        for index in letters.indices {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65).delay(0.7 + Double(index) * 0.14)) {
                lettersShown = index + 1
            }
        }
        withAnimation(.easeOut(duration: 0.55).delay(1.4)) {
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
