import XCTest
@testable import CreditCardMac

final class CardAttachmentTests: XCTestCase {
    @MainActor
    func testAttachmentDecoderSupportsDataURLsAndRawBase64() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "AppIcon", withExtension: "png"))
        let payload = try Data(contentsOf: url).base64EncodedString()
        for value in [payload, "data:image/png;base64," + payload] {
            let asset = CardImageAsset(data: value, name: "test-only")
            let image = await CardImageCache(readLock: { false }).image(for: asset, pixels: 240)
            XCTAssertNotNil(image)
            XCTAssertLessThanOrEqual(image?.size.width ?? 0, 240)
            XCTAssertLessThanOrEqual(image?.size.height ?? 0, 240)
        }
    }

    @MainActor
    func testDamagedAttachmentDoesNotProduceAnImage() async {
        let image = await CardImageCache(readLock: { false }).image(for: CardImageAsset(data: "not-an-image"), pixels: 240)
        XCTAssertNil(image)
    }

    func testScanLowResAndCroppedJPEGStayWithinContractBounds() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "AppIcon", withExtension: "png"))
        let raw = try Data(contentsOf: url)
        let lowRes = try XCTUnwrap(CardImagePolicy.scanLowResJPEG(from: raw))
        XCTAssertLessThanOrEqual(lowRes.count, CardImagePolicy.scanMaximumStoredBytes)
        let lowResBitmap = try XCTUnwrap(NSBitmapImageRep(data: lowRes))
        XCTAssertLessThanOrEqual(max(lowResBitmap.pixelsWide, lowResBitmap.pixelsHigh), CardImagePolicy.scanMaximumEdge)

        let source = try XCTUnwrap(CGImageSourceCreateWithData(raw as CFData, nil))
        let cgImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let cropped = try XCTUnwrap(
            CardImagePolicy.croppedJPEG(
                from: cgImage,
                normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.793, height: 0.5),
                quarterTurnsClockwise: 1
            )
        )
        XCTAssertLessThanOrEqual(cropped.count, CardImagePolicy.maximumStoredBytes)
        let croppedBitmap = try XCTUnwrap(NSBitmapImageRep(data: cropped))
        XCTAssertGreaterThan(croppedBitmap.pixelsWide, croppedBitmap.pixelsHigh)
    }
}
