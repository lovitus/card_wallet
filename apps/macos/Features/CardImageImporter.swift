import SwiftUI
import AppKit
import Vision
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct CardOCRResult: Equatable, Sendable {
    let cardNumber: String?
    let valid: String?
    let bank: String?
    let country: String?
    let cardCategory: String?
    let level: String?

    init(
        cardNumber: String? = nil,
        valid: String? = nil,
        bank: String? = nil,
        country: String? = nil,
        cardCategory: String? = nil,
        level: String? = nil
    ) {
        self.cardNumber = cardNumber
        self.valid = valid
        self.bank = bank
        self.country = country
        self.cardCategory = cardCategory
        self.level = level
    }

    var isEmpty: Bool {
        (cardNumber?.isEmpty ?? true)
            && (valid?.isEmpty ?? true)
            && (bank?.isEmpty ?? true)
            && (country?.isEmpty ?? true)
            && (level?.isEmpty ?? true)
    }
}

struct CardScanPayload: Sendable {
    let ocr: CardOCRResult
    let lowResAsset: CardImageAsset?
}

enum CardImageOCR {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let expiryRegex = try! NSRegularExpression(pattern: #"(?:^|\D)(0[1-9]|1[0-2])\s*[/\-\.]\s*(?:20)?(\d{2})(?:\D|$)"#)
    private static let embossedSlashExpiryRegex = try! NSRegularExpression(pattern: #"(?:^|\D)(0[1-9]|1[0-2])1(\d{2})(?:\D|$)"#)

    /// 扫描图片并同时返回高精度 OCR 字段与自动裁剪压缩后的低清卡面附件（长边 <= 720px，JPEG 0.68，<= 256 KB）。
    static func scan(from data: Data, suggestedName: String = "scan_card.jpg", assignFrontSide: Bool = true) -> CardScanPayload {
        guard !data.isEmpty, data.count <= CardImagePolicy.maximumInputBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return CardScanPayload(ocr: CardOCRResult(), lowResAsset: nil)
        }

        let exifOrientation = imageOrientation(from: source)
        let uprightImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 2200
        ] as CFDictionary)

        let rawImage = uprightImage ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
        guard let baseImage = rawImage else {
            return CardScanPayload(ocr: CardOCRResult(), lowResAsset: nil)
        }
        let handlerOrientation: CGImagePropertyOrientation = (uprightImage != nil) ? .up : exifOrientation

        // 1. 尝试检测卡面矩形并做透视展平裁剪，隔离背景杂讯并同时用于低清卡面快照
        let perspectiveROI = (uprightImage != nil) ? detectCardPerspectiveROI(in: baseImage) : nil

        var collectedLines: [String] = []
        if let roi = perspectiveROI {
            collectedLines.append(contentsOf: recognizeLines(in: roi, orientation: .up))
        }
        let primaryOCR = parse(lines: collectedLines)

        let finalOCR: CardOCRResult
        if perspectiveROI == nil || primaryOCR.cardNumber == nil || primaryOCR.valid == nil || primaryOCR.bank == nil {
            let fullLines = recognizeLines(in: baseImage, orientation: handlerOrientation)
            if collectedLines.isEmpty {
                finalOCR = parse(lines: fullLines)
            } else {
                let fallbackOCR = parse(lines: fullLines)
                let mergedOCR = parse(lines: collectedLines + fullLines)
                finalOCR = CardOCRResult(
                    cardNumber: primaryOCR.cardNumber ?? mergedOCR.cardNumber ?? fallbackOCR.cardNumber,
                    valid: primaryOCR.valid ?? mergedOCR.valid ?? fallbackOCR.valid,
                    bank: primaryOCR.bank ?? fallbackOCR.bank ?? mergedOCR.bank,
                    country: primaryOCR.country ?? fallbackOCR.country ?? mergedOCR.country,
                    cardCategory: primaryOCR.cardCategory ?? fallbackOCR.cardCategory ?? mergedOCR.cardCategory,
                    level: primaryOCR.level ?? fallbackOCR.level ?? mergedOCR.level
                )
            }
        } else {
            finalOCR = primaryOCR
        }

