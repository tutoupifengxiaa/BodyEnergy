import SwiftUI
import ImageIO

// Match the existing pressure score bands; HRV remains a separate value in ms.
enum StressMood: Int, CaseIterable {
    case relaxed, calm, tense, stressed

    init(score: Int) {
        switch score {
        case ..<30: self = .relaxed
        case 30..<55: self = .calm
        case 55..<75: self = .tense
        default: self = .stressed
        }
    }

    var title: String {
        switch self {
        case .relaxed: return "压力较低"
        case .calm: return "压力适中"
        case .tense: return "压力较高"
        case .stressed: return "压力很高"
        }
    }

    var color: Color {
        switch self {
        case .relaxed: return Color(red: 1.00, green: 0.82, blue: 0.32)
        case .calm: return Color(red: 1.00, green: 0.89, blue: 0.55)
        case .tense: return Color(red: 1.00, green: 0.69, blue: 0.43)
        case .stressed: return Color(red: 0.98, green: 0.52, blue: 0.49)
        }
    }

    var capybaraImageName: String {
        switch self {
        case .relaxed: return "CapybaraLuluRelaxed"
        case .calm: return "CapybaraLuluCalm"
        case .tense: return "CapybaraLuluTense"
        case .stressed: return "CapybaraLuluStressed"
        }
    }
}

struct StressFace: View {
    let score: Int
    var isAnimated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var isVisible = false
    @State private var animationStart = Date()
    @State private var droopFinished = false

    private var mood: StressMood { StressMood(score: score) }
    private var shouldAnimate: Bool {
        isAnimated && isVisible && !reduceMotion && !isLuminanceReduced && scenePhase == .active
    }

    var body: some View {
        Group {
            if mood == .tense || mood == .stressed {
                if shouldAnimate, !(mood == .tense && droopFinished),
                   let clip = CapybaraDrawnClip.clip(for: mood) {
                    TimelineView(.animation(minimumInterval: CapybaraDrawnClip.displayInterval)) { context in
                        clip.image(at: max(0, context.date.timeIntervalSince(animationStart)))
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                } else if let poster = CapybaraDrawnClip.poster(for: mood) {
                    poster
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                } else {
                    Image(mood.capybaraImageName)
                        .resizable()
                        .scaledToFit()
                }
            } else if shouldAnimate {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                    CapybaraRig(pose: CapybaraPose(mood: mood,
                        elapsed: max(0, context.date.timeIntervalSince(animationStart))))
                }
            } else {
                CapybaraRig(pose: CapybaraPose(mood: mood, elapsed: nil))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: shouldAnimate) { _, active in
            if active { animationStart = .now }
            else if mood == .tense { droopFinished = true }
        }
        .onChange(of: mood) { _, _ in
            animationStart = .now
            droopFinished = false
        }
        .task(id: shouldAnimate && mood == .tense) {
            guard shouldAnimate, mood == .tense, !droopFinished,
                  let clip = CapybaraDrawnClip.clip(for: mood) else { return }
            do {
                try await Task.sleep(for: .seconds(clip.endTime))
                droopFinished = true
            } catch {
                // Visibility, mood or accessibility changes cancel this playback.
            }
        }
    }
}

// Transparent, redrawn poses keep the same character style as the low-pressure artwork.
// Motion-compensated in-between frames are prepared offline; playback only selects a sprite.
private struct CapybaraDrawnClip {
    let frames: [CGImage]
    let repeats: Bool
    var endTime: TimeInterval { Double(frames.count - 1) * Self.displayInterval }

    static let displayInterval: TimeInterval = 1.0 / 30
    private static let droop = Self(resource: "CapybaraLuluDroopMotion", frameCount: 61, repeats: false)
    private static let prone = Self(resource: "CapybaraLuluProneMotion", frameCount: 56)
    private static let droopPoster = loadPoster(resource: "CapybaraLuluDroopPoster",
        rect: CGRect(x: 0, y: 0, width: 240, height: 240))
    private static let pronePoster = loadPoster(resource: "CapybaraLuluProneAtlas",
        rect: CGRect(x: 0, y: 22, width: 313, height: 280))

