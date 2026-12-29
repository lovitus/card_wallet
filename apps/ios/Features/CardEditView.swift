import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI
import UIKit
import Vision

struct CardEditView: View {
    @Environment(\.dismiss) private var dismiss

    var mode: String
    var cardToEdit: SharedCard?
    var initialCardCategory: String
    var preferScanOnAppear: Bool
    var existingCards: [SharedCard]
    var onSubmit: @MainActor (SharedCard) async throws -> Void

    // 表单状态
    @State private var didLoad = false
    @State private var cardCategory = "credit"
    @State private var country = ""
    @State private var bank = ""
    @State private var cardNumber = ""
    @State private var alias = ""
    @State private var level = ""
    @State private var type = ""
    @State private var limitText = ""
    @State private var cvv = ""
    @State private var valid = ""
    @State private var annualFeeText = ""
    @State private var isQualified = "2"
    @State private var isUltimateFreeFee = false
    @State private var nextAnnualFeeCollectionTime: Date?
    @State private var lastTime: Date?
    @State private var accountBillDate = ""
    @State private var dueDate = ""
    @State private var billingDaySpendingToNextBill = true
    @State private var isSharedLimit = true
    @State private var equity = ""
    @State private var remark = ""
    @State private var cardImages: [CardImageAsset] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var scanPhotoItem: PhotosPickerItem?
    @State private var existingSharedCard: SharedCard?
    @State private var validationMessage = ""
    @State private var showValidationAlert = false
    @State private var canKeepInitialScanOnValidation = false
    @State private var isScanningImage = false
    @State private var lastScanSummary: String?
    @State private var hasPendingScanCapture = false
    @State private var cropRequest: CardCropRequest?
    @State private var photoImportTask: Task<Void, Never>?
    @State private var saveTask: Task<Void, Never>?
    @State private var isSaving = false
    @State private var scanTask: Task<Void, Never>?
    @State private var viewSession: WalletSession?
    @State private var isActive = false
    @State private var feedbackTitle = ""
    @State private var feedbackMessage = ""
    @State private var showFeedbackAlert = false

    enum EditStep {
        case scanCamera
        case form
    }
    @State private var currentStep: EditStep = .form

    @State private var showNextFeeDatePicker = false
    @State private var showLastTimePicker = false

    @FocusState private var focusedField: Field?

    enum Field: Hashable {
        case cardNumber, alias, cvv, limit, annualFee, billDate, dueDate, equity, remark
    }

    // 静态缓存基础字典，避免每次实例化结构体分配数百项字符串数组
    private static let defaultCountries: [String] = [
        "中国", "香港特别行政区", "澳门特别行政区", "台湾", "美国", "英国", "新加坡",
        "德国", "日本", "韩国", "澳大利亚", "加拿大", "法国", "意大利", "西班牙",
        "荷兰", "瑞士", "泰国", "马来西亚", "印度尼西亚", "菲律宾", "越南", "印度",
        "巴西", "阿根廷", "墨西哥", "俄罗斯", "南非", "土耳其", "沙特阿拉伯", "阿联酋",
        "以色列", "埃及", "新西兰"
    ]

    private static let priorityBanks: [String] = [
        "工商银行", "建设银行", "农业银行", "中国银行", "交通银行", "邮储银行",
        "招商银行", "中信银行", "光大银行", "华夏银行", "民生银行", "平安银行",
        "兴业银行", "浦发银行", "广发银行", "北京银行", "上海银行", "江苏银行",
        "宁波银行", "南京银行", "杭州银行", "浙商银行", "渤海银行", "恒丰银行",
        "微众银行", "网商银行", "汇丰银行", "恒生银行", "中银香港", "渣打银行",
        "东亚银行", "花旗银行", "星展银行", "华侨银行", "众安银行", "Mox Bank",
        "招商永隆银行", "中信银行（国际）", "工银亚洲", "建行亚洲", "美国运通",
        "摩根大通银行", "美国银行", "富国银行", "Capital One", "Discover Bank"
    ]

    private static let defaultBanks: [String] = {
        var seen = Set<String>()
        var result: [String] = []
        for name in priorityBanks + WalletLogoCatalog.shared.entries.map(\.name) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }()

    private static let defaultCurrencies: [String] = [
        "CNY", "CNH", "USD", "EUR", "GBP", "JPY", "HKD", "MOP", "TWD", "SGD",
        "AUD", "CAD", "CHF", "SEK", "DKK", "NOK", "NZD", "KRW", "THB", "MYR",
        "IDR", "VND", "PHP", "INR"
    ]

    private var countryOptions: [String] {
        mergedOptions(Self.defaultCountries, existingCards.map(\.country))
    }

    private var bankOptions: [String] {
        mergedOptions(Self.defaultBanks, existingCards.map(\.bank))
    }

    private var levelOptions: [String] {
        mergedOptions(CardLevelGroup.allValues, existingCards.compactMap(\.level))
    }

    private var currencyOptions: [String] {
        mergedOptions(
            Self.defaultCurrencies,
            existingCards.compactMap { $0.type?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
        )
    }

    private var duplicateNumberCards: [SharedCard] {
        WalletCardRules.duplicateCards(
            for: cardNumber,
            excludingCardID: cardToEdit?.id,
            in: existingCards
        )
    }

    private func currencyDisplayLabel(_ code: String) -> String {
        let upper = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return "" }
        if upper == "CNH" {
            let isChinese = Locale.current.language.languageCode?.identifier == "zh"
            return isChinese ? "CNH · 人民币离岸" : "CNH · Chinese Yuan Offshore"
        }
        if let localized = Locale.current.localizedString(forCurrencyCode: upper),
           !localized.isEmpty,
           localized.caseInsensitiveCompare(upper) != .orderedSame {
            return "\(upper) · \(localized)"
        }
        return upper
    }

    init(
        mode: String,
        cardToEdit: SharedCard? = nil,
        initialCardCategory: String = "credit",
        preferScanOnAppear: Bool = false,
        existingCards: [SharedCard],
        onSubmit: @escaping @MainActor (SharedCard) async throws -> Void
    ) {
        self.mode = mode
        self.cardToEdit = cardToEdit
        self.initialCardCategory = initialCardCategory == "debit" ? "debit" : "credit"
        self.preferScanOnAppear = preferScanOnAppear
        self.existingCards = existingCards
        self.onSubmit = onSubmit
    }

    private var navigationTitleText: String {
        switch currentStep {
        case .scanCamera:
            return "智能扫描识卡"
        case .form:
            return mode == "add" ? "新增\(cardCategory == "debit" ? "储蓄卡" : "信用卡")" : "编辑卡片"
        }
    }

