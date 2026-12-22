import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SceneKit
import SwiftUI
import UIKit

/// The pictures and videos people post: a share card and a turntable video of the room.
enum ShareMedia {
    static let cardSize = CGSize(width: 360, height: 450)          // drawn at 3x: 1080 × 1350, Instagram's 4:5

    static func qr(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    @MainActor
    static func card(_ room: Room, units: UnitSystem, watermark: Bool) -> UIImage? {
        // the 3D view's own shape on the card (360 × 235 points at 3x), so nothing is cropped
        let snapshot = RoomScene.snapshot(room, size: CGSize(width: 1080, height: 705))
        let view = ShareCardView(room: room, units: units, snapshot: snapshot,
                                 qr: watermark ? qr(AppConfig.websiteLink(from: "card").absoluteString) : nil, watermark: watermark)
            .frame(width: cardSize.width, height: cardSize.height)
        let r = ImageRenderer(content: view)
        r.scale = 3
        return r.uiImage
    }

    /// A 6-second vertical video of the room turning, for Reels, TikTok and Shorts. Call off the main thread.
    static func turntable(_ room: Room, units: UnitSystem, watermark: Bool, progress: @escaping (Double) -> Void) throws -> URL {
        guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        let W = 1080, H = 1920, frames = 180
        let built = RoomScene.build(room)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = built.scene
        renderer.pointOfView = built.camera
        let url = Exporters.file(room.name + " turntable", "mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 9_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? (CocoaError(.fileWriteUnknown) as Error) }
        writer.startSession(atSourceTime: .zero)

        let title = room.name
        let stats = "\(Fmt.area(room.floorArea, units))   \(Fmt.length(room.height, units)) ceiling"
        for i in 0..<frames {
            let t = Double(i) / Double(frames)
            RoomScene.place(built, aspect: Float(W) / Float(H), azimuth: Float(-135 + 360 * t), elevation: 50)
            RoomScene.updateFade(built, camera: built.camera.simdPosition, instant: true)
            let image = renderer.snapshot(atTime: Double(i) / 30, with: CGSize(width: W, height: H), antialiasingMode: .multisampling4X)
            while !input.isReadyForMoreMediaData {
                // a writer that has stopped, because the app was left, is never ready again
                guard writer.status == .writing else { throw writer.error ?? (CocoaError(.fileWriteUnknown) as Error) }
                Thread.sleep(forTimeInterval: 0.005)
            }
            guard let pool = adaptor.pixelBufferPool else { break }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb)
            guard let buffer = pb else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: W, height: H, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                ctx.translateBy(x: 0, y: CGFloat(H))
                ctx.scaleBy(x: 1, y: -1)
                UIGraphicsPushContext(ctx)
                image.draw(in: CGRect(x: 0, y: 0, width: W, height: H))
                drawOverlay(title: title, stats: stats, watermark: watermark, width: CGFloat(W), height: CGFloat(H))
                UIGraphicsPopContext()
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
            progress(Double(i + 1) / Double(frames))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? (CocoaError(.fileWriteUnknown) as Error) }
        return url
    }

    /// The tape band with the room's name at the top, and the credit at the bottom.
    private static func drawOverlay(title: String, stats: String, watermark: Bool, width: CGFloat, height: CGFloat) {
        let band = CGRect(x: 0, y: 0, width: width, height: 250)
        Theme.uiTape.setFill()
        UIRectFill(band)
        Theme.uiInk.setFill()
        UIRectFill(CGRect(x: 0, y: band.maxY - 6, width: width, height: 6))
        var x: CGFloat = 0, n = 0
        while x < width {                                   // ruler ticks along the bottom of the band
            let h: CGFloat = n % 10 == 0 ? 34 : (n % 5 == 0 ? 24 : 14)
            UIRectFill(CGRect(x: x, y: band.maxY - 6 - h, width: n % 10 == 0 ? 4 : 2.5, height: h))
            x += 12; n += 1
        }
        let big = UIFont(name: "BarlowCondensed-Bold", size: 88) ?? .systemFont(ofSize: 76, weight: .heavy)
        let small = UIFont(name: "BarlowCondensed-SemiBold", size: 50) ?? .systemFont(ofSize: 44, weight: .semibold)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: CGRect(x: 56, y: 36, width: width - 112, height: 100),
                                 withAttributes: [.font: big, .foregroundColor: Theme.uiInk, .paragraphStyle: para])
        (stats as NSString).draw(in: CGRect(x: 56, y: 128, width: width - 112, height: 60),
                                 withAttributes: [.font: small, .foregroundColor: Theme.uiInk, .paragraphStyle: para])
        if watermark {
            let credit = "Measured with Cutaway, free on iPhone" as NSString
            let f = UIFont.systemFont(ofSize: 38, weight: .semibold)
            let size = credit.size(withAttributes: [.font: f])
            credit.draw(at: CGPoint(x: (width - size.width) / 2, y: height - 150), withAttributes: [.font: f, .foregroundColor: Theme.uiInk])
        }
    }
}