    static func poster(for mood: StressMood) -> Image? {
        switch mood {
        case .tense: return droopPoster
        case .stressed: return pronePoster
        case .relaxed, .calm: return nil
        }
    }

    private static func loadPoster(resource: String, rect: CGRect) -> Image? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let crop = atlas.cropping(to: rect),
              let context = CGContext(data: nil, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Keep only the small still, so widgets do not retain a full motion atlas.
        context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        guard let image = context.makeImage() else { return nil }
        return Image(decorative: image, scale: 1)
    }

    static func clip(for mood: StressMood) -> Self? {
        switch mood {
        case .tense: return droop
        case .stressed: return prone
        case .relaxed, .calm: return nil
        }
    }

    private init?(resource: String, frameCount: Int, repeats: Bool = true) {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var sprites: [CGImage] = []
        let bounds = CGRect(x: 0, y: 0, width: atlas.width, height: atlas.height)
        for index in 0..<frameCount {
            let rect = CGRect(x: (index % 8) * 240, y: (index / 8) * 240, width: 240, height: 240)
            guard bounds.contains(rect), let sprite = atlas.cropping(to: rect) else { return nil }
            sprites.append(sprite)
        }
        frames = sprites
        self.repeats = repeats
    }

    func image(at elapsed: TimeInterval) -> Image {
        let duration = Double(frames.count) * Self.displayInterval
        let time = repeats ? max(0, elapsed).truncatingRemainder(dividingBy: duration)
            : min(max(0, elapsed), endTime)
        let index = min(frames.count - 1, Int(time / Self.displayInterval))
        return Image(decorative: frames[index], scale: 1)
    }
}

// The existing low-pressure gestures continue to use the original still artwork.
private struct CapybaraPose {
    let mood: StressMood
    var leftArm = 0.0
    var rightArm = 0.0
    var closedEyes = 0.0

    init(mood: StressMood, elapsed: TimeInterval?) {
        self.mood = mood
        guard let elapsed else { return }
        let duration: Double
        switch mood {
        case .relaxed: duration = 6.4
        case .calm: duration = 6.8
        case .tense, .stressed: return
        }
        let t = elapsed.truncatingRemainder(dividingBy: duration)
        closedEyes = Self.gesture(t, start: duration - 1.2, rise: 0.09, hold: 0.07, fall: 0.15)

        switch mood {
        case .relaxed:
            let wave = Self.gesture(t, start: 0.3, rise: 0.55, hold: 1.55, fall: 0.65)
            rightArm = wave * (-120 + sin(max(0, t - 0.85) * .pi * 5) * 16)
            leftArm = wave * 12
        case .calm:
            let stretch = Self.gesture(t, start: 0.55, rise: 1, hold: 0.75, fall: 1.3)
            leftArm = 68 * stretch
            rightArm = -68 * stretch
            closedEyes = max(closedEyes, stretch)
        case .tense, .stressed:
            break
        }
    }

    private static func gesture(_ t: Double, start: Double, rise: Double, hold: Double, fall: Double) -> Double {
        func smooth(_ value: Double) -> Double {
            let x = min(1, max(0, value))
            return x * x * (3 - 2 * x)
        }
        return smooth((t - start) / rise) * (1 - smooth((t - start - rise - hold) / fall))
    }
}

private struct CapybaraRig: View {
    let pose: CapybaraPose