    var body: some View {
        Group {
            switch currentStep {
            case .scanCamera:
                cameraScanLayoutView
            case .form:
                mainFormView
            }
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("取消") { dismiss() }.disabled(isSaving)
            }
            if currentStep == .form {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { saveCard(forceInitialScan: false) }) {
                        if isSaving { ProgressView().accessibilityLabel("保存") }
                        else { Text("保存").fontWeight(.semibold) }
                    }.disabled(isSaving)
                }
            }
        }
        .onAppear {
            isActive = true
            viewSession = SyncCoordinator.shared.currentSession
            if !didLoad {
                didLoad = true
                setupInitialValues()
            }
        }
        .onDisappear {
            isActive = false
            photoImportTask?.cancel(); scanTask?.cancel(); saveTask?.cancel()
            selectedPhotoItems = []; scanPhotoItem = nil
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            photoImportTask?.cancel()
            photoImportTask = Task { await importSelectedPhotos(newItems) }
        }
        .onChange(of: scanPhotoItem) { _, newItem in
            scanTask?.cancel()
            scanTask = Task { await scanSelectedPhoto(newItem) }
        }
        .sheet(item: $cropRequest) { request in
            CardImageCropSheet(
                request: request,
                onApply: { croppedData, chosenSide in
                    applyCroppedImage(
                        croppedData: croppedData,
                        side: chosenSide,
                        sourceAssetID: request.assetID
                    )
                    cropRequest = nil
                }
            )
        }
        .alert("无法完成常规保存", isPresented: $showValidationAlert) {
            if canKeepInitialScanOnValidation {
                Button("以初始扫描状态保存") {
                    saveCard(forceInitialScan: true)
                }
            }
            Button("继续填写", role: .cancel) {}
        } message: {
            Text(validationMessage)
        }
        .alert(feedbackTitle, isPresented: $showFeedbackAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(feedbackMessage)
        }
    }

    private var mainFormView: some View {
        Form {
            if hasPendingScanCapture || cardToEdit?.isInitialScan == true {
                scanStatusQuickSaveSection
            }

            cardCategorySection

            basicInfoSection

            if cardCategory != "debit" {
                financialInfoSection
            }

            if cardCategory != "debit" {
                billingSection
            }

            if cardCategory != "debit" {
                annualFeeSection
            }

            equityRemarkSection

            cardMediaSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .tint(.blue)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - 扫描快存提示条（初始扫描一键保存）
    private var scanStatusQuickSaveSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cardToEdit?.isInitialScan == true ? "当前处于「初始扫描」状态" : "已捕获扫描结果与低清卡面图")
                            .font(.system(.subheadline, weight: .bold))
                        Text(lastScanSummary ?? "可立即以“初始扫描”状态直接保存，稍后在卡包首页筛选并批量补全；或现在补齐全部必填项正式保存。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }

                if mode == "add" || cardToEdit?.isInitialScan == true {
                    Button {
                        saveCard(forceInitialScan: true)
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "bolt.fill")
                            Text("直接保存（初始扫描）")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.vertical, 9)
                        .foregroundColor(.white)
                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 卡类型
    private var cardCategorySection: some View {
        Section {
            Picker("卡片类型", selection: $cardCategory) {
                Text("信用卡").tag("credit")
                Text("储蓄卡").tag("debit")
            }
            .pickerStyle(.segmented)
            .onChange(of: cardCategory) { _, newValue in
                if newValue != "debit", !isUltimateFreeFee, isQualified.isEmpty {
                    isQualified = "2"
                }
                checkExistingSharedLimit()
            }
        }
    }

    // MARK: - 实时多帧扫描识卡页面（支持实时相机多帧投票 + 手动快门 + 相册 + 直接快存初始扫描）
    private var cameraScanLayoutView: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("对齐银行卡自动多帧识别")
                    .font(.system(.title3, weight: .bold))
                    .foregroundColor(.primary)
                Text("自动执行方向校正、Luhn 验卡与低清卡面存档；也可直接一键保存为初始扫描")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
            .padding(.top, 8)

            LiveCardScannerContainerView(
                countries: countryOptions,
                banks: bankOptions,
                levels: levelOptions,
                isProcessingExternal: isScanningImage,
                onRecognizedAndFillForm: { outcome, source in
                    applyScanOutcome(outcome, source: source, autoQuickSave: false)
                },
                onQuickSaveInitialScan: { outcome, source in
                    applyScanOutcome(outcome, source: source, autoQuickSave: true)
                }
            )
            .padding(.horizontal, 16)

            // 相册选图识别 & 手动录入切换栏
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    PhotosPicker(selection: $scanPhotoItem, matching: .images) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle.fill")
                            Text("从相册选图识别")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        saveCard(forceInitialScan: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                            Text("直接保存（初始扫描）")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                if isScanningImage {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在高精度识别卡面并生成低清快照…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Button {
                    withAnimation { currentStep = .form }
                } label: {
                    Label("切换到手动填写表单", systemImage: "square.and.pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.accentColor)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - 基础信息
    private var basicInfoSection: some View {
        Section("基础信息") {
            EditableOptionField(
                title: "发卡国家",
                systemImage: "globe",
                placeholder: "搜索或输入国家/地区",
                text: $country,
                options: countryOptions,
                allowClearing: true
            )
            .onChange(of: country) { _, _ in
                checkExistingSharedLimit()
            }

            EditableOptionField(
                title: "发卡行",
                systemImage: "building.columns.fill",
                placeholder: "搜索或输入银行名称",
                text: $bank,
                options: bankOptions,
                allowClearing: true,
                showBankLogo: true,
                countryHint: country
            )
            .onChange(of: bank) { _, _ in
                checkExistingSharedLimit()
            }

            // 卡号 + 扫描入口 + 重复卡号非阻断预警
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("卡号", systemImage: "creditcard")
                    TextField("请输入卡号", text: $cardNumber)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .cardNumber)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.body, design: .monospaced))
                        .onChange(of: cardNumber) { _, newValue in
                            let cleaned = WalletCardRules.normalizedDigits(newValue)
                            if cleaned != cardNumber {
                                cardNumber = cleaned
                            }
                        }

                    Button {
                        withAnimation { currentStep = .scanCamera }
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .foregroundColor(.blue)
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 8)
                    .accessibilityLabel("扫描识别银行卡")
                }

                if !duplicateNumberCards.isEmpty {
                    let dupNames = duplicateNumberCards.map { card in
                        let aliasPart = (card.alias ?? "").isEmpty ? "" : "（\(card.alias!)）"
                        return "\(card.displayBankTitle)\(aliasPart)"
                    }.joined(separator: "、")
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.orange)
                            .padding(.top, 1)
                        Text("发现相同卡号：\(dupNames)。如为双币账户或附属卡，仍可继续保存。")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }

            HStack {
                Label("别名", systemImage: "tag.fill")
                TextField("如：招行经典白", text: $alias)
                    .focused($focusedField, equals: .alias)
                    .multilineTextAlignment(.trailing)
            }

            CardLevelPickerField(level: $level)

            EditableOptionField(
                title: "币种",
                systemImage: "dollarsign.circle.fill",
                placeholder: "留空或选择",
                text: $type,
                options: currencyOptions,
                uppercase: true,
                allowClearing: true,
                displayLabel: currencyDisplayLabel
            )
            .onChange(of: type) { _, _ in
                checkExistingSharedLimit()
            }
        }
    }

    // MARK: - 财务信息
    private var financialInfoSection: some View {
        Section("财务信息") {
            HStack {
                Label("授信额度", systemImage: "banknote.fill")
                TextField("0", text: $limitText)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: .limit)
                    .multilineTextAlignment(.trailing)
            }
            Toggle(isOn: $isSharedLimit) {
                Label("共享额度", systemImage: "arrow.triangle.2.circlepath")
            }
            .onChange(of: isSharedLimit) { _, _ in
                checkExistingSharedLimit()
            }
            if isSharedLimit, let existingSharedCard {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "link.circle.fill")
                        .foregroundColor(.green)
                    Text("已匹配同银行共享额度组：\(formatEditableAmount(existingSharedCard.limit)) \(type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (existingSharedCard.type ?? "") : type)")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    // MARK: - 账单信息
    private var billingSection: some View {
        Section("账单信息") {
            HStack {
                Label("账单日", systemImage: "calendar")
                TextField("如：10（号）", text: $accountBillDate)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .billDate)
                    .multilineTextAlignment(.trailing)
                    .onChange(of: accountBillDate) { _, v in
                        if let n = Int(v), n > 31 { accountBillDate = "31" }
                    }
            }
            HStack {
                Label("还款日", systemImage: "calendar.badge.checkmark")
                TextField("如：28（号）", text: $dueDate)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .dueDate)
                    .multilineTextAlignment(.trailing)
                    .onChange(of: dueDate) { _, v in
                        if let n = Int(v), n > 31 { dueDate = "31" }
                    }
            }
            Toggle(isOn: $billingDaySpendingToNextBill) {
                Label("账单日消费计入下期", systemImage: "arrow.forward.circle.fill")
            }
            if !accountBillDate.isEmpty && !dueDate.isEmpty {
                let days = DateCalculator.calculateInterestFreePeriod(
                    accountBillDate: accountBillDate, dueDate: dueDate,
                    billingDayToNextBill: billingDaySpendingToNextBill)
                HStack {
                    Label("最长免息期", systemImage: "clock.fill")
                    Spacer()
                    Text("\(days) 天")
                        .foregroundColor(.blue)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - 年费信息
    private var annualFeeSection: some View {
        Section("年费信息") {
            HStack {
                Label("年费金额", systemImage: "dollarsign.circle")
                TextField("0", text: $annualFeeText)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: .annualFee)
                    .multilineTextAlignment(.trailing)
            }
            if !isUltimateFreeFee {
                Picker(selection: $isQualified) {
                    Text("未达标").tag("2")
                    Text("已达标").tag("1")
                } label: {
                    Label("年费达标状态", systemImage: "checkmark.seal.fill")
                }
                HStack {
                    Label("下次收费时间", systemImage: "clock.badge.exclamationmark.fill")
                    Spacer()
                    if let date = nextAnnualFeeCollectionTime {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .foregroundColor(.secondary)
                    } else {
                        Text("未设置").foregroundColor(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { showNextFeeDatePicker = true }
                .sheet(isPresented: $showNextFeeDatePicker) {
                    DatePickerSheet(title: "下次年费收取时间", date: $nextAnnualFeeCollectionTime)
                }
            }
            Toggle(isOn: $isUltimateFreeFee) {
                Label("终免年费", systemImage: "infinity.circle.fill")
            }
            .onChange(of: isUltimateFreeFee) { _, v in if v { isQualified = "3" } else { isQualified = "2" } }
            HStack {
                Label("上次提额时间", systemImage: "chart.line.uptrend.xyaxis")
                Spacer()
                if let date = lastTime {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .foregroundColor(.secondary)
                } else {
                    Text("未设置").foregroundColor(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { showLastTimePicker = true }
            .sheet(isPresented: $showLastTimePicker) {
                DatePickerSheet(title: "上次提额时间", date: $lastTime)
            }
        }
    }

    // MARK: - CVV / 有效期 / 权益备注
    private var equityRemarkSection: some View {
        Section("安全 & 附加信息") {
            HStack {
                Label("CVV", systemImage: "lock.shield.fill")
                TextField("•••", text: $cvv)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .cvv)
                    .multilineTextAlignment(.trailing)
            }
            HStack {
                Label("有效期 (MM/YY)", systemImage: "calendar.badge.clock")
                TextField("如：08/28", text: $valid)
                    .multilineTextAlignment(.trailing)
                    .onChange(of: valid) { _, v in
                        let digits = v.filter { $0.isNumber }
                        if digits.count >= 4 && !v.contains("-") && digits.count <= 4 {
                            let month = String(digits.prefix(2))
                            let year = String(digits.dropFirst(2).prefix(2))
                            let formatted = "\(month)/\(year)"
                            if formatted != valid {
                                valid = formatted
                            }
                        }
                    }
            }
            HStack {
                Label("权益描述", systemImage: "star.fill")
                TextField("如：免费机场贵宾厅…", text: $equity, axis: .vertical)
                    .focused($focusedField, equals: .equity)
                    .lineLimit(3...6)
            }
            HStack {
                Label("备注", systemImage: "note.text")
                TextField("备注信息…", text: $remark, axis: .vertical)
                    .focused($focusedField, equals: .remark)
                    .lineLimit(2...4)
            }
        }
    }

    // MARK: - 卡片媒体文件 & 正背面裁切
    private var cardMediaSection: some View {
        Section("卡片图片与正背面裁切") {
            HStack {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 8,
                    matching: .images
                ) {
                    Label("添加卡片图片", systemImage: "photo.badge.plus")
                }

                Spacer()

                Button {
                    withAnimation { currentStep = .scanCamera }
                } label: {
                    Label("扫描补图", systemImage: "camera.viewfinder")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
            }

            if cardImages.isEmpty {
                Text("暂无卡片图片。扫描卡片时会自动保存低清正面图，添加后也可随时裁切设为卡面正面或背面。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                Text("共 \(cardImages.count) 张图片 · 总大小 \(CardImageSizing.formattedSize(cardImages.reduce(0) { $0 + CardImageSizing.byteCount($1) })) · 点击“裁切卡面”可裁切为正面或背面")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(cardImages) { image in
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    CachedCardThumbnailView(asset: image, width: 162, height: 102)

                                    if let side = image.side {
                                        Text(side == "front" ? "正面" : "背面")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(
                                                (side == "front" ? Color.blue : Color.purple).opacity(0.92),
                                                in: Capsule()
                                            )
                                            .padding(6)
                                    }
                                }

                                // 裁切与正背面设定栏
                                HStack(spacing: 6) {
                                    Button {
                                        openCropper(for: image, preferredSide: image.side ?? "front")
                                    } label: {
                                        Label("裁切卡面", systemImage: "crop")
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    }
                                    .buttonStyle(.borderless)

                                    Menu {
                                        Button {
                                            openCropper(for: image, preferredSide: "front")
                                        } label: {
                                            Label("裁切并设为正面", systemImage: "creditcard.fill")
                                        }
                                        Button {
                                            openCropper(for: image, preferredSide: "back")
                                        } label: {
                                            Label("裁切并设为背面", systemImage: "creditcard.and.123")
                                        }
                                        Divider()
                                        Button {
                                            cardImages = CardImageAsset.assigningSide("front", to: image.id, in: cardImages)
                                        } label: {
                                            Label("直接标记为正面", systemImage: image.side == "front" ? "checkmark" : "rectangle.portrait.tophalf.filled")
                                        }
                                        Button {
                                            cardImages = CardImageAsset.assigningSide("back", to: image.id, in: cardImages)
                                        } label: {
                                            Label("直接标记为背面", systemImage: image.side == "back" ? "checkmark" : "rectangle.portrait.bottomhalf.filled")
                                        }
                                        if image.side != nil {
                                            Button {
                                                cardImages = CardImageAsset.assigningSide(nil, to: image.id, in: cardImages)
                                            } label: {
                                                Label("取消正背面标记", systemImage: "xmark.circle")
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis.circle")
                                            .font(.system(size: 14))
                                    }
                                    .buttonStyle(.borderless)

                                    Spacer()

                                    Button(role: .destructive) {
                                        cardImages.removeAll { $0.id == image.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13))
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .frame(width: 162)

                                Text(image.name.isEmpty ? image.source : image.name)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 162, alignment: .leading)
                                Text("\(CardImageSizing.formattedSize(CardImageSizing.byteCount(image))) · \(CardImageSizing.formattedUploadTime(image.createdAt))")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 162, alignment: .leading)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Save & Quick-Save (`初始扫描`)
    private func saveCard(forceInitialScan: Bool) {
        guard !isSaving, isActive, viewSession?.isValid == true else { return }
        let cleanCountry = country.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBank = bank.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNumber = WalletCardRules.normalizedDigits(cardNumber)
        let normalizedValid = DataMigrationManager.convertValidToMMYY(valid.isEmpty ? nil : valid)
        let cleanValid = normalizedValid.isEmpty ? valid.trimmingCharacters(in: .whitespacesAndNewlines) : normalizedValid
        let cleanType = type.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        if !forceInitialScan {
            let allowFallbackToInitial = (cardToEdit?.isInitialScan == true) || hasPendingScanCapture
            if cleanCountry.isEmpty {
                showValidation("请选择或输入发卡国家", allowInitialScanFallback: allowFallbackToInitial)
                return
            }
            if cleanBank.isEmpty {
                showValidation("请选择或输入发卡银行", allowInitialScanFallback: allowFallbackToInitial)
                return
            }
            if cleanNumber.isEmpty {
                focusedField = .cardNumber
                showValidation("请输入银行卡号", allowInitialScanFallback: allowFallbackToInitial)
                return
            }
            if cleanNumber.count < 13 || cleanNumber.count > 20 {
                focusedField = .cardNumber
                showValidation("卡号长度需为 13-20 位", allowInitialScanFallback: allowFallbackToInitial)
                return
            }
            if !isValidExpiry(normalizedValid) {
                showValidation("请输入有效期，格式为 MM/YY", allowInitialScanFallback: allowFallbackToInitial)
                return
            }
        }

        if !cvv.isEmpty && cvv.range(of: "^\\d{3,4}$", options: .regularExpression) == nil {
            focusedField = .cvv
            showValidation("CVV 需要是 3-4 位数字", allowInitialScanFallback: false)
            return
        }
        if cardCategory != "debit", !limitText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, parseAmount(limitText) == nil {
            focusedField = .limit
            showValidation("请输入正确的额度", allowInitialScanFallback: false)
            return
        }
        if cardCategory != "debit", !annualFeeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, parseAmount(annualFeeText) == nil {
            focusedField = .annualFee
            showValidation("请输入正确的年费金额", allowInitialScanFallback: false)
            return
        }

        let nowMs = DataMigrationManager.currentTimestampMilliseconds()
        let isDebitCard = cardCategory == "debit"
        let limit = isDebitCard ? 0 : (parseAmount(limitText) ?? 0)
        let annualFee = isDebitCard ? 0 : (parseAmount(annualFeeText) ?? 0)
        let resolvedCreatedAt: Double? = (mode == "add") ? (cardToEdit?.createdAt ?? nowMs) : cardToEdit?.createdAt
        let resolvedInitialScan = forceInitialScan

        let newCard = SharedCard(
            id: cardToEdit?.id ?? UUID().uuidString,
            cardCategory: cardCategory,
            country: cleanCountry,
            bank: cleanBank,
            cardNumber: cleanNumber,
            alias: alias.trimmedNilIfEmpty,
            level: level.trimmedNilIfEmpty,
            type: cleanType,
            limit: limit,
            cvv: cvv.trimmedNilIfEmpty,
            valid: cleanValid.isEmpty ? nil : cleanValid,
            annualFee: annualFee,
            isQualified: isDebitCard ? "" : (isUltimateFreeFee ? "3" : isQualified),
            nextAnnualFeeCollectionTime: isDebitCard || isUltimateFreeFee ? nil : nextAnnualFeeCollectionTime.map { $0.timeIntervalSince1970 * 1000 },
            lastTime: isDebitCard ? nil : lastTime.map { $0.timeIntervalSince1970 * 1000 },
            accountBillDate: isDebitCard ? nil : accountBillDate.trimmedNilIfEmpty,
            dueDate: isDebitCard ? nil : dueDate.trimmedNilIfEmpty,
            billingDaySpendingToNextBill: billingDaySpendingToNextBill,
            equity: equity.trimmedNilIfEmpty,
            remark: remark.trimmedNilIfEmpty,
            lastModifyTime: nowMs,
            isSharedLimit: isDebitCard ? false : isSharedLimit,
            isFavorite: cardToEdit?.isFavorite ?? false,
            sortOrder: cardToEdit?.sortOrder,
            createdAt: resolvedCreatedAt,
            isInitialScan: resolvedInitialScan,
            cardImages: cardImages,
            extraFields: cardToEdit?.extraFields ?? [:]
        )

        isSaving = true
        let token = viewSession
        saveTask = Task {
            defer { isSaving = false }
            do {
                guard let token, token.isValid, isActive, !Task.isCancelled else { throw CancellationError() }
                try await WalletSession.$current.withValue(token) { try await onSubmit(newCard) }
                guard isActive, viewSession?.isValid == true, !Task.isCancelled else { return }
                dismiss()
            } catch is CancellationError { }
            catch {
                guard isActive, viewSession?.isValid == true else { return }
                showValidation("未能保存卡片，请重试；已有数据没有被更改", allowInitialScanFallback: false)
            }
        }
    }

    private func showValidation(_ message: String, allowInitialScanFallback: Bool) {
        validationMessage = message
        canKeepInitialScanOnValidation = allowInitialScanFallback
        showValidationAlert = true
    }

    private func checkExistingSharedLimit() {
        guard cardCategory != "debit", isSharedLimit else {
            existingSharedCard = nil
            return
        }

        let cleanCountry = country.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBank = bank.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanType = type.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanBank.isEmpty else {
            existingSharedCard = nil
            return
        }

        let match = existingCards.first { item in
            let itemType = (item.type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return item.id != cardToEdit?.id &&
                item.cardCategory != "debit" &&
                item.country == cleanCountry &&
                itemType == cleanType &&
                item.isSharedLimit &&
                BankNameNormalizer.namesReferToSameBank(item.bank, cleanBank)
        }

        existingSharedCard = match
        if mode == "add", let match {
            limitText = formatEditableAmount(match.limit)
            if cleanType.isEmpty {
                type = match.type ?? ""
            }
        }
    }

    private func parseAmount(_ input: String) -> Double? {
        let cleaned = input
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, let value = Double(cleaned), value >= 0 else { return nil }
        return value
    }

    private func formatEditableAmount(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "" }
        if value.rounded(.towardZero) == value, value >= Double(Int64.min), value < Double(Int64.max) {
            return String(Int64(value))
        }
        return String(value)
    }

    private func isValidExpiry(_ input: String) -> Bool {
        guard input.range(of: "^\\d{2}/\\d{2}$", options: .regularExpression) != nil,
              let month = Int(input.prefix(2)) else {
            return false
        }
        return (1...12).contains(month)
    }

    // MARK: - 图片导入与裁切
    private func openCropper(for asset: CardImageAsset, preferredSide: String) {
        let payload = asset.data.range(of: "base64,").map { String(asset.data[$0.upperBound...]) } ?? asset.data
        guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters),
              let uiImage = UIImage(data: data) else {
            showFeedback(title: "无法裁切图片", message: "图片数据无法解码，请重新上传更清晰的图片。")
            return
        }
        cropRequest = CardCropRequest(assetID: asset.id, image: uiImage, initialSide: preferredSide)
    }

    private func applyCroppedImage(croppedData: Data, side: String, sourceAssetID: String?) {
        let base64 = "data:image/jpeg;base64,\(croppedData.base64EncodedString())"
        let validSide = CardImageAsset.normalizedSide(side) ?? "front"
        let fileName = "card_\(validSide).jpg"
        if let sourceAssetID, let index = cardImages.firstIndex(where: { $0.id == sourceAssetID }) {
            cardImages[index].data = base64
            cardImages[index].mimeType = "image/jpeg"
            cardImages[index].name = fileName
            cardImages[index].createdAt = DataMigrationManager.currentTimestampMilliseconds()
            cardImages = CardImageAsset.assigningSide(validSide, to: sourceAssetID, in: cardImages)
            CardImageCache.shared.suspendForLock()
        } else if CardImagePolicy.canAppend(existing: cardImages.count, incoming: 1) {
            let newAsset = CardImageAsset(
                mimeType: "image/jpeg",
                data: base64,
                source: "ios_crop",
                name: fileName,
                side: validSide
            )
            cardImages.append(newAsset)
            cardImages = CardImageAsset.assigningSide(validSide, to: newAsset.id, in: cardImages)
        } else {
            showImageImportError()
        }
    }

    private func importSelectedPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        guard CardImagePolicy.canAppend(existing: cardImages.count, incoming: items.count) else {
            showImageImportError(); selectedPhotoItems = []; return
        }
        var imported: [CardImageAsset] = []
        let startCount = cardImages.count
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let encoded = await Task.detached(priority: .userInitiated) {
                CardImagePolicy.jpeg(from: data)
            }.value
            guard let jpeg = encoded else { continue }
            guard !Task.isCancelled, isActive, viewSession?.isValid == true else { return }
            imported.append(CardImageAsset(
                mimeType: "image/jpeg",
                data: "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
                source: "ios_upload",
                name: "card_image_\(startCount + index + 1).jpg"
            ))
        }
        guard !Task.isCancelled, isActive, viewSession?.isValid == true else { return }
        if CardImagePolicy.canAppend(existing: cardImages.count, incoming: imported.count) {
            cardImages.append(contentsOf: imported)
        }
        if imported.count != items.count { showImageImportError() }
        selectedPhotoItems = []
    }

    private func showImageImportError() {
        feedbackTitle = NSLocalizedString("图片未能添加", comment: "")
        feedbackMessage = NSLocalizedString("每张卡最多20张图片，单张原图不超过10MB；图片会压缩保存。原有图片不受影响。", comment: "")
        showFeedbackAlert = true
    }

    // MARK: - 相册 / 相机扫描落盘逻辑
    private func scanSelectedPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        defer { scanPhotoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let cgImage = image.cgImage else {
            showFeedback(title: "识别失败", message: "无法读取这张图片，请换一张更清晰的卡面照片。")
            return
        }
        guard isActive, viewSession?.isValid == true, !Task.isCancelled else { return }
        let input = ScanInputImage(
            cgImage: cgImage,
            orientation: CardImageTextScanner.cgOrientation(from: image.imageOrientation),
            cropToGuideROI: false
        )
        isScanningImage = true
        let countries = countryOptions
        let banks = bankOptions
        let levels = levelOptions
        let outcome = await Task.detached(priority: .userInitiated) {
            CardImageTextScanner.recognize(
                input: input,
                countries: countries,
                banks: banks,
                levels: levels
            )
        }.value
        guard isActive, viewSession?.isValid == true, !Task.isCancelled else {
            isScanningImage = false
            return
        }
        isScanningImage = false
        applyScanOutcome(outcome, source: "scan_lowres", autoQuickSave: false)
    }

    private func applyScanOutcome(_ outcome: CardScanOutcome, source: String, autoQuickSave: Bool) {
        guard isActive, viewSession?.isValid == true, !Task.isCancelled else { return }
        var changedFields: [String] = []

        if let lowRes = outcome.lowResJPEG {
            if CardImagePolicy.canAppend(existing: cardImages.count, incoming: 1) {
                let hasFront = cardImages.contains { $0.side == "front" }
                let asset = CardImageAsset(
                    mimeType: "image/jpeg",
                    data: "data:image/jpeg;base64,\(lowRes.base64EncodedString())",
                    source: source,
                    name: hasFront ? "scan_snapshot_\(cardImages.count + 1).jpg" : "scan_front.jpg",
                    side: hasFront ? nil : "front"
                )
                cardImages.append(asset)
            } else {
                showImageImportError()
            }
        }

        let result = outcome.result
        if let detectedNumber = result.cardNumber, self.cardNumber.isEmpty {
            self.cardNumber = detectedNumber
            changedFields.append("卡号")
        }
        if let expiry = result.expiry, valid.isEmpty {
            valid = expiry
            changedFields.append("有效期")
        }
        if let matchedBank = result.bank, bank.isEmpty {
            bank = matchedBank
            changedFields.append("发卡行")
        }
        if let matchedCountry = result.country, country.isEmpty {
            country = matchedCountry
            changedFields.append("发卡国家")
        }
        if let matchedCurrency = result.currency, type.isEmpty {
            type = matchedCurrency
            changedFields.append("币种")
        }
        if let matchedLevel = result.level, level.isEmpty {
            level = CardLevelGroup.normalize(matchedLevel)
            changedFields.append("卡级别")
        }

        hasPendingScanCapture = true
        checkExistingSharedLimit()

        if autoQuickSave {
            saveCard(forceInitialScan: true)
            return
        }

        var summaryText = changedFields.isEmpty
            ? "未识别到完整卡号或有效期，低清卡面图已自动保存。"
            : "已识别并填入：\(changedFields.joined(separator: "、"))（低清卡面图已自动保存为正面）。"

        let dups = WalletCardRules.duplicateCards(
            for: self.cardNumber,
            excludingCardID: cardToEdit?.id,
            in: existingCards
        )
        if !dups.isEmpty {
            let names = dups.map(\.displayBankTitle).joined(separator: "、")
            summaryText += " 注意：卡包中已存在相同卡号（\(names)）。"
        }
        lastScanSummary = summaryText

        withAnimation {
            currentStep = .form
        }
    }

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private func showFeedback(title: String, message: String) {
        feedbackTitle = title
        feedbackMessage = message
        showFeedbackAlert = true
    }

    private func mergedOptions(_ primary: [String], _ secondary: [String]) -> [String] {
        var seen = Set<String>()
        return (primary + secondary)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { value in
                guard !value.isEmpty else { return false }
                let key = value.lowercased()
                if seen.contains(key) { return false }
                seen.insert(key)
                return true
            }
    }

    // MARK: - Setup
    private func setupInitialValues() {
        if mode == "add" {
            currentStep = (preferScanOnAppear || cameraAvailable) ? .scanCamera : .form
        }

        if let card = cardToEdit {
            cardCategory = card.cardCategory
            country = card.country
            bank = card.bank
            cardNumber = card.cardNumber
            alias = card.alias ?? ""
            level = CardLevelGroup.normalize(card.level ?? "")
            type = card.type ?? ""
            limitText = formatEditableAmount(card.limit)
            cvv = card.cvv ?? ""
            valid = card.valid ?? ""
            annualFeeText = formatEditableAmount(card.annualFee)
            let rawQualified = card.isQualified ?? ""
            isUltimateFreeFee = rawQualified == "3"
            isQualified = rawQualified.isEmpty ? (card.cardCategory == "debit" ? "" : "2") : rawQualified
            nextAnnualFeeCollectionTime = DataMigrationManager.date(fromTimestamp: card.nextAnnualFeeCollectionTime)
            lastTime = DataMigrationManager.date(fromTimestamp: card.lastTime)
            accountBillDate = card.accountBillDate ?? ""
            dueDate = card.dueDate ?? ""
            billingDaySpendingToNextBill = card.billingDaySpendingToNextBill
            isSharedLimit = card.isSharedLimit
            equity = card.equity ?? ""
            remark = card.remark ?? ""
            cardImages = card.cardImages
        } else {
            cardCategory = initialCardCategory == "debit" ? "debit" : "credit"
            country = ""
            type = ""
            isQualified = cardCategory == "debit" ? "" : "2"
            billingDaySpendingToNextBill = true
            isSharedLimit = true
            cardImages = []
        }
        checkExistingSharedLimit()
    }
}

// MARK: - 原生 SwiftUI 1.586:1 卡片正背面交互式裁切器
private struct CardCropRequest: Identifiable {
    let id = UUID()
    let assetID: String?
    let image: UIImage
    let initialSide: String
}

private struct CardImageCropSheet: View {
    let request: CardCropRequest
    let onApply: (Data, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var targetSide: String
    @State private var quarterTurns = 0
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var rotatedImage: UIImage
    @State private var isExporting = false

    init(request: CardCropRequest, onApply: @escaping (Data, String) -> Void) {
        self.request = request
        self.onApply = onApply
        _targetSide = State(initialValue: request.initialSide == "back" ? "back" : "front")
        _rotatedImage = State(initialValue: CardImageCropperEngine.uprightImage(request.image, quarterTurns: 0))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Picker("卡面位置", selection: $targetSide) {
                    Text("设为卡片正面").tag("front")
                    Text("设为卡片背面").tag("back")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 12)

                GeometryReader { proxy in
                    let canvasSize = proxy.size
                    let cropWidth = max(220, min(canvasSize.width - 36, (canvasSize.height - 24) * 1.586))
                    let cropHeight = cropWidth / 1.586
                    let cropSize = CGSize(width: cropWidth, height: cropHeight)
                    let baseImageSize = CardImageCropperEngine.aspectFillSize(
                        imageSize: rotatedImage.size,
                        targetSize: cropSize
                    )

                    ZStack {
                        Color.black.opacity(0.92)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Image(uiImage: rotatedImage)
                            .resizable()
                            .frame(width: baseImageSize.width, height: baseImageSize.height)
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        offset = CardImageCropperEngine.clampedOffset(
                                            CGSize(
                                                width: lastOffset.width + value.translation.width,
                                                height: lastOffset.height + value.translation.height
                                            ),
                                            baseSize: baseImageSize,
                                            scale: scale,
                                            cropSize: cropSize
                                        )
                                    }
                                    .onEnded { _ in
                                        lastOffset = offset
                                    }
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let nextScale = min(max(1.0, lastScale * value), 5.0)
                                        scale = nextScale
                                        offset = CardImageCropperEngine.clampedOffset(
                                            offset,
                                            baseSize: baseImageSize,
                                            scale: nextScale,
                                            cropSize: cropSize
                                        )
                                    }
                                    .onEnded { _ in
                                        lastScale = scale
                                        lastOffset = offset
                                    }
                            )

                        // 半透明遮罩留出 1.586:1 圆角卡面视窗
                        CardCropOverlayMask(cropSize: cropSize)
                            .allowsHitTesting(false)
                    }
                    .frame(width: canvasSize.width, height: canvasSize.height)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 16) {
                            Button {
                                quarterTurns = (quarterTurns + 1) % 4
                                rotatedImage = CardImageCropperEngine.uprightImage(request.image, quarterTurns: quarterTurns)
                                scale = 1.0; lastScale = 1.0
                                offset = .zero; lastOffset = .zero
                            } label: {
                                Label("旋转 90°", systemImage: "rotate.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.spring(duration: 0.25)) {
                                    scale = 1.0; lastScale = 1.0
                                    offset = .zero; lastOffset = .zero
                                }
                            } label: {
                                Label("重置缩放", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .environment(\.colorScheme, .dark)
                        .padding(.bottom, 14)
                    }
                    .onChange(of: targetSide) { _, _ in }
                    .background(
                        Color.clear.preference(
                            key: CropViewportSizeKey.self,
                            value: cropSize
                        )
                    )
                }
                .padding(.horizontal, 16)

                HStack(spacing: 12) {
                    Button {
                        exportCropped(as: "front")
                    } label: {
                        Label("裁切为正面", systemImage: "creditcard.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(targetSide == "front" ? .white : .accentColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                targetSide == "front" ? Color.accentColor : Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)

                    Button {
                        exportCropped(as: "back")
                    } label: {
                        Label("裁切为背面", systemImage: "creditcard.and.123")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(targetSide == "back" ? .white : .purple)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                targetSide == "back" ? Color.purple : Color.purple.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .onPreferenceChange(CropViewportSizeKey.self) { size in
                if size.width > 0 { currentCropSize = size }
            }
            .navigationTitle("裁切卡面（1.586:1）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    @State private var currentCropSize = CGSize(width: 300, height: 300 / 1.586)

    private struct SendableCGImage: @unchecked Sendable {
        let value: CGImage
    }

    private func exportCropped(as side: String) {
        guard !isExporting, let cgImage = rotatedImage.cgImage else { return }
        isExporting = true
        let imageBox = SendableCGImage(value: cgImage)
        let imageSize = rotatedImage.size
        let cropSize = currentCropSize
        let currentScale = scale
        let currentOffset = offset
        Task {
            let data = await Task.detached(priority: .userInitiated) {
                CardImageCropperEngine.cropToJPEG(
                    cgImage: imageBox.value,
                    imagePointSize: imageSize,
                    cropSize: cropSize,
                    scale: currentScale,
                    offset: currentOffset
                )
            }.value
            await MainActor.run {
                isExporting = false
                if let data {
                    onApply(data, side)
                }
            }
        }
    }
}

private struct CropViewportSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 { value = next }
    }
}

private struct CardCropOverlayMask: View {
    let cropSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(
                x: (proxy.size.width - cropSize.width) / 2,
                y: (proxy.size.height - cropSize.height) / 2,
                width: cropSize.width,
                height: cropSize.height
            )
            ZStack {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: proxy.size))
                    path.addRoundedRect(in: rect, cornerSize: CGSize(width: 18, height: 18))
                }
                .fill(Color.black.opacity(0.56), style: FillStyle(eoFill: true))

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: cropSize.width, height: cropSize.height)
            }
        }
    }
}

private enum CardImageCropperEngine {
    static func uprightImage(_ image: UIImage, quarterTurns: Int) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let baseCI = CIImage(cgImage: cg).oriented(CardImageTextScanner.cgOrientation(from: image.imageOrientation))
        var oriented = baseCI
        for _ in 0..<(quarterTurns % 4) {
            oriented = oriented.oriented(.right)
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let outputCG = context.createCGImage(oriented, from: oriented.extent) else { return image }
        return UIImage(cgImage: outputCG)
    }

    nonisolated static func aspectFillSize(imageSize: CGSize, targetSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, targetSize.width > 0, targetSize.height > 0 else {
            return targetSize
        }
        let scale = max(targetSize.width / imageSize.width, targetSize.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    nonisolated static func clampedOffset(
        _ proposed: CGSize,
        baseSize: CGSize,
        scale: CGFloat,
        cropSize: CGSize
    ) -> CGSize {
        let scaledW = baseSize.width * scale
        let scaledH = baseSize.height * scale
        let maxOffsetX = max(0, (scaledW - cropSize.width) / 2)
        let maxOffsetY = max(0, (scaledH - cropSize.height) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxOffsetX), maxOffsetX),
            height: min(max(proposed.height, -maxOffsetY), maxOffsetY)
        )
    }

    nonisolated static func cropToJPEG(
        cgImage: CGImage,
        imagePointSize: CGSize,
        cropSize: CGSize,
        scale: CGFloat,
        offset: CGSize
    ) -> Data? {
        let baseSize = aspectFillSize(imageSize: imagePointSize, targetSize: cropSize)
        let displayedW = baseSize.width * scale
        let displayedH = baseSize.height * scale
        guard displayedW > 1, displayedH > 1 else { return nil }

        let pixelW = CGFloat(cgImage.width)
        let pixelH = CGFloat(cgImage.height)
        let pixelsPerPointX = pixelW / displayedW
        let pixelsPerPointY = pixelH / displayedH

        let visibleOriginX = (displayedW - cropSize.width) / 2 - offset.width
        let visibleOriginY = (displayedH - cropSize.height) / 2 - offset.height

        let cropRect = CGRect(
            x: max(0, visibleOriginX * pixelsPerPointX),
            y: max(0, visibleOriginY * pixelsPerPointY),
            width: min(pixelW, cropSize.width * pixelsPerPointX),
            height: min(pixelH, cropSize.height * pixelsPerPointY)
        ).integral

        let bounded = cropRect.intersection(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        guard bounded.width > 16, bounded.height > 16,
              let croppedCG = cgImage.cropping(to: bounded) else {
            return CardImagePolicy.normalizedJPEG(from: cgImage)
        }
        return CardImagePolicy.normalizedJPEG(from: croppedCG)
    }
}

// MARK: - 日期选择 Sheet
private struct DatePickerSheet: View {
    let title: String
    @Binding var date: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate = Date()

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                Spacer()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("清除") { date = nil; dismiss() }
                        .foregroundColor(.red)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("确认") { date = selectedDate; dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { selectedDate = date ?? Date() }
    }
}

// MARK: - 实时相机取景 + 多帧投票识别容器
struct ScanInputImage: @unchecked Sendable {
    let cgImage: CGImage
    let orientation: CGImagePropertyOrientation
    let cropToGuideROI: Bool
}

struct CardScanResult: Sendable, Equatable {
    var cardNumber: String?
    var expiry: String?
    var bank: String?
    var country: String?
    var currency: String?
    var level: String?
    var isLuhnValid = false
}

struct CardScanOutcome: Sendable {
    var result: CardScanResult
    var lowResJPEG: Data?
}

private struct LiveCardScannerContainerView: View {
    let countries: [String]
    let banks: [String]
    let levels: [String]
    let isProcessingExternal: Bool
    let onRecognizedAndFillForm: (CardScanOutcome, String) -> Void
    let onQuickSaveInitialScan: (CardScanOutcome, String) -> Void

    @State private var livePreviewResult = CardScanResult()
    @State private var latestConsensusOutcome: CardScanOutcome?
    @State private var torchOn = false
    @State private var triggerShutterToken = 0
    @State private var triggerQuickSaveToken = 0
    @State private var cameraAuthorized = false
    @State private var cameraChecked = false

    private var cameraSupported: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                if cameraSupported && cameraAuthorized {
                    LiveCameraPreviewRepresentable(
                        countries: countries,
                        banks: banks,
                        levels: levels,
                        torchOn: torchOn,
                        shutterToken: triggerShutterToken,
                        quickSaveToken: triggerQuickSaveToken,
                        onLiveCandidate: { candidate in
                            livePreviewResult = candidate
                        },
                        onConsensusLocked: { outcome in
                            latestConsensusOutcome = outcome
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            onRecognizedAndFillForm(outcome, "scan_lowres")
                        },
                        onManualCaptureFinished: { outcome, shouldQuickSave in
                            latestConsensusOutcome = outcome
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            if shouldQuickSave {
                                onQuickSaveInitialScan(outcome, "scan_lowres")
                            } else {
                                onRecognizedAndFillForm(outcome, "scan_lowres")
                            }
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                        .overlay {
                            VStack(spacing: 12) {
                                Image(systemName: "camera.viewfinder")
                                    .font(.system(size: 42))
                                    .foregroundColor(.accentColor)
                                Text(cameraSupported ? "请在系统设置中允许相机权限，或直接使用下方相册选图识别" : "当前设备无可用相机，请使用下方“从相册选图识别”")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 28)
                            }
                        }
                }

                // 1.586:1 实体银行卡取景引导框
                GeometryReader { proxy in
                    let frameW = min(proxy.size.width * 0.86, (proxy.size.height - 72) * 1.586)
                    let frameH = max(120, frameW / 1.586)
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        livePreviewResult.isLuhnValid ? .green : .white,
                                        livePreviewResult.isLuhnValid ? .mint : .blue.opacity(0.85)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: 2.5)
                            )
                            .frame(width: frameW, height: frameH)

                        VStack {
                            HStack {
                                if cameraSupported && cameraAuthorized {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(livePreviewResult.isLuhnValid ? Color.green : Color.orange)
                                            .frame(width: 7, height: 7)
                                        Text(liveStatusBadgeText)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                                }
                                Spacer()
                                if cameraSupported && cameraAuthorized {
                                    Button {
                                        torchOn.toggle()
                                    } label: {
                                        Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(torchOn ? .yellow : .white)
                                            .frame(width: 34, height: 34)
                                            .background(Color.black.opacity(0.52), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(torchOn ? "关闭手电筒" : "开启手电筒")
                                }
                            }
                            .padding(12)

                            Spacer()

                            if cameraSupported && cameraAuthorized {
                                HStack(spacing: 16) {
                                    Button {
                                        triggerShutterToken += 1
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "camera.aperture")
                                            Text("拍照识别")
                                        }
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Color.white, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isProcessingExternal)

                                    Button {
                                        if let latestConsensusOutcome {
                                            onQuickSaveInitialScan(latestConsensusOutcome, "scan_lowres")
                                        } else {
                                            triggerQuickSaveToken += 1
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "bolt.fill")
                                            Text("抓拍快存")
                                        }
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Color.orange, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isProcessingExternal)
                                }
                                .padding(.bottom, 12)
                            }
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 300)
        }
        .task {
            guard cameraSupported, !cameraChecked else { return }
            cameraChecked = true
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            switch status {
            case .authorized:
                cameraAuthorized = true
            case .notDetermined:
                cameraAuthorized = await AVCaptureDevice.requestAccess(for: .video)
            default:
                cameraAuthorized = false
            }
        }
    }

    private var liveStatusBadgeText: String {
        if let pan = livePreviewResult.cardNumber, !pan.isEmpty {
            let suffix = String(pan.suffix(4))
            let bankPart = livePreviewResult.bank.map { "\($0) · " } ?? ""
            let expPart = livePreviewResult.expiry.map { " · \($0)" } ?? ""
            return "\(bankPart)•••• \(suffix)\(expPart)"
        }
        return "请将卡号与有效期置于框内"
    }
}

private final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private struct LiveCameraPreviewRepresentable: UIViewRepresentable {
    let countries: [String]
    let banks: [String]
    let levels: [String]
    let torchOn: Bool
    let shutterToken: Int
    let quickSaveToken: Int
    let onLiveCandidate: @MainActor (CardScanResult) -> Void
    let onConsensusLocked: @MainActor (CardScanOutcome) -> Void
    let onManualCaptureFinished: @MainActor (CardScanOutcome, Bool) -> Void

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = context.coordinator.session
        context.coordinator.startSession()
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        context.coordinator.updateOptions(countries: countries, banks: banks, levels: levels)
        context.coordinator.setTorch(enabled: torchOn)
        context.coordinator.checkCaptureTriggers(shutterToken: shutterToken, quickSaveToken: quickSaveToken)
    }

    static func dismantleUIView(_ uiView: CameraPreviewUIView, coordinator: Coordinator) {
        coordinator.stopSession()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            countries: countries,
            banks: banks,
            levels: levels,
            onLiveCandidate: onLiveCandidate,
            onConsensusLocked: onConsensusLocked,
            onManualCaptureFinished: onManualCaptureFinished
        )
    }

    final class Coordinator: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
        let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "wallet.ios.live-card-camera", qos: .userInitiated)
        private let stateLock = NSLock()

        private var countries: [String]
        private var banks: [String]
        private var levels: [String]
        private var isConfigured = false
        private var isAnalyzingFrame = false
        private var didEmitConsensus = false
        private var lastFrameAnalyzedAt: TimeInterval = 0
        private var lastShutterToken = 0
        private var lastQuickSaveToken = 0
        private var pendingManualCaptureMode: ManualMode?

        // 多帧共识投票池
        private var numberVotes: [String: Int] = [:]
        private var expiryVotes: [String: Int] = [:]
        private var bankVotes: [String: Int] = [:]
        private var latestCountry: String?
        private var latestCurrency: String?
        private var latestLevel: String?

        private enum ManualMode {
            case fillForm
            case quickSaveInitial
        }

        private let onLiveCandidate: @MainActor (CardScanResult) -> Void
        private let onConsensusLocked: @MainActor (CardScanOutcome) -> Void
        private let onManualCaptureFinished: @MainActor (CardScanOutcome, Bool) -> Void

        init(
            countries: [String],
            banks: [String],
            levels: [String],
            onLiveCandidate: @escaping @MainActor (CardScanResult) -> Void,
            onConsensusLocked: @escaping @MainActor (CardScanOutcome) -> Void,
            onManualCaptureFinished: @escaping @MainActor (CardScanOutcome, Bool) -> Void
        ) {
            self.countries = countries
            self.banks = banks
            self.levels = levels
            self.onLiveCandidate = onLiveCandidate
            self.onConsensusLocked = onConsensusLocked
            self.onManualCaptureFinished = onManualCaptureFinished
        }

        func updateOptions(countries: [String], banks: [String], levels: [String]) {
            stateLock.lock()
            self.countries = countries
            self.banks = banks
            self.levels = levels
            stateLock.unlock()
        }

        func checkCaptureTriggers(shutterToken: Int, quickSaveToken: Int) {
            stateLock.lock()
            if shutterToken != lastShutterToken {
                lastShutterToken = shutterToken
                pendingManualCaptureMode = .fillForm
            } else if quickSaveToken != lastQuickSaveToken {
                lastQuickSaveToken = quickSaveToken
                pendingManualCaptureMode = .quickSaveInitial
            }
            stateLock.unlock()
        }

        func startSession() {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.isConfigured {
                    self.configureSession()
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }

        func stopSession() {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.setTorchOnQueue(enabled: false)
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }
        }

        func setTorch(enabled: Bool) {
            sessionQueue.async { [weak self] in
                self?.setTorchOnQueue(enabled: enabled)
            }
        }

        private func setTorchOnQueue(enabled: Bool) {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = enabled ? .on : .off
                device.unlockForConfiguration()
            } catch {}
        }

        private func configureSession() {
            session.beginConfiguration()
            session.sessionPreset = .hd1920x1080
            defer {
                session.commitConfiguration()
                isConfigured = true
            }
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  session.canAddInput(input) else { return }
            session.addInput(input)

            if camera.isFocusModeSupported(.continuousAutoFocus) {
                try? camera.lockForConfiguration()
                camera.focusMode = .continuousAutoFocus
                if camera.isAutoFocusRangeRestrictionSupported {
                    camera.autoFocusRangeRestriction = .near
                }
                camera.unlockForConfiguration()
            }

            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
        }

        nonisolated func captureOutput(
            _ output: AVCaptureOutput,
            didOutput sampleBuffer: CMSampleBuffer,
            from connection: AVCaptureConnection
        ) {
            let now = CACurrentMediaTime()
            stateLock.lock()
            let manualMode = pendingManualCaptureMode
            if manualMode != nil {
                pendingManualCaptureMode = nil
            }
            let shouldSkip = (manualMode == nil) && (didEmitConsensus || isAnalyzingFrame || (now - lastFrameAnalyzedAt < 0.26))
            if shouldSkip {
                stateLock.unlock()
                return
            }
            isAnalyzingFrame = true
            lastFrameAnalyzedAt = now
            let currentCountries = countries
            let currentBanks = banks
            let currentLevels = levels
            stateLock.unlock()

            defer {
                stateLock.lock()
                isAnalyzingFrame = false
                stateLock.unlock()
            }

            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(.right)
            let context = CIContext(options: [.useSoftwareRenderer: false])
            guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return }

            let outcome = CardImageTextScanner.recognize(
                input: ScanInputImage(cgImage: cgImage, orientation: .up, cropToGuideROI: true),
                countries: currentCountries,
                banks: currentBanks,
                levels: currentLevels
            )

            if let manualMode {
                let mergedOutcome = mergeWithAccumulatedVotes(outcome)
                let quickSave = (manualMode == .quickSaveInitial)
                let callback = onManualCaptureFinished
                Task { @MainActor in
                    callback(mergedOutcome, quickSave)
                }
                return
            }

            let liveCallback = onLiveCandidate
            let liveResult = outcome.result
            Task { @MainActor in
                liveCallback(liveResult)
            }

            // 更新多帧投票共识：Luhn 有效卡号连续 >= 2 帧一致（若同时含有效期，或达到 3 帧一致）即自动锁定
            stateLock.lock()
            if let pan = liveResult.cardNumber, liveResult.isLuhnValid {
                numberVotes[pan, default: 0] += 1
            }
            if let exp = liveResult.expiry {
                expiryVotes[exp, default: 0] += 1
            }
            if let b = liveResult.bank {
                bankVotes[b, default: 0] += 1
            }
            if let c = liveResult.country { latestCountry = c }
            if let cur = liveResult.currency { latestCurrency = cur }
            if let lvl = liveResult.level { latestLevel = lvl }

            let topPAN = numberVotes.max { $0.value < $1.value }
            let topExp = expiryVotes.max { $0.value < $1.value }?.key
            let topBank = bankVotes.max { $0.value < $1.value }?.key

            var lockedOutcome: CardScanOutcome?
            if !didEmitConsensus, let topPAN, (topPAN.value >= 3 || (topPAN.value >= 2 && topExp != nil)) {
                didEmitConsensus = true
                let finalResult = CardScanResult(
                    cardNumber: topPAN.key,
                    expiry: topExp ?? liveResult.expiry,
                    bank: topBank ?? liveResult.bank,
                    country: latestCountry ?? liveResult.country,
                    currency: latestCurrency ?? liveResult.currency,
                    level: latestLevel ?? liveResult.level,
                    isLuhnValid: true
                )
                lockedOutcome = CardScanOutcome(result: finalResult, lowResJPEG: outcome.lowResJPEG)
            }
            stateLock.unlock()

            if let lockedOutcome {
                let lockCallback = onConsensusLocked
                Task { @MainActor in
                    lockCallback(lockedOutcome)
                }
            }
        }

        private func mergeWithAccumulatedVotes(_ current: CardScanOutcome) -> CardScanOutcome {
            stateLock.lock()
            defer { stateLock.unlock() }
            let topPAN = numberVotes.max { $0.value < $1.value }?.key
            let topExp = expiryVotes.max { $0.value < $1.value }?.key
            let topBank = bankVotes.max { $0.value < $1.value }?.key
            let merged = CardScanResult(
                cardNumber: current.result.cardNumber ?? topPAN,
                expiry: current.result.expiry ?? topExp,
                bank: current.result.bank ?? topBank,
                country: current.result.country ?? latestCountry,
                currency: current.result.currency ?? latestCurrency,
                level: current.result.level ?? latestLevel,
                isLuhnValid: current.result.isLuhnValid || (topPAN != nil)
            )
            return CardScanOutcome(result: merged, lowResJPEG: current.lowResJPEG)
        }
    }
}

