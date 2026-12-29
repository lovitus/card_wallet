import SwiftUI
import AppKit
import ImageIO

enum CardFaceSide: String, CaseIterable, Identifiable {
    case front
    case back
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .front: return "正面"
        case .back: return "背面"
        }
    }
}

struct WalletInitialScanBadge: View {
    @Environment(\.walletPalette) private var palette

    var body: some View {
        HStack(spacing: 3.5) {
            Image(systemName: "viewfinder")
                .accessibilityHidden(true)
            Text("初始扫描")
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(palette.warning)
        .padding(.horizontal, 6)
        .padding(.vertical, 3.5)
        .background(palette.warning.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.warning.opacity(0.28), lineWidth: 0.8))
        .fixedSize()
    }
}

struct WalletAnnualBadge: View {
    let card: SharedCard
    @Environment(\.walletPalette) private var palette
    private var label: LocalizedStringKey {
        if card.cardCategory == "debit" { return "储蓄卡" }
        switch card.isQualified {
        case "1": return "已达标"
        case "2": return "待确认"
        case "3": return "终免年费"
        default: return "未填写"
        }
    }
    private var color: Color {
        card.cardCategory == "debit" ? .secondary : card.isQualified == "2" ? palette.warning : palette.accent
    }

    var body: some View {
        HStack(spacing: 4) {
            if card.cardCategory != "debit" {
                Image(systemName: card.isQualified == "3" ? "infinity" : card.isQualified == "1" ? "checkmark" : "clock")
                    .accessibilityHidden(true)
            }
            Text(label)
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(color).padding(.horizontal, 6).padding(.vertical, 4)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        .fixedSize()
    }
}

struct WalletCardFace: View {
    let card: SharedCard
    var side: CardFaceSide = .front
    @Environment(\.walletPalette) private var palette

    private var frontAsset: CardImageAsset? {
        card.cardImages.first { $0.side == "front" }
    }
    private var backAsset: CardImageAsset? {
        card.cardImages.first { $0.side == "back" }
    }
    private var displayBank: String {
        let trimmed = card.bank.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "待补充银行") : trimmed
    }
    private var digitsOnly: String {
        WalletCardRules.normalizedDigits(card.cardNumber)
    }
    private var maskedNumber: String {
        guard !digitsOnly.isEmpty else { return String(localized: "待补充卡号") }
        return "••••   ••••   \(String(digitsOnly.suffix(4)))"
    }

    private var accessibilityCardLabel: String {
        if digitsOnly.isEmpty {
            return "\(displayBank)，\(String(localized: "待补充卡号"))"
        }
        return "\(displayBank)，\(String(localized: "尾号 \(String(digitsOnly.suffix(4)))"))"
    }

    var body: some View {
        ZStack {
            if side == .front {
                if let frontAsset {
                    customPhotoFace(asset: frontAsset, isFront: true)
                } else {
                    vectorFrontFace
                }
            } else {
                if let backAsset {
                    customPhotoFace(asset: backAsset, isFront: false)
                } else {
                    vectorBackFace
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.42), .white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityCardLabel))
    }

