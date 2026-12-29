import SwiftUI
import UIKit

enum CreditCardPalette {
    static func cardGradient(for brand: CardBrand, skin: WalletSkin = .classicBlue, colorScheme: ColorScheme = .dark) -> [Color] {
        let brighten = colorScheme == .light ? 0.04 : 0.0
        switch brand {
        case .visa:
            return [
                Color(red: 0.11 + brighten, green: 0.16 + brighten, blue: 0.44 + brighten),
                Color(red: 0.17 + brighten, green: 0.27 + brighten, blue: 0.62 + brighten),
                Color(red: 0.07, green: 0.10, blue: 0.30)
            ]
        case .mastercard:
            return [
                Color(red: 0.13 + brighten, green: 0.14 + brighten, blue: 0.20 + brighten),
                Color(red: 0.19 + brighten, green: 0.21 + brighten, blue: 0.30 + brighten),
                Color(red: 0.08, green: 0.10, blue: 0.16)
            ]
        case .amex:
            return [
                Color(red: 0.03 + brighten, green: 0.28 + brighten, blue: 0.45 + brighten),
                Color(red: 0.07 + brighten, green: 0.45 + brighten, blue: 0.68 + brighten),
                Color(red: 0.02, green: 0.20, blue: 0.34)
            ]
        case .unionpay:
            return [
                Color(red: 0.44 + brighten, green: 0.08 + brighten, blue: 0.14 + brighten),
                Color(red: 0.62 + brighten, green: 0.12 + brighten, blue: 0.20 + brighten),
                Color(red: 0.28, green: 0.05, blue: 0.10)
            ]
        case .discover:
            return [
                Color(red: 0.45 + brighten, green: 0.23 + brighten, blue: 0.07 + brighten),
                Color(red: 0.66 + brighten, green: 0.35 + brighten, blue: 0.10 + brighten),
                Color(red: 0.30, green: 0.14, blue: 0.04)
            ]
        case .dinersClub:
            return [
                Color(red: 0.14 + brighten, green: 0.15 + brighten, blue: 0.17 + brighten),
                Color(red: 0.23 + brighten, green: 0.24 + brighten, blue: 0.27 + brighten),
                Color(red: 0.09, green: 0.09, blue: 0.11)
            ]
        case .jcb:
            return [
                Color(red: 0.06 + brighten, green: 0.18 + brighten, blue: 0.42 + brighten),
                Color(red: 0.10 + brighten, green: 0.28 + brighten, blue: 0.58 + brighten),
                Color(red: 0.04, green: 0.12, blue: 0.29)
            ]
        case .unknown:
            switch skin {
            case .classicBlue:
                return [
                    Color(red: 0.16 + brighten, green: 0.19 + brighten, blue: 0.29 + brighten),
                    Color(red: 0.23 + brighten, green: 0.28 + brighten, blue: 0.42 + brighten),
                    Color(red: 0.10, green: 0.12, blue: 0.20)
                ]
            case .iceBlue:
                return [
                    Color(red: 0.10 + brighten, green: 0.26 + brighten, blue: 0.38 + brighten),
                    Color(red: 0.16 + brighten, green: 0.38 + brighten, blue: 0.54 + brighten),
                    Color(red: 0.07, green: 0.17, blue: 0.27)
                ]
            case .forestGreen:
                return [
                    Color(red: 0.10 + brighten, green: 0.27 + brighten, blue: 0.21 + brighten),
                    Color(red: 0.15 + brighten, green: 0.38 + brighten, blue: 0.29 + brighten),
                    Color(red: 0.06, green: 0.18, blue: 0.14)
                ]
            }
        }
    }

    static func rimColor(for brand: CardBrand, skin: WalletSkin = .classicBlue) -> Color {
        switch brand {
        case .visa:       return Color(hex: "#7A9BFF")
        case .mastercard: return Color(hex: "#FFB088")
        case .amex:       return Color(hex: "#6CE0FF")
        case .unionpay:   return Color(hex: "#FF8A9A")
        case .discover:   return Color(hex: "#FFB76B")
        case .dinersClub: return Color(hex: "#D8DCE6")
        case .jcb:        return Color(hex: "#7DB5FF")
        case .unknown:    return skin.accentColor
        }
    }
}

