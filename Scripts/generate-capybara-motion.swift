// Offline asset generation on macOS; Vision is not linked into either app.
// Compile with: xcrun swiftc -O Scripts/generate-capybara-motion.swift -o /tmp/capybara-motion
// Run from the repository root: /tmp/capybara-motion
import Foundation
import ImageIO
import Vision
import CoreVideo

let side = 240
let columns = 8
let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("BodyEnergy/Shared/Views/CapybaraLuluAnimations")
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
    | CGBitmapInfo.byteOrder32Big.rawValue)

func context(width: Int, height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: bitmapInfo.rawValue)!
}

func raster(_ image: CGImage) -> [Float] {
    let canvas = context(width: side, height: side)
    let scale = min(Double(side) / Double(image.width), Double(side) / Double(image.height))
    canvas.interpolationQuality = .high
    canvas.draw(image, in: CGRect(x: (Double(side) - Double(image.width) * scale) / 2,
        y: 0, width: Double(image.width) * scale, height: Double(image.height) * scale))
    return Array(UnsafeBufferPointer(start: canvas.data!.assumingMemoryBound(to: UInt8.self),
        count: side * side * 4)).map { Float($0) / 255 }
}

func image(_ pixels: [Float], flowMatte: Bool = false) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: pixels.count)
    for i in stride(from: 0, to: pixels.count, by: 4) {
        for channel in 0..<3 {
            let value = pixels[i + channel] + (flowMatte ? 0.5 * (1 - pixels[i + 3]) : 0)
            bytes[i + channel] = UInt8(min(255, max(0, value * 255)).rounded())
        }
        bytes[i + 3] = flowMatte ? 255 : UInt8(min(255, max(0, pixels[i + 3] * 255)).rounded())
    }
    return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo,
        provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)!
}

func flow(from: [Float], to: [Float]) throws -> [Float] {
    try autoreleasepool {
        // Revision 1 retains small facial features better than the ML revision
        // for these drawings. A matte is used only for estimation, never output.
        let request = VNGenerateOpticalFlowRequest(targetedCGImage: image(to, flowMatte: true), options: [:])
        request.revision = VNGenerateOpticalFlowRequestRevision1
        request.computationAccuracy = .veryHigh
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
        try VNImageRequestHandler(cgImage: image(from, flowMatte: true), options: [:]).perform([request])
        guard let buffer = request.results?.first?.pixelBuffer else {
            throw NSError(domain: "CapybaraMotion", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Optical flow produced no pixel buffer"])
        }
        precondition(CVPixelBufferGetWidth(buffer) == side && CVPixelBufferGetHeight(buffer) == side)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pointer = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: Float.self)
        let rowStride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float>.size
        var vectors = [Float]()
        for y in 0..<side {
            vectors.append(contentsOf: UnsafeBufferPointer(start: pointer + y * rowStride, count: side * 2))
        }
        precondition(vectors.allSatisfy(\.isFinite))
        return vectors
    }
}

func sample(_ values: [Float], channels: Int, x: Float, y: Float, channel: Int) -> Float {
    let xx = min(Float(side - 1), max(0, x)), yy = min(Float(side - 1), max(0, y))
    let x0 = Int(xx), y0 = Int(yy), x1 = min(side - 1, x0 + 1), y1 = min(side - 1, y0 + 1)
    let fx = xx - Float(x0), fy = yy - Float(y0)
    return (values[(y0 * side + x0) * channels + channel] * (1 - fx)
        + values[(y0 * side + x1) * channels + channel] * fx) * (1 - fy)
        + (values[(y1 * side + x0) * channels + channel] * (1 - fx)
        + values[(y1 * side + x1) * channels + channel] * fx) * fy
}

func warp(_ pixels: [Float], vectors: [Float], amount: Float) -> [Float] {
    var output = [Float](repeating: 0, count: pixels.count)
    for y in 0..<side {
        for x in 0..<side {
            var sx = Float(x), sy = Float(y)
            // Invert the displacement to sample the source without forward-warp holes.
            for _ in 0..<4 {
                let dx = sample(vectors, channels: 2, x: sx, y: sy, channel: 0)
                let dy = sample(vectors, channels: 2, x: sx, y: sy, channel: 1)
                sx = Float(x) - amount * dx
                sy = Float(y) - amount * dy
            }
            for channel in 0..<4 {
                output[(y * side + x) * 4 + channel] = sample(pixels, channels: 4,
                    x: sx, y: sy, channel: channel)
            }
        }
    }
    return output
}