// MARK: - 高精度离线 Vision 文本识别引擎（方向校正 + 透视矩形裁切 + 空间行聚类 + 字符消歧 + Luhn + BIN/图集匹配）
enum CardImageTextScanner {
    private struct PositionedText {
        let text: String
        let box: CGRect
        let confidence: Float
    }

    private static let binPrefixToBank: [(prefix: String, bank: String, country: String, currency: String)] = [
        ("439225", "招商银行", "中国", "CNY"), ("622588", "招商银行", "中国", "CNY"),
        ("621483", "招商银行", "中国", "CNY"), ("528020", "招商银行", "中国", "CNY"),
        ("370285", "招商银行", "中国", "CNY"), ("622202", "工商银行", "中国", "CNY"),
        ("625930", "工商银行", "中国", "CNY"), ("622700", "建设银行", "中国", "CNY"),
        ("625965", "建设银行", "中国", "CNY"), ("621661", "中国银行", "中国", "CNY"),
        ("625908", "中国银行", "中国", "CNY"), ("622848", "农业银行", "中国", "CNY"),
        ("625996", "农业银行", "中国", "CNY"), ("622260", "交通银行", "中国", "CNY"),
        ("625028", "交通银行", "中国", "CNY"), ("622188", "邮储银行", "中国", "CNY"),
        ("622690", "中信银行", "中国", "CNY"), ("622918", "中信银行", "中国", "CNY"),
        ("622663", "光大银行", "中国", "CNY"), ("622630", "华夏银行", "中国", "CNY"),
        ("622622", "民生银行", "中国", "CNY"), ("622155", "平安银行", "中国", "CNY"),
        ("623058", "平安银行", "中国", "CNY"), ("622909", "兴业银行", "中国", "CNY"),
        ("622521", "浦发银行", "中国", "CNY"), ("625957", "浦发银行", "中国", "CNY"),
        ("622568", "广发银行", "中国", "CNY")
    ]