struct CreditCardChipView: View {
    var width: CGFloat = 32
    var height: CGFloat = 24

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: max(3, width * 0.13), style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: "#F4E2B8"),
                            Color(hex: "#D4AF63"),
                            Color(hex: "#A57E38")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: width, height: height)
                .overlay(
                    RoundedRectangle(cornerRadius: max(3, width * 0.13), style: .continuous)
                        .stroke(Color.white.opacity(0.45), lineWidth: 0.6)
                )

            VStack(spacing: max(2, height * 0.12)) {
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle()
                        .fill(Color(hex: "#7D5B1E").opacity(0.45))
                        .frame(width: width * 0.62, height: 0.7)
                }
            }
        }
    }
}

/// 渲染卡面自定义裁切正/背面图片（1.586:1 圆角填充）
struct CardFacePhotoLayer: View {
    let asset: CardImageAsset
    @State private var image: UIImage?

    private var cacheKey: String {
        "face-\(asset.id)-\(asset.createdAt)-\(asset.data.utf8.count)"
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Color.black.opacity(0.18)
                }
            }
        }
        .task(id: cacheKey) {
            if let cached = CardImageCache.shared.image(forKey: cacheKey) {
                image = cached
                return
            }
            let raw = asset.data
            let decoded = await Task.detached(priority: .userInitiated) {
                CardImageSizing.decodeThumbnail(dataString: raw, maxPixels: 960)
            }.value
            guard !Task.isCancelled else { return }
            if let decoded {
                CardImageCache.shared.setImage(decoded, forKey: cacheKey)
            }
            image = decoded
        }
    }
}

/// Apple Card / Apple Wallet 风格卡片视图组件（1:1.586 比例，支持正背面 3D 翻转与实拍裁切卡面）
struct CreditCardView: View {
    let card: SharedCard
    var allowsFlip = false
    var onTap: (() -> Void)? = nil
    var onCopyCardNumber: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(LocalCardPreferences.walletSkinKey) private var walletSkinRaw = WalletSkin.classicBlue.rawValue

    @State private var isShowingNumber = false
    @State private var isShowingCVV = false
    @State private var numberCountdownProgress: CGFloat = 1.0
    @State private var numberHideTask: Task<Void, Never>?
    @State private var cvvHideTask: Task<Void, Never>?
    @State private var isFlipped = false
    @State private var isPressed = false

    private var currentSkin: WalletSkin {
        LocalCardPreferences.currentSkin(rawValue: walletSkinRaw)
    }

    private var brand: CardBrand {
        CardBrand.detect(from: card.cardNumber, level: card.level)
    }

    private var isDebitCard: Bool { card.cardCategory == "debit" }

    private var gradientColors: [Color] {
        CreditCardPalette.cardGradient(for: brand, skin: currentSkin, colorScheme: colorScheme)
    }

    private var rimColor: Color {
        CreditCardPalette.rimColor(for: brand, skin: currentSkin)
    }