func silhouetteDistance(_ pixels: [Float]) -> [Float] {
    let inside = (0..<(side * side)).map { pixels[$0 * 4 + 3] >= 0.5 }
    func distance(to foreground: Bool) -> [Float] {
        var values = inside.map { $0 == foreground ? Float(0) : Float(side * 2) }
        let diagonal = Float(2).squareRoot()
        for y in 0..<side {
            for x in 0..<side {
                let i = y * side + x
                if x > 0 { values[i] = min(values[i], values[i - 1] + 1) }
                if y > 0 {
                    values[i] = min(values[i], values[i - side] + 1)
                    if x > 0 { values[i] = min(values[i], values[i - side - 1] + diagonal) }
                    if x + 1 < side { values[i] = min(values[i], values[i - side + 1] + diagonal) }
                }
            }
        }
        for y in (0..<side).reversed() {
            for x in (0..<side).reversed() {
                let i = y * side + x
                if x + 1 < side { values[i] = min(values[i], values[i + 1] + 1) }
                if y + 1 < side {
                    values[i] = min(values[i], values[i + side] + 1)
                    if x > 0 { values[i] = min(values[i], values[i + side - 1] + diagonal) }
                    if x + 1 < side { values[i] = min(values[i], values[i + side + 1] + diagonal) }
                }
            }
        }
        return values
    }
    let toInside = distance(to: true), toOutside = distance(to: false)
    return inside.indices.map { inside[$0] ? toOutside[$0] - 0.5 : 0.5 - toInside[$0] }
}

func interpolate(_ from: [Float], _ to: [Float], progress: Float) -> [Float] {
    let fromEdge = silhouetteDistance(from), toEdge = silhouetteDistance(to)
    var output = zip(from, to).map { $0 * (1 - progress) + $1 * progress }
    for pixel in fromEdge.indices {
        let i = pixel * 4
        let blendedAlpha = output[i + 3]
        // Interpolate the outline's position, not its opacity. This avoids a second
        // translucent fruit/ear where flow estimates disagree at the silhouette.
        let coverage = min(1, max(0, fromEdge[pixel] * (1 - progress)
            + toEdge[pixel] * progress + 0.5))
        let alpha = min(coverage, max(from[i + 3], to[i + 3]))
        for channel in 0..<3 {
            output[i + channel] = blendedAlpha > 0.0001
                ? min(alpha, output[i + channel] / blendedAlpha * alpha) : 0
        }
        output[i + 3] = alpha
    }
    return output
}

func footAnchor(_ pixels: [Float]) -> CGPoint {
    var bottom = 0
    for y in 0..<side {
        let opaqueCount = (0..<side).filter { pixels[(y * side + $0) * 4 + 3] > 0.8 }.count
        if opaqueCount > 12 { bottom = y }
    }
    var horizontalSum = 0.0, count = 0.0
    for y in max(0, bottom - 44)...bottom {
        for x in 0..<side where pixels[(y * side + x) * 4 + 3] > 0.8 {
            horizontalSum += Double(x)
            count += 1
        }
    }
    precondition(count > 0)
    return CGPoint(x: horizontalSum / count, y: Double(bottom))
}

func register(_ pixels: [Float], to anchor: CGPoint) -> [Float] {
    let original = footAnchor(pixels)
    let dx = Float(anchor.x - original.x), dy = Float(anchor.y - original.y)
    var result = [Float](repeating: 0, count: pixels.count)
    for y in 0..<side {
        for x in 0..<side {
            let sx = Float(x) - dx, sy = Float(y) - dy
            guard sx >= 0, sy >= 0, sx <= Float(side - 1), sy <= Float(side - 1) else { continue }
            for channel in 0..<4 {
                result[(y * side + x) * 4 + channel] = sample(pixels,
                    channels: 4, x: sx, y: sy, channel: channel)
            }
        }
    }
    return result
}