    private static let hkBanks: Set<String> = [
        "中银香港", "恒生银行", "渣打银行", "东亚银行", "众安银行", "Mox Bank",
        "招商永隆银行", "大新银行", "南洋商业银行", "汇立银行", "理慧银行", "天星银行",
        "蚂蚁银行", "上海商业银行", "创兴银行", "工银亚洲", "建行亚洲", "交银香港",
        "中信银行（国际）", "富邦银行（香港）", "集友银行", "富融银行", "平安壹账通银行"
    ]

    private static let usBanks: Set<String> = [
        "摩根大通银行", "美国银行", "富国银行", "U.S. Bank", "Capital One",
        "PNC Bank", "Truist Bank", "Discover Bank", "Charles Schwab", "SoFi", "Ally Bank", "Chime"
    ]

    nonisolated static func cgOrientation(from uiOrientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch uiOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    nonisolated static func recognize(
        input: ScanInputImage,
        countries: [String],
        banks: [String],
        levels: [String]
    ) -> CardScanOutcome {
        let context = CIContext(options: [.useSoftwareRenderer: false])
        let uprightCI = CIImage(cgImage: input.cgImage).oriented(input.orientation)

        // 1. 先尝试检测物理卡片矩形并做透视展平，或裁剪到 1.586:1 取景引导框
        let fullCG = context.createCGImage(uprightCI, from: uprightCI.extent) ?? input.cgImage
        let cardFocusCG = extractCardFocusedImage(from: uprightCI, context: context, cropToGuideROI: input.cropToGuideROI) ?? fullCG

        // 2. 生成低清扫描存档（<= 720px, JPEG 0.68, <= 256 KB）
        let lowResData = CardImagePolicy.scanLowResJPEG(from: cardFocusCG)

        // 3. 执行多候选空间排布 OCR（主扫聚焦卡面；若信息不足则补充整图）
        var orderedLines = recognizeOrderedLines(cgImage: cardFocusCG)
        var parsed = parseCardFields(from: orderedLines, countries: countries, banks: banks, levels: levels)

        if (parsed.cardNumber == nil || parsed.expiry == nil || parsed.bank == nil) && cardFocusCG !== fullCG {
            let fallbackLines = recognizeOrderedLines(cgImage: fullCG)
            let fallbackParsed = parseCardFields(from: fallbackLines, countries: countries, banks: banks, levels: levels)
            if parsed.cardNumber == nil || (!parsed.isLuhnValid && fallbackParsed.isLuhnValid) {
                parsed.cardNumber = fallbackParsed.cardNumber
                parsed.isLuhnValid = fallbackParsed.isLuhnValid
            }
            if parsed.expiry == nil { parsed.expiry = fallbackParsed.expiry }
            if parsed.bank == nil { parsed.bank = fallbackParsed.bank }
            if parsed.country == nil { parsed.country = fallbackParsed.country }
            if parsed.currency == nil { parsed.currency = fallbackParsed.currency }
            if parsed.level == nil { parsed.level = fallbackParsed.level }
            orderedLines.append(contentsOf: fallbackLines)
        }

        return CardScanOutcome(result: parsed, lowResJPEG: lowResData)
    }

    private nonisolated static func extractCardFocusedImage(
        from uprightCI: CIImage,
        context: CIContext,
        cropToGuideROI: Bool
    ) -> CGImage? {
        let extent = uprightCI.extent
        guard extent.width > 64, extent.height > 64 else { return nil }

        let rectRequest = VNDetectRectanglesRequest()
        rectRequest.minimumAspectRatio = 0.52
        rectRequest.maximumAspectRatio = 0.75
        rectRequest.quadratureTolerance = 24
        rectRequest.minimumSize = 0.25
        rectRequest.minimumConfidence = 0.58
        rectRequest.maximumObservations = 1

        let handler = VNImageRequestHandler(ciImage: uprightCI, orientation: .up, options: [:])
        if (try? handler.perform([rectRequest])) != nil,
           let rectObs = rectRequest.results?.first,
           let filter = CIFilter(name: "CIPerspectiveCorrection") {
            let scalePoint: (CGPoint) -> CIVector = { pt in
                CIVector(x: extent.minX + pt.x * extent.width, y: extent.minY + pt.y * extent.height)
            }
            filter.setValue(uprightCI, forKey: kCIInputImageKey)
            filter.setValue(scalePoint(rectObs.topLeft), forKey: "inputTopLeft")
            filter.setValue(scalePoint(rectObs.topRight), forKey: "inputTopRight")
            filter.setValue(scalePoint(rectObs.bottomLeft), forKey: "inputBottomLeft")
            filter.setValue(scalePoint(rectObs.bottomRight), forKey: "inputBottomRight")
            if let corrected = filter.outputImage,
               corrected.extent.width > 80, corrected.extent.height > 50,
               let cg = context.createCGImage(corrected, from: corrected.extent) {
                return cg
            }
        }

        guard cropToGuideROI else { return nil }
        let roiW = extent.width * 0.90
        let roiH = min(extent.height * 0.88, roiW / 1.586)
        let roiRect = CGRect(
            x: extent.midX - roiW / 2,
            y: extent.midY - roiH / 2,
            width: roiW,
            height: roiH
        ).integral
        let cropped = uprightCI.cropped(to: roiRect)
        return context.createCGImage(cropped, from: cropped.extent)
    }

    private nonisolated static func recognizeOrderedLines(cgImage: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant"]

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        let observations = request.results ?? []
        var primaryItems: [PositionedText] = []
        var alternateLines: [String] = []

        for obs in observations {
            let candidates = obs.topCandidates(3)
            guard let top = candidates.first else { continue }
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                primaryItems.append(PositionedText(text: trimmed, box: obs.boundingBox, confidence: top.confidence))
            }
            for alt in candidates.dropFirst() {
                let altText = alt.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !altText.isEmpty && altText != trimmed {
                    alternateLines.append(altText)
                }
            }
        }

        // 按 Vision 归一化坐标进行 Y 行聚类（自顶向下）+ 行内 X 升序（自左向右），确保分段 4 位凸印卡号顺序拼接
        let sortedByY = primaryItems.sorted { $0.box.midY > $1.box.midY }
        var rows: [[PositionedText]] = []
        for item in sortedByY {
            if let rowIndex = rows.firstIndex(where: { row in
                guard let anchor = row.first else { return false }
                let tolerance = max(anchor.box.height, item.box.height) * 0.58
                return abs(anchor.box.midY - item.box.midY) <= tolerance
            }) {
                rows[rowIndex].append(item)
            } else {
                rows.append([item])
            }
        }

        var lines: [String] = []
        for row in rows {
            let leftToRight = row.sorted { $0.box.minX < $1.box.minX }
            let joinedRow = leftToRight.map(\.text).joined(separator: " ")
            lines.append(joinedRow)
        }
        lines.append(contentsOf: alternateLines)
        return lines
    }

