import SwiftUI
import AppKit
import ImageIO

private struct AttachmentPreviewRequest: Identifiable {
    let id = UUID()
    let index: Int
    let images: [CardImageAsset]
}

struct CardAttachmentStrip: View {
    let images: [CardImageAsset]
    var nested = false
    @State private var preview: AttachmentPreviewRequest?
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletSheetSize) private var sheetSize

    var body: some View {
        if !images.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("附件照片", systemImage: "photo.on.rectangle").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button("查看 \(images.count) 张") { preview = AttachmentPreviewRequest(index: 0, images: images) }
                        .buttonStyle(.borderless).font(.caption)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(images.indices, id: \.self) { index in
                            let asset = images[index]
                            Button { preview = AttachmentPreviewRequest(index: index, images: images) } label: {
                                ZStack(alignment: .topLeading) {
                                    CardImageView(asset: asset, pixels: 240)
                                        .frame(width: 102, height: 70)
                                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.line, lineWidth: 1))
                                    if let side = asset.side {
                                        Text(side == "front" ? "正面" : "背面")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(palette.accent.opacity(0.88), in: Capsule())
                                            .padding(5)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .help("打开照片预览")
                            .accessibilityLabel(Text("查看第 \(index + 1) 张照片"))
                        }
                    }.padding(2)
                }
            }
            .sheet(item: $preview) { request in
                CardAttachmentViewer(images: request.images, initialIndex: request.index)
                    .id(request.id)
                    .environment(\.walletSheetSize, nested ? WalletSheetLayout.size(in: sheetSize) : sheetSize)
            }
            .onChange(of: images.map(\.id)) { _, _ in preview = nil }
        }
    }
}

struct CardAttachmentViewer: View {
    let images: [CardImageAsset]
    @State private var selectedIndex: Int
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @Environment(\.dismiss) private var dismiss
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletSheetSize) private var sheetSize
    @Environment(\.walletIsLocked) private var isLocked

    init(images: [CardImageAsset], initialIndex: Int = 0) {
        self.images = images
        _selectedIndex = State(initialValue: min(max(0, initialIndex), max(0, images.count - 1)))
    }

    var body: some View {
        Group {
            if isLocked {
                LockScreenView()
            } else {
                VStack(spacing: 0) {
                    WalletSheetHeader(title: "附件照片", subtitle: images.isEmpty ? String(localized: "暂无附件照片") : images[selectedIndex].name, icon: "photo.on.rectangle") {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).help("关闭").accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
                    }
                    if images.isEmpty {
                        ContentUnavailableView("暂无附件照片", systemImage: "photo")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        photoCanvas
                        controls
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(images.indices, id: \.self) { index in
                                    Button { select(index) } label: {
                                        CardImageView(asset: images[index], pixels: 180).frame(width: 64, height: 46)
                                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(index == selectedIndex ? palette.accent : palette.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(Text("查看第 \(index + 1) 张照片"))
                                    .accessibilityAddTraits(index == selectedIndex ? [.isSelected] : [])
                                }
                            }.padding(2)
                        }
                        .padding(.horizontal, 20).padding(.bottom, 16)
                    }
                }
            }
        }
        .modifier(WalletThemeModifier())
        .frame(width: sheetSize.width, height: sheetSize.height)
    }

    private var photoCanvas: some View {
        GeometryReader { geometry in
            let scale = min(max(zoom * pinch, 1), 4)
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    CardImageView(asset: images[selectedIndex], pixels: 2400)
                        .frame(width: geometry.size.width * scale, height: geometry.size.height * scale)
                        .id("attachment-photo")
                }
                .onChange(of: zoom) { _, _ in proxy.scrollTo("attachment-photo", anchor: .center) }
            }
            .id(selectedIndex)
            .simultaneousGesture(MagnifyGesture().updating($pinch) { value, state, _ in
                state = value.magnification
            }.onEnded { value in zoom = min(max(zoom * value.magnification, 1), 4) })
            .background(palette.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.line, lineWidth: 1))
        }
        .padding(.horizontal, 20).padding(.top, 18)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { select(selectedIndex - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(selectedIndex == 0).help("上一张照片").accessibilityLabel("上一张照片")
                .keyboardShortcut(.leftArrow, modifiers: [])
            Text("\(selectedIndex + 1) / \(images.count)").font(.caption).monospacedDigit()
            Button { select(selectedIndex + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(selectedIndex == images.count - 1).help("下一张照片").accessibilityLabel("下一张照片")
                .keyboardShortcut(.rightArrow, modifiers: [])
            if let side = images[selectedIndex].side {
                Text(side == "front" ? "当前设为正面" : "当前设为背面")
                    .font(.caption2)
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.selection, in: Capsule())
            }
            Spacer()
            Button { zoom = max(1, zoom - 0.5) } label: { Image(systemName: "minus.magnifyingglass") }
                .disabled(zoom <= 1).help("缩小").accessibilityLabel("缩小")
            Text("\(Int(zoom * 100))%").font(.caption).monospacedDigit().frame(width: 40)
            Button { zoom = min(4, zoom + 0.5) } label: { Image(systemName: "plus.magnifyingglass") }
                .disabled(zoom >= 4).help("放大").accessibilityLabel("放大")
            Button("适应窗口") { zoom = 1 }.disabled(zoom == 1)
        }
        .buttonStyle(.borderless).padding(.horizontal, 22).padding(.vertical, 14)
    }

    private func select(_ index: Int) {
        guard images.indices.contains(index) else { return }
        selectedIndex = index
        zoom = 1
    }
}

