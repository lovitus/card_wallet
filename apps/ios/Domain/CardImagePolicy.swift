import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum CardImagePolicy {
    static let maximumCount = 20
    static let maximumInputBytes = 10 * 1024 * 1024
    static let maximumStoredBytes = 2 * 1024 * 1024
    static let maximumEdge = 1600

    static let scanMaximumEdge = 720
    static let scanCompressionQuality: Double = 0.68
    static let scanMaximumStoredBytes = 256 * 1024
    static let cardAspectRatio: Double = 1.586

    static func canAppend(existing: Int, incoming: Int) -> Bool {
        incoming > 0 && existing >= 0 && existing + incoming <= maximumCount
    }

    /// Only newly selected images are normalized. Existing attachments remain unchanged.
    static func jpeg(from raw: Data) -> Data? {
        encodeJPEG(
            from: raw,
            maxEdge: maximumEdge,
            quality: 0.84,
            maxStoredBytes: maximumStoredBytes
        )
    }

    /// Low-resolution preset for automatic card scan snapshots (`<= 720px`, quality `0.68`, `<= 256 KB`).
    nonisolated static func scanLowResJPEG(from raw: Data) -> Data? {
        let attempts: [(edge: Int, quality: Double)] = [
            (scanMaximumEdge, scanCompressionQuality),
            (scanMaximumEdge, 0.56),
            (600, 0.50),
            (480, 0.45)
        ]
        for attempt in attempts {
            if let encoded = encodeJPEG(
                from: raw,
                maxEdge: attempt.edge,
                quality: attempt.quality,
                maxStoredBytes: scanMaximumStoredBytes
            ) {
                return encoded
            }
        }
        return nil
    }

    nonisolated static func scanLowResJPEG(from cgImage: CGImage) -> Data? {
        let raw = NSMutableData()
        guard let initialDest = CGImageDestinationCreateWithData(raw, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(initialDest, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(initialDest) else { return nil }
        return scanLowResJPEG(from: raw as Data)
    }

    nonisolated static func normalizedJPEG(from cgImage: CGImage) -> Data? {
        let raw = NSMutableData()
        guard let initialDest = CGImageDestinationCreateWithData(raw, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(initialDest, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(initialDest) else { return nil }
        return encodeJPEG(
            from: raw as Data,
            maxEdge: maximumEdge,
            quality: 0.84,
            maxStoredBytes: maximumStoredBytes
        )
    }

    private nonisolated static func encodeJPEG(
        from raw: Data,
        maxEdge: Int,
        quality: Double,
        maxStoredBytes: Int
    ) -> Data? {
        guard !raw.isEmpty, raw.count <= maximumInputBytes,
              let source = CGImageSourceCreateWithData(raw as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= maxStoredBytes else { return nil }
        return output as Data
    }
}