        let snapshotSource = perspectiveROI ?? baseImage
        let lowResData = CardImagePolicy.scanLowResJPEG(from: snapshotSource) ?? CardImagePolicy.scanLowResJPEG(from: data)
        let lowResAsset = lowResData.map { jpeg in
            CardImageAsset(
                mimeType: "image/jpeg",
                data: "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
                source: "scan_lowres",
                name: suggestedName.isEmpty ? "scan_card.jpg" : suggestedName,
                side: assignFrontSide ? "front" : nil
            )
        }
        return CardScanPayload(ocr: finalOCR, lowResAsset: lowResAsset)
    }

    static func scan(url: URL, assignFrontSide: Bool = true) -> CardScanPayload {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return CardScanPayload(ocr: CardOCRResult(), lowResAsset: nil)
        }
        defer { try? handle.close() }
        guard let raw = try? handle.read(upToCount: CardImagePolicy.maximumInputBytes + 1),
              raw.count <= CardImagePolicy.maximumInputBytes else {
            return CardScanPayload(ocr: CardOCRResult(), lowResAsset: nil)
        }
        return scan(from: raw, suggestedName: url.lastPathComponent, assignFrontSide: assignFrontSide)
    }

    /// 使用系统 Vision 离线识别银行卡图片中的卡号、有效期、发卡行、国家及等级。
    static func recognize(from data: Data) -> CardOCRResult {
        scan(from: data, assignFrontSide: false).ocr
    }

    static func recognize(asset: CardImageAsset) -> CardOCRResult {
        let payload = asset.data.range(of: "base64,").map { String(asset.data[$0.upperBound...]) } ?? asset.data
        guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else {
            return CardOCRResult()
        }
        return recognize(from: data)
    }

    static func recognize(url: URL) -> CardOCRResult {
        scan(url: url, assignFrontSide: false).ocr
    }

    private static func imageOrientation(from source: CGImageSource) -> CGImagePropertyOrientation {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return .up
        }
        if let raw = props[kCGImagePropertyOrientation] as? UInt32,
           let orientation = CGImagePropertyOrientation(rawValue: raw) {
            return orientation
        }
        if let num = props[kCGImagePropertyOrientation] as? NSNumber,
           let orientation = CGImagePropertyOrientation(rawValue: num.uint32Value) {
            return orientation
        }
        return .up
    }

    private static func detectCardPerspectiveROI(in cgImage: CGImage) -> CGImage? {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.52
        request.maximumAspectRatio = 0.75
        request.minimumSize = 0.22
        request.minimumConfidence = 0.55
        request.maximumObservations = 3

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil,
              let observations = request.results, !observations.isEmpty else {
            return nil
        }

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        guard width >= 120, height >= 80 else { return nil }

        let best = observations.max { lhs, rhs in
            rectangleScore(lhs, width: width, height: height) < rectangleScore(rhs, width: width, height: height)
        }
        guard let rectObs = best else { return nil }

        let ciImage = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: rectObs.topLeft.x * width, y: rectObs.topLeft.y * height), forKey: "inputTopLeft")
        filter.setValue(CIVector(x: rectObs.topRight.x * width, y: rectObs.topRight.y * height), forKey: "inputTopRight")
        filter.setValue(CIVector(x: rectObs.bottomLeft.x * width, y: rectObs.bottomLeft.y * height), forKey: "inputBottomLeft")
        filter.setValue(CIVector(x: rectObs.bottomRight.x * width, y: rectObs.bottomRight.y * height), forKey: "inputBottomRight")

        guard let output = filter.outputImage,
              output.extent.width >= 80, output.extent.height >= 50 else {
            return nil
        }
        return ciContext.createCGImage(output, from: output.extent)
    }

    private static func rectangleScore(_ obs: VNRectangleObservation, width: CGFloat, height: CGFloat) -> Double {
        let topW = hypot((obs.topRight.x - obs.topLeft.x) * width, (obs.topRight.y - obs.topLeft.y) * height)
        let leftH = hypot((obs.topLeft.x - obs.bottomLeft.x) * width, (obs.topLeft.y - obs.bottomLeft.y) * height)
        guard leftH > 1 else { return 0 }
        let aspect = Double(max(topW, leftH) / max(1, min(topW, leftH)))
        let aspectPenalty = abs(aspect - CardImagePolicy.cardAspectRatio)
        let area = Double(obs.boundingBox.width * obs.boundingBox.height)
        return Double(obs.confidence) * 2.0 + area - aspectPenalty
    }

    private static func recognizeLines(in cgImage: CGImage, orientation: CGImagePropertyOrientation) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        guard (try? handler.perform([request])) != nil,
              let results = request.results, !results.isEmpty else {
            return []
        }

        // 按归一化空间坐标做 Y 行聚类（自上而下 midY 降序）+ 行内 X 升序排列，避免卡面分块乱序
        let sortedByY = results.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var rows: [[VNRecognizedTextObservation]] = []
        for obs in sortedByY {
            if let lastIdx = rows.indices.last {
                let rowMidY = rows[lastIdx].reduce(CGFloat(0)) { $0 + $1.boundingBox.midY } / CGFloat(rows[lastIdx].count)
                if abs(obs.boundingBox.midY - rowMidY) < 0.032 {
                    rows[lastIdx].append(obs)
                    continue
                }
            }
            rows.append([obs])
        }

        var lines: [String] = []
        var alternateLines: [String] = []
        for row in rows {
            let xOrdered = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            let primaryTokens = xOrdered.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !primaryTokens.isEmpty {
                let joined = primaryTokens.joined(separator: " ")
                lines.append(joined)
                if primaryTokens.count > 1 {
                    lines.append(contentsOf: primaryTokens)
                }
            }
            for obs in xOrdered {
                for alt in obs.topCandidates(3).dropFirst() {
                    let text = alt.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && !lines.contains(text) {
                        alternateLines.append(text)
                    }
                }
            }
        }
        return lines + alternateLines
    }

    static func parse(lines: [String]) -> CardOCRResult {
        let trimmedLines = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !trimmedLines.isEmpty else { return CardOCRResult() }

        let detectedExpiry = extractBestExpiry(from: trimmedLines)
        let bestNumber = extractBestCardNumber(from: trimmedLines, detectedExpiry: detectedExpiry)
        let (detectedBank, detectedCountry) = extractBankAndCountry(from: trimmedLines)
        let detectedCategory = extractCardCategory(from: trimmedLines)
        let detectedLevel = extractCardLevel(from: trimmedLines, cardNumber: bestNumber)

        return CardOCRResult(
            cardNumber: bestNumber,
            valid: detectedExpiry,
            bank: detectedBank,
            country: detectedCountry,
            cardCategory: detectedCategory,
            level: detectedLevel
        )
    }

    // MARK: - 卡号候选纠错与 Luhn 评分

    private struct NumberCandidate {
        let digits: String
        let exact: Bool
        let score: Int
    }

    private static func extractBestCardNumber(from lines: [String], detectedExpiry: String?) -> String? {
        let expiryCompact = detectedExpiry?.replacingOccurrences(of: "/", with: "") ?? ""
        var seen = Set<String>()
        var scored: [NumberCandidate] = []

        func record(_ digits: String, exact: Bool) {
            guard (13...19).contains(digits.count), seen.insert("\(digits)-\(exact)").inserted else { return }
            let brand = CardBrand.detect(from: digits)
            let luhn = passesLuhn(digits)
            var score = 0
            if luhn { score += 100 }
            if brand != .unknown { score += 30 }
            if digits.count == 16 || (digits.count == 15 && brand == .amex) || (digits.count == 19 && brand == .unionpay) {
                score += 15
            }
            if exact { score += 10 }
            scored.append(NumberCandidate(digits: digits, exact: exact, score: score))
        }

        var chunkPool: [String] = []

        for line in lines {
            for (digits, exact) in digitSequences(from: line) {
                if (13...19).contains(digits.count) {
                    record(digits, exact: exact)
                } else if digits.count > 19 && digits.count <= 23 {
                    for len in [16, 19, 15] where len <= digits.count {
                        let startIdx = digits.startIndex
                        for offset in 0...(digits.count - len) {
                            let s = digits.index(startIdx, offsetBy: offset)
                            let e = digits.index(s, offsetBy: len)
                            record(String(digits[s..<e]), exact: exact)
                        }
                    }
                } else if (3...6).contains(digits.count) && digits != expiryCompact && !isLikelyYearOrServiceNumber(digits, line: line) {
                    if chunkPool.last != digits {
                        chunkPool.append(digits)
                    }
                }
            }
        }

        // 多行或多块拼合：支持 4-4-4-4（16位）、4-6-5（15位 Amex）、4-4-4-4-3（19位银联）
        if chunkPool.count >= 3 {
            for start in 0..<chunkPool.count {
                var acc = ""
                for idx in start..<min(chunkPool.count, start + 5) {
                    acc += chunkPool[idx]
                    if (13...19).contains(acc.count) {
                        record(acc, exact: false)
                    }
                    if acc.count >= 19 { break }
                }
            }
        }

        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.exact != rhs.exact { return lhs.exact && !rhs.exact }
            return lhs.digits.count > rhs.digits.count
        }.first?.digits
    }

    private static func isLikelyYearOrServiceNumber(_ digits: String, line: String) -> Bool {
        let upper = line.uppercased()
        if upper.contains("VALID") || upper.contains("THRU") || upper.contains("SINCE") || upper.contains("FROM") || upper.contains("EXP") {
            return true
        }
        if ["4008", "9555", "9558", "9556", "9559", "9553", "8008"].contains(digits) {
            return true
        }
        return false
    }

    /// 仅在数字占主导的候选行上执行凸印字符歧义替换，绝不污染银行名或 VALID THRU 文本。
    private static func digitSequences(from line: String) -> [(digits: String, exact: Bool)] {
        var results: [(String, Bool)] = []
        let pureDigits = String(line.filter(\.isNumber))
        if pureDigits.count >= 3 {
            results.append((pureDigits, true))
        }

        let upper = line.uppercased()
        let blockedWords = ["VALID", "THRU", "FROM", "SINCE", "GOOD", "MEMBER", "EXPIRES", "BANK", "CREDIT", "DEBIT"]
        guard !blockedWords.contains(where: { upper.contains($0) }) else {
            return results
        }

        let stripped = line.filter { !$0.isWhitespace && $0 != "-" && $0 != "·" && $0 != "•" }
        guard stripped.count >= 4 else { return results }

        var mapped = ""
        var digitOrLookalikeCount = 0
        for ch in stripped {
            if ch.isNumber {
                mapped.append(ch)
                digitOrLookalikeCount += 1
            } else if let replacement = ocrDigitSubstitution(for: ch) {
                mapped.append(replacement)
                digitOrLookalikeCount += 1
            }
        }
        let ratio = Double(digitOrLookalikeCount) / Double(stripped.count)
        if ratio >= 0.75, mapped.count >= 4, mapped != pureDigits {
            results.append((mapped, false))
        }
        return results
    }

    private static func ocrDigitSubstitution(for ch: Character) -> Character? {
        switch ch {
        case "O", "o", "Q", "D": return "0"
        case "I", "l", "|", "!": return "1"
        case "Z", "z": return "2"
        case "S", "s": return "5"
        case "G", "b": return "6"
        case "B": return "8"
        default: return nil
        }
    }

    // MARK: - 有效期识别（区分 VALID FROM / MEMBER SINCE 与 VALID THRU / EXP）

    private struct ExpiryCandidate {
        let formatted: String
        let monthIndex: Int
        let score: Int
    }

    private static func extractBestExpiry(from lines: [String]) -> String? {
        var candidates: [ExpiryCandidate] = []

        for (idx, line) in lines.enumerated() {
            let upper = line.uppercased()
            let prevUpper = idx > 0 ? lines[idx - 1].uppercased() : ""
            let context = prevUpper + " " + upper

            let hasThru = context.contains("THRU") || context.contains("EXP") || context.contains("UNTIL")
                || context.contains("GOOD") || line.contains("有效期") || line.contains("到期")
            let hasFrom = (upper.contains("FROM") || upper.contains("SINCE")) && !upper.contains("THRU") && !upper.contains("EXP")

            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = expiryRegex.matches(in: line, range: nsRange)

            if !matches.isEmpty {
                for (mIdx, match) in matches.enumerated() {
                    guard let mRange = Range(match.range(at: 1), in: line),
                          let yRange = Range(match.range(at: 2), in: line),
                          let month = Int(line[mRange]),
                          let yy = Int(line[yRange]),
                          (1...12).contains(month),
                          (15...49).contains(yy) else { continue }
                    var score = 10
                    if matches.count >= 2 {
                        // 同一行并排印有 VALID FROM 与 VALID THRU 两个日期时，后者/较晚者为到期日
                        score += (mIdx == matches.count - 1) ? 45 : -35
                    } else if hasThru {
                        score += 50
                    } else if hasFrom {
                        score -= 50
                    }
                    candidates.append(ExpiryCandidate(
                        formatted: String(format: "%02d/%02d", month, yy),
                        monthIndex: (2000 + yy) * 12 + month,
                        score: score
                    ))
                }
            } else if hasThru {
                // 凸印斜杠 / 被误识为 1 的容错（仅在明确带有 THRU/EXP 上下文时启用，如 08129 -> 08/29）
                if let match = embossedSlashExpiryRegex.firstMatch(in: line, range: nsRange),
                   let mRange = Range(match.range(at: 1), in: line),
                   let yRange = Range(match.range(at: 2), in: line),
                   let month = Int(line[mRange]),
                   let yy = Int(line[yRange]),
                   (1...12).contains(month),
                   (20...45).contains(yy) {
                    candidates.append(ExpiryCandidate(
                        formatted: String(format: "%02d/%02d", month, yy),
                        monthIndex: (2000 + yy) * 12 + month,
                        score: 35
                    ))
                }
            }
        }

        return candidates.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.monthIndex > rhs.monthIndex
        }.first?.formatted
    }

    // MARK: - 发卡行、国家、卡类别与等级推断

    private static let issuerCountryHints: [(keywords: [String], country: String)] = [
        (["中银香港", "恒生", "众安", "汇立", "天星", "理慧", "mox", "za bank", "hang seng", "bochk", "工银亚洲", "建行亚洲", "交银香港", "招商永隆", "信银国际", "中信银行（国际）"], "香港特别行政区"),
        (["大丰银行", "澳门国际银行", "澳门商业银行", "大西洋银行", "工银澳门", "中国银行澳门"], "澳门特别行政区"),
        (["中国信托", "国泰世华", "台北富邦", "玉山银行", "台新银行", "兆丰", "永丰银行", "第一银行", "华南银行"], "台湾"),
        (["摩根大通", "chase", "bank of america", "美国银行", "wells fargo", "富国银行", "capital one", "discover", "u.s. bank", "charles schwab", "sofi", "amex us"], "美国"),
        (["星展", "dbs", "ocbc", "华侨银行", "uob", "大华银行"], "新加坡"),
        (["三菱日联", "三井住友", "瑞穗", "smbc", "mufg", "mizuho", "rakuten", "jcb"], "日本"),
        (["巴克莱", "barclays", "lloyds", "natwest", "monzo", "starling", "halifax"], "英国"),
        (["加拿大皇家", "td bank", "scotiabank", "bmo", "cibc"], "加拿大"),
        (["工商银行", "建设银行", "农业银行", "中国银行", "交通银行", "邮储银行", "招商银行", "中信银行", "光大银行", "华夏银行", "民生银行", "平安银行", "兴业银行", "浦发银行", "广发银行", "北京银行", "上海银行", "江苏银行", "宁波银行", "南京银行", "杭州银行", "浙商银行", "渤海银行"], "中国")
    ]

    private static func extractBankAndCountry(from lines: [String]) -> (bank: String?, country: String?) {
        var matchedBank: String?
        for line in lines {
            if let issuer = WalletLogoCatalog.shared.match(name: line) {
                matchedBank = issuer.name
                break
            }
        }
        let combined = (lines + [matchedBank ?? ""]).joined(separator: " ").lowercased()
        var matchedCountry: String?
        for entry in issuerCountryHints {
            if entry.keywords.contains(where: { combined.contains($0.lowercased()) }) {
                matchedCountry = entry.country
                break
            }
        }
        return (matchedBank, matchedCountry)
    }

    private static func extractCardCategory(from lines: [String]) -> String? {
        let joined = lines.joined(separator: " ").lowercased()
        if joined.contains("debit") || joined.contains("储蓄卡") || joined.contains("儲蓄卡") || joined.contains("借记卡") || joined.contains("借記卡") {
            return "debit"
        }
        return nil
    }

    private static func extractCardLevel(from lines: [String], cardNumber: String?) -> String? {
        let joined = lines.joined(separator: " ").lowercased()
        let detectedBrand = CardBrand.detect(from: cardNumber ?? "", level: joined)
        if joined.contains("world elite") || joined.contains("世界之极") || joined.contains("世界之極") {
            return "万事达-世界之极卡"
        }
        if joined.contains("infinite") || joined.contains("无限") || joined.contains("無限") {
            return "Visa-无限卡"
        }
        if joined.contains("signature") || joined.contains("御玺") || joined.contains("御璽") {
            return "Visa-御玺卡"
        }
        if joined.contains("钻石") || joined.contains("鑽石") || joined.contains("diamond") {
            return "银联-钻石卡"
        }
        let brandPrefix: String? = {
            switch detectedBrand {
            case .unionpay: return "银联"
            case .visa: return "Visa"
            case .mastercard: return "万事达"
            case .jcb: return "JCB"
            case .amex: return "美国运通"
            default: return nil
            }
        }()
        if joined.contains("platinum") || joined.contains("白金"), let prefix = brandPrefix {
            return "\(prefix)-白金卡"
        }
        if (joined.contains("world") || joined.contains("世界卡")) && detectedBrand == .mastercard {
            return "万事达-世界卡"
        }
        if (joined.contains("gold") || joined.contains("金卡")) && !joined.contains("黑金"), let prefix = brandPrefix {
            return "\(prefix)-金卡"
        }
        return nil
    }

    static func passesLuhn(_ digits: String) -> Bool {
        guard digits.count >= 13 else { return false }
        var sum = 0
        var shouldDouble = false
        for ch in digits.reversed() {
            guard let digit = ch.wholeNumberValue else { return false }
            if shouldDouble {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
            shouldDouble.toggle()
        }
        return sum % 10 == 0
    }
}

