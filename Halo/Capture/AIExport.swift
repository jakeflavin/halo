import AppKit
import AVFoundation
import HaloKit
import ImageIO
import UniformTypeIdentifiers

/// Copy for AI and Save for AI (F-22): the transcript with times, plus 4–8 key frames at most 1280 px wide.
enum AIExport {
    struct Bundle {
        var text: String
        var frames: [(time: TimeInterval, image: CGImage)]
    }

    static func make(url: URL, duration: TimeInterval, transcript: Transcript?) async -> Bundle {
        let asset = AVURLAsset(url: url)
        let times = await keyFrameTimes(asset: asset, duration: duration)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: Tuning.keyFrameMaxWidth, height: Tuning.keyFrameMaxWidth)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        var frames: [(TimeInterval, CGImage)] = []
        for time in times {
            if let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image {
                frames.append((time, image))
            }
        }

        var text = "Recording: \(url.lastPathComponent), \(Timecode.short(duration)) long.\n"
        if !frames.isEmpty {
            text += "Pictures from the recording, in order, at " + frames.map { Timecode.short($0.0) }.joined(separator: ", ") + ".\n"
        }
        if let transcript, !transcript.isEmpty {
            text += "\nTranscript:\n" + transcript.timedText + "\n"
        } else {
            text += "\nNo speech in this recording.\n"
        }
        return Bundle(text: text, frames: frames)
    }

    /// Samples small frames across the recording and measures how much each differs from the one before.
    private static func keyFrameTimes(asset: AVURLAsset, duration: TimeInterval) async -> [TimeInterval] {
        let count = min(120, max(8, Int(duration)))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 32, height: 32)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        var samples: [(time: TimeInterval, change: Double)] = []
        var previous: [UInt8]?
        for i in 0..<count {
            let time = duration * (Double(i) + 0.5) / Double(count)
            guard let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image,
                  let gray = grayscale(image) else { continue }
            if let previous, previous.count == gray.count {
                let diff = zip(previous, gray).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                samples.append((time, Double(diff) / Double(gray.count * 255)))
            }
            previous = gray
        }
        return KeyFrames.pick(samples: samples, duration: duration)
    }

    private static func grayscale(_ image: CGImage) -> [UInt8]? {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    /// Text first, then each picture, as separate clipboard items: chats that take several items get them all.
    static func copy(_ bundle: Bundle) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var items: [NSPasteboardWriting] = [bundle.text as NSString]
        items += bundle.frames.map { NSImage(cgImage: $0.image, size: .zero) }
        pasteboard.writeObjects(items)
    }

    /// The same set in a folder next to the recording, for chats that take one item at a time.
    static func save(_ bundle: Bundle, nextTo url: URL) -> URL? {
        let named = url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + " for AI", isDirectory: true)
        try? FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        try? bundle.text.write(to: named.appendingPathComponent("transcript.txt"), atomically: true, encoding: .utf8)
        for (index, frame) in bundle.frames.enumerated() {
            let name = String(format: "%02d at %@.jpg", index + 1, Timecode.short(frame.time).replacingOccurrences(of: ":", with: "."))
            guard let destination = CGImageDestinationCreateWithURL(named.appendingPathComponent(name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, frame.image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(destination)
        }
        return named
    }
}

/// Export GIF (F-23): up to 20 s, 640 px wide, 15 fps, saved next to the recording and copied.
enum GIFMaker {
    static func make(from url: URL, duration: TimeInterval) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let natural = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else { return nil }
        let source = natural.applying(transform)
        let size = GIFPlan.size(for: CGSize(width: abs(source.width), height: abs(source.height)))
        let times = GIFPlan.frameTimes(start: 0, end: duration)
        let out = url.deletingPathExtension().appendingPathExtension("gif")
        guard let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, times.count, nil) else { return nil }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / Tuning.gifFPS]] as CFDictionary

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = size
        let tolerance = CMTime(seconds: 0.5 / Tuning.gifFPS, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var added = 0
        for await result in generator.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            if let image = try? result.image {
                CGImageDestinationAddImage(destination, image, frameProperties)
                added += 1
            }
        }
        guard added > 0, CGImageDestinationFinalize(destination) else { return nil }
        return out
    }

    static func copy(_ gif: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        if let data = try? Data(contentsOf: gif) { item.setData(data, forType: NSPasteboard.PasteboardType(UTType.gif.identifier)) }
        item.setString(gif.absoluteString, forType: .fileURL)
        pasteboard.writeObjects([item])
    }
}