/// The markings along a tape measure. Numbered, like centimetres, when there is room.
struct TapeTicks: View {
    var numbered = false
    var color: Color = Theme.ink

    var body: some View {
        Canvas { ctx, size in
            var x: CGFloat = 0
            var n = 0
            let short: CGFloat = numbered ? 0.3 : 0.4, middle: CGFloat = numbered ? 0.52 : 0.7
            while x < size.width {
                let long = n % 10 == 0
                let h = long ? size.height : (n % 5 == 0 ? size.height * middle : size.height * short)
                ctx.fill(Path(CGRect(x: x, y: size.height - h, width: long ? 1.4 : 0.9, height: h)), with: .color(color))
                if numbered && long && n > 0 {
                    ctx.draw(Text("\(n / 10)").font(Theme.heading(11)).foregroundColor(color),
                             at: CGPoint(x: x + 3, y: -1), anchor: .topLeading)
                }
                x += 4; n += 1
            }
        }
        .accessibilityHidden(true)
    }
}

/// The 4:5 share card: a tape band with the name and floor area, the room in 3D, then its plan beside the ceiling
/// height, the count of walls, doors and windows, and a QR code to the app. Fixed heights add up to the card's 450
/// points, so nothing is squeezed out; without the credit line, the 3D view takes its space.
struct ShareCardView: View {
    var room: Room
    var units: UnitSystem
    var snapshot: UIImage?
    var qr: UIImage?
    var watermark: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(room.name).font(Theme.numbers(28)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 12)
                    Text(Fmt.area(room.floorArea, units)).font(Theme.numbers(28)).monospacedDigit()
                }
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity)
                TapeTicks().frame(height: 8)
            }
            .frame(height: 62)
            .background(Theme.tape)
            rule
            Group {
                if let s = snapshot {
                    Image(uiImage: s).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color(Theme.uiStageLight)
                }
            }
            .frame(width: ShareMedia.cardSize.width)
            .frame(maxHeight: .infinity)
            .clipped()
            rule
            HStack(spacing: 0) {
                PlanImage(room: room, units: units, labels: true, scaleBar: false, padding: 22, names: false, area: false)
                    .frame(width: 216)
                    .background(Color.white)
                Rectangle().fill(Theme.ink).frame(width: 1.5)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ceiling").font(.system(size: 10)).opacity(0.7)
                    Text(Fmt.length(room.height, units)).font(Theme.numbers(21)).monospacedDigit()
                    Text("\(room.walls.count) walls, \(room.openings.filter { $0.kind == .door }.count) doors, \(room.openings.filter { $0.kind == .window }.count) windows")
                        .font(.system(size: 10.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let qr = qr {
                        Image(uiImage: qr).interpolation(.none).resizable().frame(width: 44, height: 44)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(height: 132)
            if watermark {
                rule
                Text("Measured with Cutaway, free on iPhone")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 16.5)
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.sheet)
        .environment(\.colorScheme, .light)
    }

    private var rule: some View { Rectangle().fill(Theme.ink).frame(height: 1.5) }
}