    var body: some View {
        ZStack {
            if !isFlipped {
                frontFaceView
            } else {
                backFaceView
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1.586, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.36 : 0.50),
                            rimColor.opacity(0.32),
                            Color.white.opacity(0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.20),
            radius: 14,
            x: 0,
            y: 8
        )
        .shadow(
            color: rimColor.opacity(colorScheme == .dark ? 0.18 : 0.10),
            radius: 6,
            x: 0,
            y: 2
        )
        .rotation3DEffect(
            .degrees(isFlipped ? 180 : 0),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .scaleEffect(isPressed ? 0.98 : 1.0)
        .animation(.spring(duration: 0.25, bounce: 0.25), value: isPressed)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .modifier(OptionalCardTapModifier(onTap: onTap, isPressed: $isPressed))
        .onDisappear {
            numberHideTask?.cancel(); numberHideTask = nil
            cvvHideTask?.cancel(); cvvHideTask = nil
            isShowingNumber = false
            isShowingCVV = false
        }
    }

    // MARK: - 正面视图
    private var frontFaceView: some View {
        ZStack {
            metallicSurfaceBackground

            if let frontAsset = card.frontImageAsset {
                CardFacePhotoLayer(asset: frontAsset)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.45),
                        Color.clear,
                        Color.black.opacity(0.62)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(alignment: .leading, spacing: 0) {
                // 顶部：适用 Apple Wallet 堆叠露出区（~60pt）
                HStack(alignment: .top, spacing: 10) {
                    WalletBankLogo(bank: card.bank, country: card.country, onCard: true, width: 30, height: 26)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.displayBankTitle)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            if let alias = card.alias, !alias.isEmpty {
                                Text(alias)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            Text(isDebitCard ? "储蓄卡" : "信用卡")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(isDebitCard ? Color(hex: "#FFE082") : Color.white.opacity(0.9))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule().fill(Color.white.opacity(0.16))
                                )
                            if card.isInitialScan {
                                initialScanPill
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    CardBrandIcon(brand: brand, size: 30, isForCardFace: true)
                }
                .padding(.top, 16)
                .padding(.horizontal, 20)

                HStack(spacing: 8) {
                    CreditCardChipView(width: 32, height: 24)
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.55))
                }
                .padding(.leading, 20)
                .padding(.top, 10)

                Spacer(minLength: 6)

                // 中部：卡号
                HStack(alignment: .center, spacing: 10) {
                    if let onCopyCardNumber, !cleanDigits.isEmpty {
                        Button(action: onCopyCardNumber) {
                            cardNumberLabel
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("复制卡号")
                    } else {
                        cardNumberLabel
                    }

                    if !cleanDigits.isEmpty {
                        Button(action: toggleNumberVisibility) {
                            Image(systemName: isShowingNumber ? "eye.slash.fill" : "eye.fill")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.white.opacity(0.78))
                        }
                        .buttonStyle(.plain)
                    }

                    if isShowingNumber {
                        countdownRing
                    }
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 6)

                // 底部：有效期 + CVV + 状态 + 额度 / 翻转按钮
                HStack(alignment: .bottom, spacing: 10) {
                    HStack(spacing: 18) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("VALID THRU")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundColor(.white.opacity(0.55))
                                .tracking(1.3)
                            Text(displayValidText)
                                .font(.system(.caption, design: .monospaced, weight: .semibold))
                                .foregroundColor(.white)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("CVV")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundColor(.white.opacity(0.55))
                                .tracking(1.3)
                            Button(action: toggleCVVVisibility) {
                                HStack(spacing: 4) {
                                    Text(isShowingCVV ? (card.cvv ?? "•••") : "•••")
                                        .font(.system(.caption, design: .monospaced, weight: .semibold))
                                        .foregroundColor(.white)
                                    Image(systemName: isShowingCVV ? "eye.slash.fill" : "eye.fill")
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.72))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        expiryStatusBadge
                        annualFeeStatusBadge
                    }

                    if let limit = card.limit, limit > 0, !isDebitCard {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("额度")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundColor(.white.opacity(0.55))
                                .tracking(1.2)
                            Text(WalletCardRules.formatAmount(limit, currency: card.type))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }
                    }

                    if allowsFlip {
                        flipButton(label: "背面")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 15)
            }
        }
    }

    // MARK: - 背面视图（Apple Card / 实体卡磁条 + 签名条 + CVV + 裁切背面图）
    private var backFaceView: some View {
        ZStack {
            metallicSurfaceBackground

            if let backAsset = card.backImageAsset {
                CardFacePhotoLayer(asset: backAsset)
                LinearGradient(
                    colors: [Color.black.opacity(0.28), Color.clear, Color.black.opacity(0.72)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack {
                    HStack {
                        if card.isInitialScan {
                            initialScanPill
                        }
                        Spacer()
                        if allowsFlip {
                            flipButton(label: "正面")
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)

                    Spacer()

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.displayBankTitle)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("\(card.displayCountryTitle) · \(displayCurrencyCode)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.78))
                        }
                        Spacer()
                        backCVVPill
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // 顶部磁条
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#0D0E12"), Color(hex: "#23262F"), Color(hex: "#101217")],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 36)
                        .padding(.top, 20)

                    // 签名条 + 安全码
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.88), Color(hex: "#DCE1EA").opacity(0.85)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 30)
                            .overlay(alignment: .leading) {
                                Text(cleanDigits.isEmpty ? "AUTHORIZED SIGNATURE" : "•••• \(String(cleanDigits.suffix(4)))")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(Color.black.opacity(0.55))
                                    .padding(.leading, 10)
                            }

                        backCVVPill
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

                    Spacer(minLength: 6)

                    // 账单/地区/级别精简摘要
                    HStack(spacing: 14) {
                        backMetaItem(title: "地区", value: card.displayCountryTitle)
                        backMetaItem(title: "币种", value: displayCurrencyCode)
                        if !isDebitCard {
                            let days = WalletCardRules.interestFreeDays(card)
                            backMetaItem(title: "免息期", value: days >= 0 ? "\(days)天" : "--")
                        }
                        if let level = card.level, !level.isEmpty {
                            backMetaItem(title: "等级", value: level)
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer(minLength: 6)

                    HStack(alignment: .center) {
                        WalletBankLogo(bank: card.bank, country: card.country, onCard: true, width: 24, height: 20)
                            .accessibilityHidden(true)
                        Text(card.displayBankTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                        if card.isInitialScan {
                            initialScanPill
                        }
                        Spacer()
                        if allowsFlip {
                            flipButton(label: "正面")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 15)
                }
            }
        }
    }

    // MARK: - 质感与子视图
    private var metallicSurfaceBackground: some View {
        ZStack {
            LinearGradient(
                colors: gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 钛金属拉丝斜向柔光层
            LinearGradient(
                colors: [
                    Color.white.opacity(0.20),
                    Color.white.opacity(0.04),
                    Color.clear,
                    rimColor.opacity(0.12)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [Color.white.opacity(0.14), .clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: 220
            )
        }
    }

    private var initialScanPill: some View {
        HStack(spacing: 3) {
            Image(systemName: "doc.viewfinder.fill")
                .font(.system(size: 8, weight: .bold))
            Text("初始扫描")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundColor(Color(hex: "#2A1800"))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color(hex: "#FFC857")))
    }

    private func flipButton(label: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
                isFlipped.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10, weight: .bold))
                Text(LocalizedStringKey(label))
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label == "背面" ? "翻转到背面" : "翻转到正面")
    }

    private var backCVVPill: some View {
        Button(action: toggleCVVVisibility) {
            HStack(spacing: 5) {
                Text("CVV")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
                Text(isShowingCVV ? (card.cvv ?? "•••") : "•••")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Image(systemName: isShowingCVV ? "eye.slash.fill" : "eye.fill")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func backMetaItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(1)
        }
    }

    private var cardNumberLabel: some View {
        Text(formattedCardNumber())
            .font(.system(.title3, design: .monospaced, weight: .bold))
            .foregroundColor(.white.opacity(cleanDigits.isEmpty ? 0.65 : 1.0))
            .tracking(cleanDigits.isEmpty ? 0.5 : 2)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var countdownRing: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.22), lineWidth: 1.5)
                .frame(width: 16, height: 16)
            Circle()
                .trim(from: 0, to: numberCountdownProgress)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .frame(width: 16, height: 16)
                .rotationEffect(.degrees(-90))
        }
    }

    private var annualFeeStatusBadge: some View {
        Group {
            if let result = DateCalculator.annualFeeDetection(for: card) {
                let (color, icon): (Color, String) = {
                    switch result.kind {
                    case .unqualified: return (.orange, "exclamationmark.circle.fill")
                    case .warning:     return (.yellow, "clock.badge.exclamationmark.fill")
                    case .overdue:     return (.red, "xmark.circle.fill")
                    }
                }()
                HStack(spacing: 3) {
                    Image(systemName: icon)
                        .font(.system(size: 10))
                        .foregroundColor(color)
                    Text("\(result.days)天")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(color)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.32)))
            }
        }
    }

    private var expiryStatusBadge: some View {
        Group {
            if let status = DateCalculator.cardExpiryStatus(valid: card.valid), status != .normal {
                let color: Color = status == .expired ? .red : .orange
                HStack(spacing: 3) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 10))
                        .foregroundColor(color)
                    Text(status == .expired ? "过期" : "到期")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(color)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.32)))
            }
        }
    }

    // MARK: - Helpers
    private var cleanDigits: String {
        WalletCardRules.normalizedDigits(card.cardNumber)
    }

    private var displayValidText: String {
        let normalized = DataMigrationManager.convertValidToMMYY(card.valid)
        if !normalized.isEmpty { return normalized }
        let raw = (card.valid ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "--/--" : raw
    }

    private var displayCurrencyCode: String {
        let code = WalletCardRules.currency(card)
        return code.isEmpty ? String(localized: "未设置") : code
    }

    private func formattedCardNumber() -> String {
        if cleanDigits.isEmpty {
            return card.isInitialScan ? String(localized: "待补全卡号") : "•••• •••• •••• ••••"
        }
        if !isShowingNumber {
            if dynamicTypeSize.isAccessibilitySize && cleanDigits.count >= 4 {
                return "•••• \(cleanDigits.suffix(4))"
            }
            if cleanDigits.count >= 16 {
                return "•••• •••• •••• \(cleanDigits.suffix(4))"
            } else if cleanDigits.count >= 4 {
                return "•••• \(cleanDigits.suffix(4))"
            }
            return cleanDigits
        }
        var result = ""
        for (index, char) in cleanDigits.enumerated() {
            if index > 0 && index % 4 == 0 { result += " " }
            result.append(char)
        }
        return result
    }

    private func toggleCVVVisibility() {
        cvvHideTask?.cancel()
        cvvHideTask = nil
        withAnimation(.spring(duration: 0.2)) {
            isShowingCVV.toggle()
        }
        if isShowingCVV {
            cvvHideTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation { isShowingCVV = false }
            }
        }
    }

    private func toggleNumberVisibility() {
        numberHideTask?.cancel()
        numberHideTask = nil
        isShowingNumber.toggle()
        if isShowingNumber {
            numberCountdownProgress = 1.0
            withAnimation(.linear(duration: 5.0)) {
                numberCountdownProgress = 0.0
            }
            numberHideTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation { isShowingNumber = false }
            }
        }
    }
}