// MARK: - 1.586:1 实体卡面裁剪与正反面设定器

struct CardImageCropSheet: View {
    let asset: CardImageAsset
    let onApply: (_ croppedDataURL: String, _ side: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.walletPalette) private var palette
    @Environment(\.walletIsLocked) private var isLocked
    @Environment(\.walletSheetSize) private var sheetSize

    @State private var baseCGImage: CGImage?
    @State private var rotatedImage: NSImage?
    @State private var rotatedPixelSize: CGSize = .zero
    @State private var loadFailed = false
    @State private var quarterTurns = 0
    @State private var zoom: CGFloat = 1.0
    @GestureState private var pinchZoom: CGFloat = 1.0
    @State private var committedOffset: CGSize = .zero
    @State private var dragDelta: CGSize = .zero
    @State private var canvasSize: CGSize = .zero
    @State private var isExporting = false
    @State private var errorMessage = ""

    private let cropAspect = CGFloat(CardImagePolicy.cardAspectRatio)

    var body: some View {
        Group {
            if isLocked {
                LockScreenView()
            } else {
                VStack(spacing: 0) {
                    WalletSheetHeader(
                        title: "裁剪卡面并设为正反面",
                        subtitle: String(localized: "拖拽平移或缩放以对齐标准银行卡框，保存为卡面正面或背面展示。"),
                        icon: "crop"
                    ) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .help("关闭")
                            .accessibilityLabel("关闭")
                            .keyboardShortcut(.cancelAction)
                    }

                    if loadFailed {
                        ContentUnavailableView("无法读取这张图片", systemImage: "photo")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let rotatedImage, rotatedPixelSize.width > 0, rotatedPixelSize.height > 0 {
                        cropCanvas(nsImage: rotatedImage, pixelSize: rotatedPixelSize)
                        cropToolbar
                    } else {
                        ProgressView("正在载入图片…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    cropFooter
                }
            }
        }
        .modifier(WalletThemeModifier())
        .frame(width: min(sheetSize.width, 700), height: min(sheetSize.height, 560))
        .task(id: asset.id) {
            await loadBaseImage()
        }
    }

    private func cropFrameSize(in canvas: CGSize) -> CGSize {
        let maxW = max(160, canvas.width - 56)
        let maxH = max(100, canvas.height - 44)
        if maxW / cropAspect <= maxH {
            return CGSize(width: maxW, height: maxW / cropAspect)
        } else {
            return CGSize(width: maxH * cropAspect, height: maxH)
        }
    }

    private func clampedOffset(_ candidate: CGSize, dispSize: CGSize, cropSize: CGSize) -> CGSize {
        let maxX = max(0, (dispSize.width - cropSize.width) / 2)
        let maxY = max(0, (dispSize.height - cropSize.height) / 2)
        return CGSize(
            width: min(max(candidate.width, -maxX), maxX),
            height: min(max(candidate.height, -maxY), maxY)
        )
    }

    private func displayedImageSize(pixelSize: CGSize, cropSize: CGSize, activeZoom: CGFloat) -> CGSize {
        let baseScale = max(cropSize.width / max(1, pixelSize.width), cropSize.height / max(1, pixelSize.height))
        return CGSize(
            width: pixelSize.width * baseScale * activeZoom,
            height: pixelSize.height * baseScale * activeZoom
        )
    }

    private func cropCanvas(nsImage: NSImage, pixelSize: CGSize) -> some View {
        GeometryReader { geo in
            let cropSize = cropFrameSize(in: geo.size)
            let activeZoom = min(max(zoom * pinchZoom, 1.0), 4.0)
            let dispSize = displayedImageSize(pixelSize: pixelSize, cropSize: cropSize, activeZoom: activeZoom)
            let rawOffset = CGSize(
                width: committedOffset.width + dragDelta.width,
                height: committedOffset.height + dragDelta.height
            )
            let activeOffset = clampedOffset(rawOffset, dispSize: dispSize, cropSize: cropSize)

            ZStack {
                Color.black.opacity(0.82)

                Image(nsImage: nsImage)
                    .resizable()
                    .frame(width: dispSize.width, height: dispSize.height)
                    .offset(activeOffset)

                // 四周半透明遮罩，突出中间 1.586:1 实体卡裁切视窗
                ZStack {
                    Color.black.opacity(0.54)
                    RoundedRectangle(cornerRadius: 16)
                        .frame(width: cropSize.width, height: cropSize.height)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .allowsHitTesting(false)

                // 卡面九宫格辅助线与圆角边框
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.8)
                    Path { path in
                        let thirdW = cropSize.width / 3
                        let thirdH = cropSize.height / 3
                        for step in 1...2 {
                            let x = CGFloat(step) * thirdW
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: cropSize.height))
                            let y = CGFloat(step) * thirdH
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: cropSize.width, y: y))
                        }
                    }
                    .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
                }
                .frame(width: cropSize.width, height: cropSize.height)
                .allowsHitTesting(false)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onAppear { canvasSize = geo.size }
            .onChange(of: geo.size) { _, newValue in canvasSize = newValue }
            .gesture(
                DragGesture()
                    .onChanged { value in
                        dragDelta = value.translation
                    }
                    .onEnded { value in
                        let candidate = CGSize(
                            width: committedOffset.width + value.translation.width,
                            height: committedOffset.height + value.translation.height
                        )
                        committedOffset = clampedOffset(candidate, dispSize: dispSize, cropSize: cropSize)
                        dragDelta = .zero
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinchZoom) { value, state, _ in
                        state = value.magnification
                    }
                    .onEnded { value in
                        zoom = min(max(zoom * value.magnification, 1.0), 4.0)
                        let updatedDisp = displayedImageSize(pixelSize: pixelSize, cropSize: cropSize, activeZoom: zoom)
                        committedOffset = clampedOffset(committedOffset, dispSize: updatedDisp, cropSize: cropSize)
                    }
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.line, lineWidth: 1))
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var cropToolbar: some View {
        HStack(spacing: 12) {
            Button {
                quarterTurns = (quarterTurns + 1) % 4
                committedOffset = .zero
                dragDelta = .zero
                rebuildRotatedPreview()
            } label: {
                Label("旋转 90°", systemImage: "rotate.right")
            }

            Button {
                zoom = 1.0
                committedOffset = .zero
                dragDelta = .zero
            } label: {
                Label("重置", systemImage: "arrow.counterclockwise")
            }
            .disabled(zoom == 1.0 && committedOffset == .zero && quarterTurns == 0)

            Spacer()

            Image(systemName: "minus.magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            Slider(value: $zoom, in: 1.0...4.0)
                .frame(width: 140)
            Image(systemName: "plus.magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(Int(zoom * 100))%")
                .font(.caption)
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    private var cropFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !errorMessage.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(palette.warning)
            }
            HStack(spacing: 10) {
                Text("设为正面或背面后，将在卡片详情和列表中直接呈现裁剪后的实体卡面。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("取消") { dismiss() }
                    .disabled(isExporting)
                Button {
                    exportCropped(side: "back")
                } label: {
                    Label("设为背面", systemImage: "creditcard.and.123")
                }
                .disabled(baseCGImage == nil || isExporting)

                Button {
                    exportCropped(side: "front")
                } label: {
                    Label("设为正面", systemImage: "creditcard.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(baseCGImage == nil || isExporting)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(palette.surface.opacity(0.45))
        .overlay(alignment: .top) { palette.line.frame(height: 1) }
    }

    private func loadBaseImage() async {
        let encoded = asset.data
        let decoded = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let payload = encoded.range(of: "base64,").map { String(encoded[$0.upperBound...]) } ?? encoded
            guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters),
                  let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                return nil
            }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 2400
            ] as CFDictionary)
        }.value
        guard !Task.isCancelled else { return }
        if let decoded {
            baseCGImage = decoded
            rebuildRotatedPreview()
        } else {
            loadFailed = true
        }
    }

    private func rebuildRotatedPreview() {
        guard let baseCGImage,
              let rotated = CardImagePolicy.rotatedCGImage(baseCGImage, quarterTurnsClockwise: quarterTurns) else {
            return
        }
        let size = CGSize(width: rotated.width, height: rotated.height)
        rotatedPixelSize = size
        rotatedImage = NSImage(cgImage: rotated, size: NSSize(width: size.width, height: size.height))
    }

    private func computeNormalizedRect() -> CGRect {
        guard rotatedPixelSize.width > 0, rotatedPixelSize.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let activeCanvas = (canvasSize.width > 0 && canvasSize.height > 0)
            ? canvasSize
            : CGSize(
                width: min(sheetSize.width, 700) - 40,
                height: max(200, min(sheetSize.height, 560) - 188)
            )
        let cropSize = cropFrameSize(in: activeCanvas)
        let dispSize = displayedImageSize(pixelSize: rotatedPixelSize, cropSize: cropSize, activeZoom: zoom)
        let clamped = clampedOffset(committedOffset, dispSize: dispSize, cropSize: cropSize)

        let normW = min(1.0, cropSize.width / max(1, dispSize.width))
        let normH = min(1.0, cropSize.height / max(1, dispSize.height))
        let normX = min(max(0, ((dispSize.width - cropSize.width) / 2 - clamped.width) / max(1, dispSize.width)), 1.0 - normW)
        let normY = min(max(0, ((dispSize.height - cropSize.height) / 2 - clamped.height) / max(1, dispSize.height)), 1.0 - normH)
        return CGRect(x: normX, y: normY, width: normW, height: normH)
    }

    private func exportCropped(side: String) {
        guard let sourceImage = baseCGImage, !isExporting else { return }
        let rect = computeNormalizedRect()
        let turns = quarterTurns
        isExporting = true
        errorMessage = ""
        Task {
            let jpeg = await Task.detached(priority: .userInitiated) {
                CardImagePolicy.croppedJPEG(from: sourceImage, normalizedRect: rect, quarterTurnsClockwise: turns)
            }.value
            isExporting = false
            guard let jpeg else {
                errorMessage = String(localized: "未能保存裁剪结果，请缩小图片或重试。")
                return
            }
            onApply("data:image/jpeg;base64,\(jpeg.base64EncodedString())", side)
            dismiss()
        }
    }
}