enum CardImageImporter {
    static func read(_ urls: [URL]) -> [CardImageAsset] {
        urls.compactMap { url in
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            guard let raw = try? handle.read(upToCount: CardImagePolicy.maximumInputBytes + 1),
                  let jpeg = CardImagePolicy.jpeg(from: raw) else { return nil }
            return CardImageAsset(mimeType: "image/jpeg", data: "data:image/jpeg;base64,\(jpeg.base64EncodedString())", source: "mac_upload", name: url.lastPathComponent)
        }
    }
}

// MARK: - 快捷扫描识卡与“初始扫描”一键保存弹窗

struct CardQuickScanSheet: View {
    let existingCards: [SharedCard]
    let defaultCategory: String
    let onQuickSaveInitialScan: (SharedCard) -> Void
    let onContinueEditing: (SharedCard) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletIsLocked) private var isLocked
    @Environment(\.walletSheetSize) private var sheetSize

    @State private var isPickingFile = false
    @State private var isScanning = false
    @State private var isTargetedByDrop = false
    @State private var errorMessage = ""
    @State private var payload: CardScanPayload?
    @State private var scanTask: Task<Void, Never>?

    private var cleanDigits: String {
        WalletCardRules.normalizedDigits(payload?.ocr.cardNumber ?? "")
    }

    private var duplicateCards: [SharedCard] {
        guard cleanDigits.count >= 8 else { return [] }
        return existingCards.filter { WalletCardRules.normalizedDigits($0.cardNumber) == cleanDigits }
    }

    var body: some View {
        Group {
            if isLocked {
                LockScreenView()
            } else {
                VStack(spacing: 0) {
                    WalletSheetHeader(
                        title: "扫描识卡",
                        subtitle: String(localized: "导入或粘贴卡面照片，自动保存低清正面图，可一键存为“初始扫描”稍后补全。"),
                        icon: "viewfinder"
                    ) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .help("关闭")
                            .accessibilityLabel("关闭")
                            .keyboardShortcut(.cancelAction)
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            dropAndImportArea
                            if !errorMessage.isEmpty {
                                Label(errorMessage, systemImage: "exclamationmark.triangle")
                                    .font(.caption)
                                    .foregroundStyle(palette.warning)
                            }
                            if let payload {
                                scanResultPreview(payload)
                            }
                        }
                        .padding(22)
                        .walletTracklessScroll()
                    }
                    .scrollContentBackground(.hidden)

                    footerBar
                }
            }
        }
        .modifier(WalletThemeModifier())
        .frame(width: min(sheetSize.width, 680), height: min(sheetSize.height, 560))
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let first = urls.first {
                runScanFromURL(first)
            }
        }
        .onDisappear { scanTask?.cancel() }
    }

    private var dropAndImportArea: some View {
        VStack(spacing: 12) {
            if isScanning {
                ProgressView("正在离线识别卡面信息…")
                    .padding(.vertical, 18)
            } else {
                Image(systemName: "creditcard.viewfinder")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(palette.accent)
                Text("拖入实体卡照片，或从文件 / 剪贴板导入")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("全程在 Mac 本机通过 Vision 离线识别，自动生成低清卡面快照（≤ 720px）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button {
                        isPickingFile = true
                    } label: {
                        Label("选择图片…", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: pasteFromClipboard) {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            isTargetedByDrop ? palette.selection : palette.surface.opacity(0.72),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isTargetedByDrop ? palette.accent : palette.edge, style: StrokeStyle(lineWidth: isTargetedByDrop ? 1.6 : 1, dash: [6, 4]))
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $isTargetedByDrop) { providers in
            handleDrop(providers: providers)
        }
    }

    @ViewBuilder
    private func scanResultPreview(_ current: CardScanPayload) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("识别结果预览", systemImage: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Spacer()
                if current.lowResAsset != nil {
                    Text("已附带低清卡面（正面）")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.success)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.success.opacity(0.12), in: Capsule())
                }
            }

            HStack(alignment: .top, spacing: 16) {
                if let asset = current.lowResAsset {
                    CardImageView(asset: asset, pixels: 420, contentMode: .fill)
                        .frame(width: 190, height: 120)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.line, lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        WalletFieldValue(title: "发卡银行", value: current.ocr.bank ?? String(localized: "待补充"))
                        WalletFieldValue(title: "国家/地区", value: current.ocr.country ?? String(localized: "待补充"))
                    }
                    HStack(spacing: 12) {
                        WalletFieldValue(title: "银行卡号", value: formattedPreviewNumber(current.ocr.cardNumber))
                        WalletFieldValue(title: "有效期", value: current.ocr.valid ?? String(localized: "待补充"))
                    }
                    if let level = current.ocr.level, !level.isEmpty {
                        WalletFieldValue(title: "卡片等级", value: level)
                    }
                }
            }

            if !duplicateCards.isEmpty {
                let names = duplicateCards.prefix(2).map { card in
                    let bank = card.bank.isEmpty ? String(localized: "待补充银行") : card.bank
                    let tail = String(card.cardNumber.suffix(4))
                    return "\(bank)（尾号 \(tail)）"
                }.joined(separator: "、")
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.warning)
                    Text("检测到卡包中已存在相同卡号的卡片：\(names)。若非双币种或补换新卡，请留意避免重复保存。")
                        .font(.caption)
                        .foregroundStyle(palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.warning.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .modifier(WalletSurface(padding: 16))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Text("“初始扫描”允许暂缺字段直接保存，稍后可在列表筛选集中补全。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("取消") { dismiss() }
            Button("继续编辑完善") {
                guard let draft = buildDraftCard(initialScan: false) else { return }
                dismiss()
                onContinueEditing(draft)
            }
            .disabled(payload == nil || isScanning)
            Button("直接保存（初始扫描）") {
                guard let quickCard = buildDraftCard(initialScan: true) else { return }
                onQuickSaveInitialScan(quickCard)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .disabled(payload == nil || isScanning)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(palette.surface.opacity(0.45))
        .overlay(alignment: .top) { palette.line.frame(height: 1) }
    }

    private func buildDraftCard(initialScan: Bool) -> SharedCard? {
        guard let current = payload else { return nil }
        let now = DateCalculator.timestamp(from: Date())
        let category = current.ocr.cardCategory ?? (defaultCategory == "debit" ? "debit" : "credit")
        return SharedCard(
            id: UUID().uuidString,
            cardCategory: category,
            country: current.ocr.country ?? "",
            bank: current.ocr.bank ?? "",
            cardNumber: current.ocr.cardNumber ?? "",
            level: current.ocr.level,
            type: current.ocr.country == "中国" ? "CNY" : (current.ocr.country == "香港特别行政区" ? "HKD" : (current.ocr.country == "美国" ? "USD" : "")),
            limit: 0,
            valid: current.ocr.valid ?? "",
            annualFee: 0,
            isQualified: category == "debit" ? "" : "2",
            lastModifyTime: now,
            isSharedLimit: category != "debit",
            isFavorite: false,
            cardImages: current.lowResAsset.map { [$0] } ?? [],
            createdAt: now,
            isInitialScan: initialScan
        )
    }

    private func formattedPreviewNumber(_ number: String?) -> String {
        guard let number, !number.isEmpty else { return String(localized: "待补充") }
        var out = ""
        for (idx, ch) in number.enumerated() {
            if idx > 0 && idx % 4 == 0 { out.append(" ") }
            out.append(ch)
        }
        return out
    }

    private func runScanFromURL(_ url: URL) {
        isScanning = true
        errorMessage = ""
        scanTask?.cancel()
        scanTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                CardImageOCR.scan(url: url, assignFrontSide: true)
            }.value
            guard !Task.isCancelled else { return }
            isScanning = false
            if result.lowResAsset == nil && result.ocr.isEmpty {
                errorMessage = String(localized: "未能读取该图片，请换用清晰的 JPG 或 PNG 图片重试。")
            } else {
                payload = result
            }
        }
    }

    private func runScanFromData(_ data: Data, name: String) {
        isScanning = true
        errorMessage = ""
        scanTask?.cancel()
        scanTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                CardImageOCR.scan(from: data, suggestedName: name, assignFrontSide: true)
            }.value
            guard !Task.isCancelled else { return }
            isScanning = false
            if result.lowResAsset == nil && result.ocr.isEmpty {
                errorMessage = String(localized: "未能读取图片内容，请检查图片大小或格式后重试。")
            } else {
                payload = result
            }
        }
    }

    private func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            runScanFromURL(first)
            return
        }
        if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let image = images.first,
           let tiff = image.tiffRepresentation {
            runScanFromData(tiff, name: "clipboard_scan.jpg")
            return
        }
        errorMessage = String(localized: "剪贴板中未找到图片，请先复制卡面截图或照片。")
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = item as? URL
                }
                if let url {
                    Task { @MainActor in self.runScanFromURL(url) }
                }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                if let data {
                    Task { @MainActor in self.runScanFromData(data, name: "dropped_scan.jpg") }
                }
            }
            return true
        }
        return false
    }
}