    nonisolated static func parseCardFields(
        from lines: [String],
        countries: [String],
        banks: [String],
        levels: [String]
    ) -> CardScanResult {
        let panMatch = extractBestCardNumber(from: lines)
        let expiry = extractBestExpiry(from: lines)
        var matchedBank = detectBank(from: lines, bankOptions: banks)
        var matchedCountry = firstContainedOption(in: lines, options: countries)
        var inferredCurrency: String?

        if let pan = panMatch?.number {
            for entry in binPrefixToBank where pan.hasPrefix(entry.prefix) {
                if matchedBank == nil { matchedBank = entry.bank }
                if matchedCountry == nil { matchedCountry = entry.country }
                if inferredCurrency == nil { inferredCurrency = entry.currency }
                break
            }
        }

        if let bankName = matchedBank {
            if matchedCountry == nil {
                if hkBanks.contains(bankName) || bankName.contains("香港") {
                    matchedCountry = "香港特别行政区"
                    inferredCurrency = inferredCurrency ?? "HKD"
                } else if bankName.contains("澳门") {
                    matchedCountry = "澳门特别行政区"
                    inferredCurrency = inferredCurrency ?? "MOP"
                } else if bankName.contains("台湾") || ["玉山银行", "台新银行", "国泰世华银行", "中国信托银行"].contains(bankName) {
                    matchedCountry = "台湾"
                    inferredCurrency = inferredCurrency ?? "TWD"
                } else if usBanks.contains(bankName) {
                    matchedCountry = "美国"
                    inferredCurrency = inferredCurrency ?? "USD"
                } else if bankName.contains("银行") {
                    matchedCountry = "中国"
                    if let pan = panMatch?.number, CardBrand.detect(from: pan) == .unionpay {
                        inferredCurrency = inferredCurrency ?? "CNY"
                    }
                }
            }
        }

        let detectedBrand = panMatch.map { CardBrand.detect(from: $0.number) } ?? .unknown
        let matchedLevel = firstContainedOption(in: lines, options: levels)
            ?? inferNormalizedLevel(from: lines, brand: detectedBrand)

        return CardScanResult(
            cardNumber: panMatch?.number,
            expiry: expiry,
            bank: matchedBank,
            country: matchedCountry,
            currency: inferredCurrency,
            level: matchedLevel,
            isLuhnValid: panMatch?.luhn ?? false
        )
    }