    // All geometry is in the unchanged 192 x 208 source image's coordinates.
    // Only the arms rotate around their shoulders; the face, head and torso stay intact.
    private static let portrait = CGRect(x: 0, y: 0, width: 192, height: 208)
    private static let leftArm: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 55, y: 123))
        path.addCurve(to: CGPoint(x: 29, y: 149),
                      control1: CGPoint(x: 43, y: 122), control2: CGPoint(x: 30, y: 135))
        path.addCurve(to: CGPoint(x: 47, y: 162),
                      control1: CGPoint(x: 26, y: 164), control2: CGPoint(x: 39, y: 166))
        path.addCurve(to: CGPoint(x: 54, y: 142),
                      control1: CGPoint(x: 51, y: 154), control2: CGPoint(x: 51, y: 148))
        path.addQuadCurve(to: CGPoint(x: 55, y: 123), control: CGPoint(x: 59, y: 128))
        path.closeSubpath()
        return path
    }()
    private static let rightArm = leftArm.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 192, ty: 0))

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 192, size.height / 208)
            context.translateBy(x: (size.width - 192 * scale) / 2,
                                y: (size.height - 208 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let portrait = context.resolve(Image("CapybaraLuluCalm"))
            let movesLeft = abs(pose.leftArm) > 0.001
            let movesRight = abs(pose.rightArm) > 0.001

            var body = context
            for mask in [movesLeft ? Self.leftArm : nil, movesRight ? Self.rightArm : nil].compactMap({ $0 }) {
                var outside = Path(Self.portrait)
                outside.addPath(mask)
                body.clip(to: outside, style: FillStyle(eoFill: true))
            }
            body.draw(portrait, in: Self.portrait)

            if movesLeft { drawArm(in: context, image: portrait, left: true) }
            if movesRight { drawArm(in: context, image: portrait, left: false) }

            // Closed eyelids are sampled from the matching original still, preserving
            // the original eyes and fur rather than painting new facial features.
            if pose.closedEyes > 0.5 && pose.mood != .stressed {
                var eyelids = context
                var mask = Path(ellipseIn: CGRect(x: 57, y: 47, width: 30, height: 23))
                mask.addEllipse(in: CGRect(x: 105, y: 47, width: 30, height: 23))
                eyelids.clip(to: mask)
                eyelids.draw(Image("CapybaraLuluRelaxed"), in: Self.portrait)
            }
            drawExpression(in: context)
        }
    }

    private func drawExpression(in context: GraphicsContext) {
        switch pose.mood {
        case .calm, .tense, .stressed:
            break
        case .relaxed:
            // Reuse the character's original smiling mouth at the neutral muzzle's position.
            drawPatch(in: context, image: "CapybaraLuluTense",
                      source: CGRect(x: 83, y: 123, width: 30, height: 17),
                      destination: CGPoint(x: 81, y: 95))
        }
    }

    private func drawPatch(in context: GraphicsContext, image: String, source: CGRect, destination: CGPoint) {
        var patch = context
        patch.translateBy(x: destination.x - source.minX, y: destination.y - source.minY)
        patch.clip(to: Path(ellipseIn: source))
        patch.draw(Image(image), in: Self.portrait)
    }

    private func drawArm(in context: GraphicsContext, image: GraphicsContext.ResolvedImage, left: Bool) {
        let pivot = CGPoint(x: left ? 52 : 140, y: 128)
        var shoulder = context
        shoulder.clip(to: Path(ellipseIn: CGRect(x: pivot.x - 6, y: pivot.y - 5, width: 12, height: 12)))
        shoulder.draw(image, in: Self.portrait)

        var arm = context
        arm.translateBy(x: pivot.x, y: pivot.y)
        arm.rotate(by: .degrees(left ? pose.leftArm : pose.rightArm))
        arm.translateBy(x: -pivot.x, y: -pivot.y)
        arm.clip(to: left ? Self.leftArm : Self.rightArm)
        arm.draw(image, in: Self.portrait)
    }
}

extension View {
    func appCard(padding: CGFloat? = nil, cornerRadius: CGFloat? = nil) -> some View {
        #if os(watchOS)
        let defaultPadding: CGFloat = 10
        let defaultRadius: CGFloat = 16
        let fill = Color.white.opacity(0.09)
        let stroke = Color.white.opacity(0.08)
        #else
        let defaultPadding: CGFloat = 16
        let defaultRadius: CGFloat = 20
        let fill = Color(.secondarySystemGroupedBackground)
        let stroke = Color.primary.opacity(0.06)
        #endif
        let resolvedRadius = cornerRadius ?? defaultRadius
        return self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding ?? defaultPadding)
            .background(
                RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                    .fill(fill)
                    .overlay(
                        RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                            .strokeBorder(stroke, lineWidth: 1)
                    )
            )
    }
}