private struct OptionalCardTapModifier: ViewModifier {
    let onTap: (() -> Void)?
    @Binding var isPressed: Bool

    func body(content: Content) -> some View {
        if let onTap {
            content
                .onTapGesture(perform: onTap)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in isPressed = true }
                        .onEnded { _ in isPressed = false }
                )
        } else {
            content
        }
    }
}

// MARK: - 迷你卡片（列表行用）
struct CreditCardMiniView: View {
    let card: SharedCard

    private var brand: CardBrand {
        CardBrand.detect(from: card.cardNumber, level: card.level)
    }

    private var cleanDigits: String {
        WalletCardRules.normalizedDigits(card.cardNumber)
    }

    var body: some View {
        HStack(spacing: 14) {
            WalletBankLogo(bank: card.bank, country: card.country, width: 38, height: 32)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(card.displayBankTitle)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if let alias = card.alias, !alias.isEmpty {
                        Text(alias)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    if card.isInitialScan {
                        Text("初始扫描")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
                HStack(spacing: 8) {
                    Text(cleanDigits.isEmpty ? String(localized: "待补全卡号") : "•••• \(String(cleanDigits.suffix(4)))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                    if let limit = card.limit, limit > 0, card.cardCategory != "debit" {
                        Text(WalletCardRules.formatAmount(limit, currency: card.type))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
            }
            Spacer()

            CardBrandIcon(brand: brand, size: 20)

            if let result = DateCalculator.annualFeeDetection(for: card) {
                Image(systemName: result.kind == .overdue ? "xmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundColor(result.kind == .overdue ? .red : .orange)
                    .font(.system(size: 14))
            }

            if let status = DateCalculator.cardExpiryStatus(valid: card.valid), status != .normal {
                Image(systemName: "calendar.badge.exclamationmark")
                    .foregroundColor(status == .expired ? .red : .orange)
                    .font(.system(size: 14))
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.vertical, 6)
    }
}