    // MARK: - 卡号提取（仅在数字上下文执行凸印字符消歧 + Luhn 验算 + IIN 号段加权）
    private nonisolated static func extractBestCardNumber(from lines: [String]) -> (number: String, luhn: Bool)? {
        struct Candidate {
            let digits: String
            let luhn: Bool
            let score: Int
        }

        var candidates: [Candidate] = []
        var seen = Set<String>()

        let candidateSources = lines + [lines.joined(separator: " ")]
        for source in candidateSources {
            let rawSpans = regexMatches(pattern: "[0-9OoQDqdIl|!ZzSsGbB][0-9OoQDqdIl|!ZzSsGbB\\s\\-]{11,26}[0-9OoQDqdIl|!ZzSsGbB]", in: source)
            for span in rawSpans {
                let compact = span.replacingOccurrences(of: "[\\s\\-]", with: "", options: .regularExpression)
                let realDigitCount = compact.filter(\.isNumber).count
                // 要求至少 70% 本身是数字，防止把纯英文单词误转成数字
                guard compact.count >= 13, compact.count <= 20,
                      Double(realDigitCount) / Double(compact.count) >= 0.70 else { continue }

                let corrected = disambiguateDigitString(compact)
                guard (13...19).contains(corrected.count), seen.insert(corrected).inserted else { continue }
                // 过滤常见客服电话/日期串
                if corrected.hasPrefix("400") || corrected.hasPrefix("800") || corrected.hasPrefix("955") {
                    continue
                }

                var finalDigits = corrected
                var isLuhn = luhnValid(corrected)
                if !isLuhn, let singleFixed = trySingleAmbiguousDigitLuhnRepair(corrected) {
                    finalDigits = singleFixed
                    isLuhn = true
                }

                let brand = CardBrand.detect(from: finalDigits)
                var score = 0
                if isLuhn { score += 120 }
                if brand != .unknown { score += 45 }
                if [15, 16, 19].contains(finalDigits.count) { score += 20 }
                score += realDigitCount
                candidates.append(Candidate(digits: finalDigits, luhn: isLuhn, score: score))
            }
        }

        guard let best = candidates.max(by: { $0.score < $1.score }) else { return nil }
        return (best.digits, best.luhn)
    }

