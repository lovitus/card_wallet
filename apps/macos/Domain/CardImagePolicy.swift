import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum CardImagePolicy {
    static let maximumCount = 20
    static let maximumInputBytes = 10 * 1024 * 1024
    static let maximumStoredBytes = 2 * 1024 * 1024
    static let maximumEdge = 1600

    static let scanMaximumEdge = 720
    static let scanCompressionQuality = 0.68
    static let scanMaximumStoredBytes = 262_144
    static let cardAspectRatio = 1.586

    static func canAppend(existing: Int, incoming: Int) -> Bool {
        incoming > 0 && existing >= 0 && existing + incoming <= maximumCount
    }

    /// Only newly selected images are normalized. Existing attachments remain unchanged.
    static func jpeg(from raw: Data) -> Data? {
        guard !raw.isEmpty, raw.count <= maximumInputBytes,
              let source = CGImageSourceCreateWithData(raw as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumEdge
              ] as CFDictionary) else { return nil }
        return encodeJPEG(image, quality: 0.84, maxBytes: maximumStoredBytes)
    }

    /// Low-resolution snapshot auto-saved during card scan.
    static func scanLowResJPEG(from raw: Data) -> Data? {
        guard !raw.isEmpty, raw.count <= maximumInputBytes,
              let source = CGImageSourceCreateWithData(raw as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: scanMaximumEdge
              ] as CFDictionary) else { return nil }
        return encodeBoundedJPEG(image, initialQuality: scanCompressionQuality, maxBytes: scanMaximumStoredBytes)
    }

    static func scanLowResJPEG(from cgImage: CGImage) -> Data? {
        let scaled = downscaledCGImage(cgImage, maxEdge: scanMaximumEdge) ?? cgImage
        return encodeBoundedJPEG(scaled, initialQuality: scanCompressionQuality, maxBytes: scanMaximumStoredBytes)
    }

    static func croppedJPEG(from cgImage: CGImage, normalizedRect: CGRect, quarterTurnsClockwise: Int = 0) -> Data? {
        guard let rotated = rotatedCGImage(cgImage, quarterTurnsClockwise: quarterTurnsClockwise) else { return nil }
        let width = CGFloat(rotated.width)
        let height = CGFloat(rotated.height)
        guard width >= 2, height >= 2 else { return nil }

        let clampedX = min(max(0, normalizedRect.origin.x), 0.98)
        let clampedY = min(max(0, normalizedRect.origin.y), 0.98)
        let clampedW = min(max(0.02, normalizedRect.size.width), 1.0 - clampedX)
        let clampedH = min(max(0.02, normalizedRect.size.height), 1.0 - clampedY)

        let pixelRect = CGRect(
            x: (clampedX * width).rounded(.down),
            y: (clampedY * height).rounded(.down),
            width: max(1, (clampedW * width).rounded()),
            height: max(1, (clampedH * height).rounded())
        ).intersection(CGRect(x: 0, y: 0, width: width, height: height))

        guard !pixelRect.isEmpty, let cropped = rotated.cropping(to: pixelRect) else { return nil }
        let finalImage = downscaledCGImage(cropped, maxEdge: maximumEdge) ?? cropped
        return encodeBoundedJPEG(finalImage, initialQuality: 0.84, maxBytes: maximumStoredBytes)
    }

    static func rotatedCGImage(_ cgImage: CGImage, quarterTurnsClockwise: Int) -> CGImage? {
        let turns = ((quarterTurnsClockwise % 4) + 4) % 4
        if turns == 0 { return cgImage }
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        let dstSize = (turns % 2 == 1) ? CGSize(width: srcH, height: srcW) : CGSize(width: srcW, height: srcH)
        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: Int(dstSize.width),
            height: Int(dstSize.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.translateBy(x: dstSize.width / 2, y: dstSize.height / 2)
        // CoreGraphics has bottom-left origin, so clockwise rotation is negative angle.
        ctx.rotate(by: -CGFloat(turns) * (.pi / 2))
        ctx.draw(cgImage, in: CGRect(x: -srcW / 2, y: -srcH / 2, width: srcW, height: srcH))
        return ctx.makeImage()
    }

    static func downscaledCGImage(_ cgImage: CGImage, maxEdge: Int) -> CGImage? {
        let longest = max(cgImage.width, cgImage.height)
        guard longest > maxEdge, maxEdge > 0 else { return cgImage }
        let scale = Double(maxEdge) / Double(longest)
        let targetW = max(1, Int((Double(cgImage.width) * scale).rounded()))
        let targetH = max(1, Int((Double(cgImage.height) * scale).rounded()))
        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage()
    }

    private static func encodeBoundedJPEG(_ image: CGImage, initialQuality: Double, maxBytes: Int) -> Data? {
        for quality in [initialQuality, 0.56, 0.44, 0.32] where quality <= initialQuality {
            if let data = encodeJPEG(image, quality: quality, maxBytes: maxBytes) {
                return data
            }
        }
        return nil
    }

    private static func encodeJPEG(_ image: CGImage, quality: Double, maxBytes: Int) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= maxBytes else { return nil }
        return output as Data
    }
}