func generate(mood: String, count: Int, poseIndices: [Int], xs: [Int], ys: [Int], crop: CGSize) throws {
    let sourceURL = directory.appendingPathComponent("CapybaraLulu\(mood)Atlas.png")
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw NSError(domain: "CapybaraMotion", code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Cannot open \(sourceURL.path)"])
    }
    var poses = poseIndices.map { index in
        raster(atlas.cropping(to: CGRect(origin: CGPoint(x: xs[index % 4], y: ys[index / 4]), size: crop))!)
    }
    let lastPose = poses.count - 1
    if mood == "Droop" {
        // The source drawings drift between rows. Translation-only registration
        // locks the planted feet without changing the face or body's proportions.
        let anchor = footAnchor(poses[0])
        poses = poses.map { register($0, to: anchor) }
        let posterURL = directory.appendingPathComponent("CapybaraLuluDroopPoster.png")
        let poster = CGImageDestinationCreateWithURL(posterURL as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(poster, image(poses[lastPose]), nil)
        precondition(CGImageDestinationFinalize(poster))
    }
    var forward: [[Float]] = [], backward: [[Float]] = []
    for index in 0..<lastPose {
        forward.append(try flow(from: poses[index], to: poses[index + 1]))
        backward.append(try flow(from: poses[index + 1], to: poses[index]))
    }
    var distances: [Double] = [0]
    for index in 0..<lastPose {
        var movement = 0.0, foregroundCount = 0
        for pixel in 0..<(side * side) where poses[index][pixel * 4 + 3] > 0.8 {
            let dx = Double(forward[index][pixel * 2]), dy = Double(forward[index][pixel * 2 + 1])
            movement += hypot(dx, dy)
            foregroundCount += 1
        }
        // Reserve more frames for larger pose changes, with a baseline for eyelid motion.
        let length = mood == "Droop" ? 2 + movement / Double(max(1, foregroundCount)) : 1
        distances.append(distances.last! + length)
    }
    let rows = (count + columns - 1) / columns
    let canvas = context(width: columns * side, height: rows * side)
    for frame in 0..<count {
        // Droop has a single forward stroke ending at the lowered pose. Prone loops.
        let phase = mood == "Droop" ? .pi * Double(frame) / Double(count - 1)
            : 2 * .pi * Double(frame) / Double(count)
        let position = distances.last! * (1 - cos(phase)) / 2
        let index = min(lastPose - 1, (distances.firstIndex(where: { $0 > position }) ?? distances.count - 1) - 1)
        let t = Float((position - distances[index]) / (distances[index + 1] - distances[index]))
        let pixels: [Float]
        if t < 0.0001 {
            pixels = poses[index]
        } else if t > 0.9999 {
            pixels = poses[index + 1]
        } else {
            let from = warp(poses[index], vectors: forward[index], amount: t)
            let to = warp(poses[index + 1], vectors: backward[index], amount: 1 - t)
            pixels = interpolate(from, to, progress: t)
        }
        canvas.draw(image(pixels), in: CGRect(x: (frame % columns) * side,
            y: (rows - 1 - frame / columns) * side, width: side, height: side))
    }
    let output = directory.appendingPathComponent("CapybaraLulu\(mood)Motion.png")
    let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, canvas.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    print("\(output.lastPathComponent): \(count) transparent frames, \(columns * side) x \(rows * side), 30 fps")
}

// Pose 3 dips below pose 4, causing a rise in the middle of the downward stroke.
// Skip that overshoot as well as the restarting 8/9 segment; retain the final pose 7.
try generate(mood: "Droop", count: 61, poseIndices: [0, 1, 2, 4, 5, 6, 7], xs: [25, 330, 635, 940],
    ys: [10, 317, 622, 927], crop: CGSize(width: 300, height: 300))
if !CommandLine.arguments.contains("--droop-only") {
    try generate(mood: "Prone", count: 56, poseIndices: Array(0...6), xs: [0, 313, 627, 940],
        ys: [22, 326, 630, 924], crop: CGSize(width: 313, height: 280))
}