    private nonisolated static func disambiguateDigitString(_ raw: String) -> String {
        let map: [Character: Character] = [
            "O": "0", "o": "0", "Q": "0", "D": "0", "d": "0",
            "I": "1", "l": "1", "|": "1", "!": "1",
            "Z": "2", "z": "2",
            "S": "5", "s": "5",
            "G": "6", "b": "6",
            "B": "8"
        ]
        var out = ""
        out.reserveCapacity(raw.count)
        for ch in raw {
            if ch.isNumber {
                out.append(ch)
            } else if let mapped = map[ch] {
                out.append(mapped)
            }
        }
        return out
    }

    private nonisolated static func trySingleAmbiguousDigitLuhnRepair(_ digits: String) -> String? {
        let swaps: [Character: [Character]] = [
            "0": ["8", "6"],
            "8": ["0", "6", "3"],
            "6": ["5", "8", "0"],
            "5": ["6"],
            "1": ["7"],
            "7": ["1"]
        ]
        let chars = Array(digits)
        for idx in chars.indices {
            guard let replacements = swaps[chars[idx]] else { continue }
            for rep in replacements {
                var copy = chars
                copy[idx] = rep
                let candidate = String(copy)
                if luhnValid(candidate) && CardBrand.detect(from: candidate) != .unknown {
                    return candidate
                }
            }
        }
        return nil
    }

    // MARK: - 有效期提取（区分 VALID THRU / EXP 与 VALID FROM，支持空格与凸印斜杠误读 1）
    private nonisolated static func extractBestExpiry(from lines: [String]) -> String? {
        struct ExpiryCandidate {
            let formatted: String
            let monthIndex: Int
            let score: Int
        }

        var found: [ExpiryCandidate] = []
        for line in lines {
            let upper = line.uppercased()
            let hasThruHint = upper.contains("THRU") || upper.contains("EXP") || upper.contains("GOOD") || upper.contains("UNTIL") || upper.contains("有效")
            let hasFromHint = (upper.contains("FROM") || upper.contains("SINCE")) && !hasThruHint

            // 标准 MM/YY, MM / YY, MM-YY, MM/YYYY
            let slashMatches = regexMatchesWithRange(pattern: "(?<!\\d)(0?[1-9]|1[0-2])\\s*[/\\-\\.]\\s*(20\\d{2}|\\d{2})(?!\\d)", in: upper)
            for (index, item) in slashMatches.enumerated() {
                let parts = item.text.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
                guard parts.count == 2,
                      let month = Int(parts[0]), (1...12).contains(month),
                      let rawYear = Int(parts[1]) else { continue }
                let year = parts[1].count == 2 ? (2000 + rawYear) : rawYear
                guard (2020...2048).contains(year) else { continue }

                let prefixStart = upper.index(item.range.lowerBound, offsetBy: -min(16, upper.distance(from: upper.startIndex, to: item.range.lowerBound)))
                let localPrefix = String(upper[prefixStart..<item.range.lowerBound])
                var score = year * 12 + month
                if localPrefix.contains("THRU") || localPrefix.contains("EXP") || localPrefix.contains("GOOD") {
                    score += 50_000
                } else if localPrefix.contains("FROM") || localPrefix.contains("SINCE") {
                    score -= 50_000
                } else if hasThruHint {
                    // 同一行出现 VALID FROM 08/24 VALID THRU 08/29 时，较晚且靠后的日期得分更高
                    score += 20_000 + index * 500
                } else if hasFromHint && slashMatches.count == 1 {
                    score -= 40_000
                }

                found.append(ExpiryCandidate(
                    formatted: String(format: "%02d/%02d", month, year % 100),
                    monthIndex: year * 12 + month,
                    score: score
                ))
            }

            // 凸印卡面斜杠 `/` 误识为 `1`（如 `08129` -> `08/29`）
            if hasThruHint && slashMatches.isEmpty {
                let fiveDigitMatches = regexMatches(pattern: "(?<!\\d)(0[1-9]|1[0-2])1(2[4-9]|3[0-9]|4[0-5])(?!\\d)", in: upper)
                for m in fiveDigitMatches {
                    let month = Int(m.prefix(2)) ?? 0
                    let yy = Int(m.suffix(2)) ?? 0
                    if (1...12).contains(month) {
                        found.append(ExpiryCandidate(
                            formatted: String(format: "%02d/%02d", month, yy),
                            monthIndex: (2000 + yy) * 12 + month,
                            score: 35_000 + (2000 + yy) * 12 + month
                        ))
                    }
                }
            }
        }

        return found.filter { $0.score > 0 }.max(by: { $0.score < $1.score })?.formatted
    }

    // MARK: - 银行与卡级别离线匹配（复用 WalletLogoCatalog 461 家发卡行图集别名）
    private nonisolated static func detectBank(from lines: [String], bankOptions: [String]) -> String? {
        for line in lines {
            if let logoMatch = WalletLogoCatalog.shared.match(name: line) {
                return logoMatch.name
            }
        }
        let haystack = lines.joined(separator: " ")
        let sortedOptions = bankOptions.sorted { $0.count > $1.count }
        if let direct = sortedOptions.first(where: { haystack.localizedCaseInsensitiveContains($0) }) {
            return direct
        }
        return nil
    }

    private nonisolated static func firstContainedOption(in lines: [String], options: [String]) -> String? {
        let haystack = lines.joined(separator: " ")
        return options.sorted { $0.count > $1.count }.first { option in
            haystack.localizedCaseInsensitiveContains(option)
        }
    }

    private nonisolated static func inferNormalizedLevel(from lines: [String], brand: CardBrand) -> String? {
        let haystack = lines.joined(separator: " ").lowercased()
        let resolvedBrand: String? = {
            switch brand {
            case .visa: return "Visa"
            case .mastercard: return "万事达"
            case .unionpay: return "银联"
            case .jcb: return "JCB"
            case .amex: return "美国运通"
            default:
                if haystack.contains("visa") { return "Visa" }
                if haystack.contains("mastercard") || haystack.contains("master card") || haystack.contains("万事达") { return "万事达" }
                if haystack.contains("unionpay") || haystack.contains("银联") { return "银联" }
                if haystack.contains("jcb") { return "JCB" }
                if haystack.contains("american express") || haystack.contains("amex") || haystack.contains("运通") { return "美国运通" }
                return nil
            }
        }()

        guard let groupName = resolvedBrand else { return nil }
        if groupName == "Visa" {
            if haystack.contains("infinite") || haystack.contains("无限") { return "Visa-无限卡" }
            if haystack.contains("signature") || haystack.contains("御玺") { return "Visa-御玺卡" }
        }
        if groupName == "万事达" {
            if haystack.contains("world elite") || haystack.contains("世界之极") { return "万事达-世界之极卡" }
            if haystack.contains("world") || haystack.contains("世界") { return "万事达-世界卡" }
            if haystack.contains("titanium") || haystack.contains("钛金") { return "万事达-钛金卡" }
        }
        if groupName == "银联" {
            if haystack.contains("diamond") || haystack.contains("钻石") { return "银联-钻石卡" }
        }
        if groupName == "美国运通" {
            if haystack.contains("centurion") || haystack.contains("黑金") || haystack.contains("百夫长黑") { return "美国运通-黑金卡" }
            if haystack.contains("platinum") || haystack.contains("白金") { return "美国运通-白金卡" }
            if haystack.contains("gold") || haystack.contains("金") { return "美国运通-金卡" }
            return "美国运通-绿卡"
        }
        if haystack.contains("platinum") || haystack.contains("白金") { return "\(groupName)-白金卡" }
        if haystack.contains("gold") || haystack.contains("金卡") { return "\(groupName)-金卡" }
        return "\(groupName)-普卡"
    }