    private func customPhotoFace(asset: CardImageAsset, isFront: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                CardImageView(asset: asset, pixels: 720, contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.58)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        if card.isInitialScan && isFront {
                            Text("初始扫描")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.orange.opacity(0.88), in: Capsule())
                        }
                        Spacer()
                        Text(isFront ? "正面" : "背面")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.45), in: Capsule())
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline) {
                        Text(displayBank)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        if !digitsOnly.isEmpty {
                            Text("•••• \(String(digitsOnly.suffix(4)))")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        }
                    }
                    .foregroundStyle(.white)
                }
                .padding(11)
            }
        }
    }

    private var vectorFrontFace: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(colors: palette.cardGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    // 细腻金属漫反射高光层，适配冰蓝与森绿皮肤
                    LinearGradient(
                        colors: [.white.opacity(0.18), .clear, .black.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.16), lineWidth: 1).frame(width: 220, height: 220).offset(x: 93, y: -105)
                        Circle().stroke(.white.opacity(0.11), lineWidth: 1).frame(width: 220, height: 220).offset(x: 65, y: -128)
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    WalletBankLogo(bank: card.bank, country: card.country, onCard: true, width: 32, height: 27)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(displayBank).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(card.level?.isEmpty == false ? card.level! : (card.cardCategory == "debit" ? String(localized: "储蓄卡") : String(localized: "信用卡")))
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.88)).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if card.isInitialScan {
                        Text("初始扫描")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.orange.opacity(0.82), in: Capsule())
                    } else {
                        Image(systemName: "wave.3.right").font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.86))
                            .accessibilityHidden(true)
                    }
                }

                Spacer(minLength: 2)

                HStack(spacing: 9) {
                    emvChipMotif
                    Text(maskedNumber)
                        .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                        .tracking(0.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }

                Spacer(minLength: 2)

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("VALID THRU")
                            .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.65))
                        Text((card.valid?.isEmpty == false) ? card.valid! : "—")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    }
                    if let alias = card.alias, !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("·  \(alias)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    CardBrandIcon(brand: CardBrand.detect(from: card.cardNumber, level: card.level), onCard: true, width: 42, height: 24)
                }
            }
            .padding(14)
            .foregroundStyle(.white)
        }
    }

    private var emvChipMotif: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(
                LinearGradient(
                    colors: [Color(hex: 0xF0DFB4).opacity(0.92), Color(hex: 0xC6A86B).opacity(0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 24, height: 17)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(.white.opacity(0.35), lineWidth: 0.7)
            )
            .overlay(
                HStack(spacing: 5) {
                    Rectangle().fill(.black.opacity(0.18)).frame(width: 0.7)
                    Rectangle().fill(.black.opacity(0.18)).frame(width: 0.7)
                }
            )
            .accessibilityHidden(true)
    }

    private var vectorBackFace: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: palette.cardGradient.reversed(), startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Color.black.opacity(0.14))

            VStack(alignment: .leading, spacing: 8) {
                Rectangle()
                    .fill(Color.black.opacity(0.72))
                    .frame(height: 24)
                    .padding(.top, 12)

                HStack(spacing: 8) {
                    HStack {
                        Text(digitsOnly.isEmpty ? "••••" : String(digitsOnly.suffix(4)))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.black.opacity(0.65))
                        Spacer()
                        Text((card.cvv?.isEmpty == false) ? "CVV •••" : "CVV —")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.black.opacity(0.8))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)

                Spacer(minLength: 2)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text([card.country, (card.type ?? "").uppercased()].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                        Text(card.cardCategory == "debit"
                             ? String(localized: "储蓄卡背面视图")
                             : (card.accountBillDate?.isEmpty == false && card.dueDate?.isEmpty == false
                                ? String(localized: "账单 \(card.accountBillDate!) 日 · 还款 \(card.dueDate!) 日")
                                : displayBank))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer()
                    CardBrandIcon(brand: CardBrand.detect(from: card.cardNumber, level: card.level), onCard: true, width: 36, height: 20)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
    }
}