    private nonisolated static func regexMatches(pattern: String, in text: String) -> [String] {
        regexMatchesWithRange(pattern: pattern, in: text).map(\.text)
    }

    private nonisolated static func regexMatchesWithRange(pattern: String, in text: String) -> [(text: String, range: Range<String.Index>)] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: text) else { return nil }
            return (String(text[matchRange]), matchRange)
        }
    }

    nonisolated static func luhnValid(_ number: String) -> Bool {
        let digits = number.compactMap { $0.wholeNumberValue }
        guard digits.count == number.count, digits.count >= 13 else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { partial, item in
            let (offset, digit) = item
            if offset.isMultiple(of: 2) {
                return partial + digit
            }
            let doubled = digit * 2
            return partial + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum.isMultiple(of: 10)
    }
}

private struct CardLevelGroup {
    let brand: String
    let levels: [String]

    static let all = [
        CardLevelGroup(brand: "银联", levels: ["普卡", "金卡", "白金卡", "钻石卡", "黑钻卡"]),
        CardLevelGroup(brand: "Visa", levels: ["普卡", "金卡", "白金卡", "御玺卡", "无限卡"]),
        CardLevelGroup(brand: "万事达", levels: ["普卡", "金卡", "白金卡", "钛金卡", "世界卡", "世界之极卡"]),
        CardLevelGroup(brand: "JCB", levels: ["普卡", "金卡", "白金卡", "御尊卡"]),
        CardLevelGroup(brand: "美国运通", levels: ["绿卡", "金卡", "白金卡", "黑金卡"])
    ]

    static let allValues = all.flatMap { group in
        group.levels.map { "\(group.brand)-\($0)" }
    }

    static func normalize(_ value: String) -> String {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        if allValues.contains(cleaned) { return cleaned }
        if cleaned.hasPrefix("MasterCard-") || cleaned.hasPrefix("Mastercard-") {
            return cleaned.replacingOccurrences(
                of: "^Master[Cc]ard-",
                with: "万事达-",
                options: .regularExpression
            )
        }
        if cleaned.hasPrefix("VISA-") {
            return cleaned.replacingOccurrences(of: "^VISA-", with: "Visa-", options: .regularExpression)
        }
        let legacyAmericanExpressLevels = [
            "AE-经典-绿卡": "美国运通-绿卡",
            "AE-经典-金卡": "美国运通-金卡",
            "AE-经典-新贵白金卡": "美国运通-白金卡",
            "AE-经典-百夫长白金卡": "美国运通-白金卡",
            "AE-经典-百夫长黑金卡": "美国运通-黑金卡"
        ]
        return legacyAmericanExpressLevels[cleaned] ?? cleaned
    }

    static func selection(for value: String) -> (brand: String, level: String)? {
        let normalized = normalize(value)
        for group in all {
            let prefix = "\(group.brand)-"
            guard normalized.hasPrefix(prefix) else { continue }
            let level = String(normalized.dropFirst(prefix.count))
            if group.levels.contains(level) {
                return (group.brand, level)
            }
        }
        return nil
    }
}

private struct CardLevelPickerField: View {
    @Binding var level: String

    private var selection: (brand: String, level: String)? {
        CardLevelGroup.selection(for: level)
    }

    private var selectedGroup: CardLevelGroup? {
        CardLevelGroup.all.first { $0.brand == selection?.brand }
    }

    private var brandBinding: Binding<String> {
        Binding(
            get: { selection?.brand ?? "" },
            set: { brand in
                guard let group = CardLevelGroup.all.first(where: { $0.brand == brand }) else {
                    level = ""
                    return
                }
                let selectedLevel = selection?.level
                let nextLevel = selectedLevel.flatMap { group.levels.contains($0) ? $0 : nil }
                    ?? group.levels.first
                    ?? ""
                level = nextLevel.isEmpty ? "" : "\(brand)-\(nextLevel)"
            }
        )
    }

    private var levelBinding: Binding<String> {
        Binding(
            get: { selection?.level ?? "" },
            set: { selectedLevel in
                guard let brand = selection?.brand, !selectedLevel.isEmpty else { return }
                level = "\(brand)-\(selectedLevel)"
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("卡级别", systemImage: "crown.fill")
                Spacer()
                Picker("卡组织", selection: brandBinding) {
                    Text("卡组织").tag("")
                    ForEach(CardLevelGroup.all, id: \.brand) { group in
                        Text(group.brand).tag(group.brand)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Picker("等级", selection: levelBinding) {
                    Text("等级").tag("")
                    ForEach(selectedGroup?.levels ?? [], id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(selectedGroup == nil)
            }

            HStack {
                Spacer()
                Text(level.isEmpty ? "预览：—" : "预览：\(level)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// 下拉输入匹配与新建规则（与 Web 端 el-select filterable allow-create 对齐，供组件与回归测试共用）
enum WalletEditableOptionLogic {
    static func normalizedInput(_ text: String, uppercase: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return uppercase ? trimmed.uppercased() : trimmed
    }

    static func filteredOptions(
        input: String,
        options: [String],
        isFiltering: Bool,
        uppercase: Bool = false,
        displayLabel: (String) -> String = { $0 }
    ) -> [String] {
        let normalized = normalizedInput(input, uppercase: uppercase)
        guard isFiltering, !normalized.isEmpty else { return options }
        return options.filter { option in
            option.localizedCaseInsensitiveContains(normalized) ||
                displayLabel(option).localizedCaseInsensitiveContains(normalized)
        }
    }

    static func canCreateCustom(
        input: String,
        options: [String],
        isFiltering: Bool,
        uppercase: Bool = false
    ) -> Bool {
        let normalized = normalizedInput(input, uppercase: uppercase)
        return isFiltering &&
            !normalized.isEmpty &&
            !options.contains { $0.caseInsensitiveCompare(normalized) == .orderedSame }
    }

    static func committedValue(
        input: String,
        options: [String],
        isFiltering: Bool,
        uppercase: Bool = false,
        displayLabel: (String) -> String = { $0 }
    ) -> String? {
        let normalized = normalizedInput(input, uppercase: uppercase)
        if canCreateCustom(input: input, options: options, isFiltering: isFiltering, uppercase: uppercase) {
            return normalized
        }
        let matches = filteredOptions(
            input: input,
            options: options,
            isFiltering: isFiltering,
            uppercase: uppercase,
            displayLabel: displayLabel
        )
        return matches.first.map { normalizedInput($0, uppercase: uppercase) }
    }
}

/// 一体化可搜索选项输入框：点击聚焦即展示全部选项，输入实时匹配，无匹配直接新建（对齐 Web 端逻辑）
private struct EditableOptionField: View {
    let title: String
    let systemImage: String
    let placeholder: String
    @Binding var text: String
    let options: [String]
    var uppercase = false
    var allowClearing = false
    var showBankLogo = false
    var countryHint = ""
    var displayLabel: (String) -> String = { $0 }

    @State private var isExpanded = false
    @State private var isFiltering = false
    @State private var isSelectingOption = false
    @FocusState private var isFocused: Bool

    private var normalizedInput: String {
        WalletEditableOptionLogic.normalizedInput(text, uppercase: uppercase)
    }

    private var filteredOptions: [String] {
        WalletEditableOptionLogic.filteredOptions(
            input: text,
            options: options,
            isFiltering: isFiltering,
            uppercase: uppercase,
            displayLabel: displayLabel
        )
    }

    private var canCreateCustom: Bool {
        WalletEditableOptionLogic.canCreateCustom(
            input: text,
            options: options,
            isFiltering: isFiltering,
            uppercase: uppercase
        )
    }

    private func selectValue(_ value: String) {
        isSelectingOption = true
        text = WalletEditableOptionLogic.normalizedInput(value, uppercase: uppercase)
        isFiltering = false
        isExpanded = false
        isFocused = false
        DispatchQueue.main.async {
            isSelectingOption = false
        }
    }

    private func commitFirstOrCustom() {
        if let value = WalletEditableOptionLogic.committedValue(
            input: text,
            options: options,
            isFiltering: isFiltering,
            uppercase: uppercase,
            displayLabel: displayLabel
        ) {
            selectValue(value)
        } else {
            isExpanded = false
            isFocused = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(title, systemImage: systemImage)
                if showBankLogo && !normalizedInput.isEmpty {
                    WalletBankLogo(bank: text, country: countryHint, width: 18, height: 18)
                        .accessibilityHidden(true)
                }
                TextField(placeholder, text: Binding(
                    get: { text },
                    set: { newValue in
                        let formatted = uppercase ? newValue.uppercased() : newValue
                        guard formatted != text else { return }
                        text = formatted
                        if !isSelectingOption {
                            isFiltering = !formatted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            if isFocused {
                                isExpanded = true
                            }
                        }
                    }
                ))
                .focused($isFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(uppercase ? .characters : .never)
                .multilineTextAlignment(.trailing)
                .submitLabel(.done)
                .onSubmit {
                    if isExpanded {
                        commitFirstOrCustom()
                    }
                }

                if allowClearing && !text.isEmpty && (isFocused || isExpanded) {
                    Button {
                        isSelectingOption = true
                        text = ""
                        isFiltering = false
                        isFocused = true
                        isExpanded = true
                        DispatchQueue.main.async { isSelectingOption = false }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isExpanded {
                            isExpanded = false
                            isFiltering = false
                        } else {
                            isFiltering = false
                            isExpanded = true
                            isFocused = true
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isExpanded ? Color.blue : .secondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "收起选项" : "展开选项")
            }
            .onChange(of: isFocused) { _, focused in
                withAnimation(.easeInOut(duration: 0.18)) {
                    if focused {
                        isFiltering = false
                        isExpanded = true
                    } else {
                        isExpanded = false
                        isFiltering = false
                    }
                }
            }

            if isExpanded {
                let rowCount = filteredOptions.count + (canCreateCustom ? 1 : 0)
                let panelHeight = min(CGFloat(max(rowCount, 1)) * 40 + 8, 220)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if canCreateCustom {
                            Button {
                                selectValue(normalizedInput)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(Color.blue)
                                    Text("新建并使用“\(normalizedInput)”")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.blue)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(filteredOptions, id: \.self) { option in
                            let isSelected = normalizedInput.caseInsensitiveCompare(option) == .orderedSame
                            Button {
                                selectValue(option)
                            } label: {
                                HStack(spacing: 8) {
                                    if showBankLogo {
                                        WalletBankLogo(bank: option, country: countryHint, width: 20, height: 20)
                                            .accessibilityHidden(true)
                                    }
                                    Text(displayLabel(option))
                                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? Color.blue : .primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.blue)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(isSelected ? Color.blue.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                }
                .frame(height: panelHeight)
                .background(Color(.tertiarySystemFill).opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