/// 支持正反面交互切换的实体卡面展示容器（尊重系统减少动态效果与减少透明度设置）。
struct WalletCardFlipShowcase: View {
    let card: SharedCard
    var height: CGFloat = 152
    @State private var side: CardFaceSide = .front
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletAnimation) private var walletAnimation

    private var hasFrontPhoto: Bool { card.cardImages.contains { $0.side == "front" } }
    private var hasBackPhoto: Bool { card.cardImages.contains { $0.side == "back" } }

    var body: some View {
        VStack(spacing: 8) {
            WalletCardFace(card: card, side: side)
                .frame(height: height)
                .onTapGesture {
                    toggleSide()
                }

            HStack(spacing: 6) {
                ForEach(CardFaceSide.allCases) { item in
                    let active = side == item
                    let hasPhoto = (item == .front && hasFrontPhoto) || (item == .back && hasBackPhoto)
                    Button {
                        guard side != item else { return }
                        if let walletAnimation {
                            withAnimation(walletAnimation) { side = item }
                        } else {
                            side = item
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if hasPhoto {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 9))
                            }
                            Text(item.title)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? palette.accent : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(active ? palette.selection : palette.surface.opacity(0.55), in: Capsule())
                        .overlay(Capsule().stroke(active ? palette.accent.opacity(0.32) : palette.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button(action: toggleSide) {
                    Label("翻转卡面", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("切换查看卡片正面与背面")
            }
        }
        .onChange(of: card.id) { _, _ in side = .front }
    }

    private func toggleSide() {
        let next: CardFaceSide = side == .front ? .back : .front
        if let walletAnimation {
            withAnimation(walletAnimation) { side = next }
        } else {
            side = next
        }
    }
}

struct CardDetailView: View {
    let card: SharedCard
    var onEdit: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletIsLocked) private var isLocked
    @Environment(\.walletSheetSize) private var sheetSize
    private var isCredit: Bool { card.cardCategory != "debit" }
    private var displayBank: String {
        let trimmed = card.bank.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "待补充银行") : trimmed
    }
    private var tailDigits: String {
        let digits = WalletCardRules.normalizedDigits(card.cardNumber)
        return digits.isEmpty ? String(localized: "待补充卡号") : String(digits.suffix(4))
    }

    var body: some View {
        Group {
            if isLocked {
                LockScreenView()
            } else {
                VStack(spacing: 0) {
                    WalletSheetHeader(title: "卡片详情", subtitle: displayBank + " · " + tailDigits, icon: "creditcard") {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).help("关闭").accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                WalletCardFlipShowcase(card: card, height: 149)
                                CardAttachmentStrip(images: card.cardImages, nested: true)
                                Text(card.alias?.isEmpty == false ? card.alias! : displayBank)
                                    .font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    WalletAnnualBadge(card: card)
                                    if card.isInitialScan {
                                        WalletInitialScanBadge()
                                    }
                                }
                                Text([card.country, card.type ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                Divider()
                                if WalletCardRules.normalizedDigits(card.cardNumber).isEmpty {
                                    WalletFieldValue(title: "卡号", value: String(localized: "未填写"))
                                } else {
                                    WalletSensitiveValue(title: "卡号", value: card.cardNumber, masked: "•••• " + String(card.cardNumber.suffix(4)))
                                }
                                if let cvv = card.cvv, !cvv.isEmpty {
                                    WalletSensitiveValue(title: "安全码", value: cvv, masked: "•••")
                                }
                                WalletFieldValue(title: "有效期", value: value(card.valid))
                                WalletFieldValue(title: "卡片等级", value: value(card.level))
                            }
                            .padding(20)
                            .walletTracklessScroll()
                        }
                        .scrollContentBackground(.hidden)
                        .frame(width: 280)
                        .background(palette.surface.opacity(0.3))
                        palette.line.frame(width: 1)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                if card.isInitialScan {
                                    HStack(spacing: 10) {
                                        Image(systemName: "viewfinder")
                                            .foregroundStyle(palette.warning)
                                        Text("此卡片处于“初始扫描”状态，点击右下角“编辑卡片”补全必填信息后会自动转为正式卡片。")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .modifier(WalletSurface(padding: 13))
                                }
                                if isCredit {
                                    WalletFormSection(title: "额度与年费", icon: "yensign.circle") {
                                        HStack {
                                            WalletFieldValue(title: "信用额度", value: WalletFormat.amount(card.limit, currency: card.type))
                                            WalletFieldValue(title: "额度类型", value: card.isSharedLimit ? String(localized: "同行共享") : String(localized: "独立额度"))
                                        }
                                        if card.isQualified != "3" { HStack {
                                            WalletFieldValue(title: "年费", value: WalletFormat.amount(card.annualFee, currency: card.type))
                                            WalletFieldValue(title: "下次年费日期", value: WalletFormat.date(card.nextAnnualFeeCollectionTime))
                                        } }
                                        WalletFieldValue(title: "上次提额日期", value: WalletFormat.date(card.lastTime))
                                    }
                                    WalletFormSection(title: "账单与还款", icon: "calendar") {
                                        HStack {
                                            WalletFieldValue(title: "账单日", value: WalletFormat.day(card.accountBillDate))
                                            WalletFieldValue(title: "还款日", value: WalletFormat.day(card.dueDate))
                                        }
                                        HStack {
                                            WalletFieldValue(title: "账单日当天消费", value: card.billingDaySpendingToNextBill ? String(localized: "计入下一期") : String(localized: "计入当期"))
                                            WalletFieldValue(title: "当前免息期", value: interestFreeText)
                                        }
                                    }
                                }
                                WalletFormSection(title: "权益与备注", icon: "text.alignleft") {
                                    WalletFieldValue(title: "权益", value: value(card.equity))
                                    WalletFieldValue(title: "备注", value: value(card.remark))
                                }
                                HStack(spacing: 14) {
                                    if let createdAt = card.createdAt, createdAt > 0 {
                                        Text("添加时间：\(DateCalculator.formatTimestampDateTime(createdAt))")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Text("最后修改：\(DateCalculator.formatTimestampDateTime(card.lastModifyTime))")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(20)
                            .walletTracklessScroll()
                        }
                        .scrollContentBackground(.hidden)
                    }
                    HStack {
                        Text(isCredit ? "信用卡" : "储蓄卡").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("关闭") { dismiss() }
                        Button(action: onEdit) { Label(card.isInitialScan ? "补全卡片信息" : "编辑卡片", systemImage: "pencil") }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 16)
                    .background(palette.surface.opacity(0.4))
                    .overlay(alignment: .top) { palette.line.frame(height: 1) }
                }
            }
        }
        .modifier(WalletThemeModifier())
        .frame(width: sheetSize.width, height: sheetSize.height)
    }

    private func value(_ value: String?) -> String { value?.isEmpty == false ? value! : String(localized: "未填写") }
    private var interestFreeText: String {
        guard let days = CardCatalogItem(card: card).interestFreeDays else { return String(localized: "请先填写账单日和还款日") }
        return String(localized: "\(days) 天")
    }
}

enum SensitivePasteboard {
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let clearDelaySeconds: TimeInterval = 60
    @MainActor private static var clearWorkItem: DispatchWorkItem?

    @MainActor
    static func copy(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        item.setData(Data(), forType: transientType)
        item.setData(Data(), forType: concealedType)
        pasteboard.writeObjects([item])

        let expectedChangeCount = pasteboard.changeCount
        clearWorkItem?.cancel()
        let work = DispatchWorkItem {
            if NSPasteboard.general.changeCount == expectedChangeCount {
                NSPasteboard.general.clearContents()
            }
        }
        clearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + clearDelaySeconds, execute: work)
    }
}

struct WalletSensitiveValue: View {
    let title: LocalizedStringKey
    let value: String
    let masked: String
    @State private var visible = false
    @State private var copied = false

    var body: some View {
        HStack {
            WalletFieldValue(title: title, value: visible ? value : masked)
            Button { visible.toggle() } label: { Image(systemName: visible ? "eye.slash" : "eye") }
                .buttonStyle(.borderless).help(visible ? "隐藏信息" : "显示五秒").accessibilityLabel(visible ? "隐藏信息" : "显示五秒")
            Button {
                SensitivePasteboard.copy(value)
                copied = true
            } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
            .buttonStyle(.borderless).help("复制").accessibilityLabel("复制")
        }
        .task(id: visible) {
            guard visible else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            visible = false
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

@MainActor
final class CardImageCache {
    static let shared = CardImageCache()
    private let cache = NSCache<NSString, NSImage>()
    private var generation: UInt64 = 0
    private var decoders: [UUID: Task<CGImage?, Never>] = [:]
    private let readLock: @MainActor () -> Bool
    private let decode: @Sendable (String, Int) -> CGImage?
    init(readLock: @escaping @MainActor () -> Bool = { AutoLockManager.shared.isLocked },
         decode: @escaping @Sendable (String, Int) -> CGImage? = { CardImageCache.decodeThumbnail($0, pixels: $1) }) {
        self.readLock = readLock
        self.decode = decode
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 60
    }
    func suspendForLock() {
        generation &+= 1
        decoders.values.forEach { $0.cancel() }
        decoders.removeAll()
        cache.removeAllObjects()
    }
    func image(for asset: CardImageAsset, pixels: Int) async -> NSImage? {
        guard !readLock(), !Task.isCancelled else { return nil }
        let ticket = generation
        let key = "\(asset.id)-\(asset.createdAt)-\(asset.data.utf8.count)-\(pixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        let encoded = asset.data
        let decoderID = UUID()
        let decode = self.decode
        let decoder = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return nil as CGImage? }
            return decode(encoded, pixels)
        }
        decoders[decoderID] = decoder
        defer { decoders.removeValue(forKey: decoderID) }
        let cgImage = await withTaskCancellationHandler(operation: { await decoder.value }, onCancel: { decoder.cancel() })
        guard !Task.isCancelled, ticket == generation, !readLock() else { return nil }
        guard let cgImage else {
            let payload = encoded.range(of: "base64,").map { String(encoded[$0.upperBound...]) } ?? encoded
            guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters), let fallback = NSImage(data: data) else { return nil }
            let rawCost = fallback.size.width * fallback.size.height * 4
            let pixelCost = rawCost.isFinite && rawCost > 0 ? Int(min(rawCost, Double(Int.max))) : 0
            cache.setObject(fallback, forKey: key, cost: max(data.count, pixelCost))
            return fallback
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.setObject(image, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }

    nonisolated static func decodeThumbnail(_ encoded: String, pixels: Int) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let payload = encoded.range(of: "base64,").map { String(encoded[$0.upperBound...]) } ?? encoded
        guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              !Task.isCancelled else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

}

struct CardImageView: View {
    let asset: CardImageAsset
    var pixels: Int = 480
    var contentMode: ContentMode = .fit
    @State private var image: NSImage?
    @State private var finished = false

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.06)
            if let image {
                if contentMode == .fill {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(nsImage: image).resizable().scaledToFit()
                }
            } else if finished {
                Label("无法预览图片", systemImage: "photo").font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityLabel(finished && image == nil ? String(localized: "无法预览图片") : (asset.name.isEmpty ? String(localized: "卡片图片") : asset.name))
        .task(id: "\(asset.id)-\(asset.createdAt)-\(pixels)") {
            image = nil
            finished = false
            let decoded = await CardImageCache.shared.image(for: asset, pixels: pixels)
            guard !Task.isCancelled else { return }
            image = decoded
            finished = true
        }
        .onDisappear { image = nil; finished = false }
    }

    static func byteCount(_ asset: CardImageAsset) -> Int64 {
        let value = asset.data.range(of: "base64,").map { asset.data[$0.upperBound...] } ?? asset.data[...]
        let padding = value.suffix(2).filter { $0 == "=" }.count
        return Int64(max(0, value.utf8.count * 3 / 4 - padding))
    }
}
