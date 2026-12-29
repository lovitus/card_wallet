import Foundation

/// Contract v1 & v1.1: currency-separated credit pools, Gregorian civil-day calculations, and deterministic UTF-16 sorting.
public enum WalletCardRules {
    public struct CreditPool: Hashable, Sendable {
        public let country: String
        public let bank: String
        public let currency: String
    }

    private static let mmyySlashRegex = try! NSRegularExpression(pattern: "^(\\d{1,2})\\s*/\\s*(\\d{2}|\\d{4})$")
    private static let isoExpiryRegex = try! NSRegularExpression(pattern: "^(\\d{4})-(\\d{1,2})(?:-\\d{1,2})?$")
    private static let formatterLock = NSLock()
    private nonisolated(unsafe) static let decimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    public static func currency(_ card: SharedCard) -> String {
        (card.type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public static func currencySymbol(for currencyCode: String?) -> String {
        let normalized = (currencyCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty, normalized != "未设置" else { return "" }
        switch normalized {
        case "CNY", "CNH": return "¥"
        case "USD": return "$"
        case "HKD": return "HK$"
        case "EUR": return "€"
        case "JPY": return "JP¥"
        case "GBP": return "£"
        default: return "\(normalized) "
        }
    }

    public static func formatAmount(_ amount: Double, currency currencyCode: String? = nil) -> String {
        let fallback = (amount.isFinite && amount >= Double(Int64.min) && amount < Double(Int64.max))
            ? "\(Int64(amount))"
            : String(format: "%.0f", amount)
        formatterLock.lock()
        let amountString = decimalFormatter.string(from: NSNumber(value: amount)) ?? fallback
        formatterLock.unlock()
        return "\(currencySymbol(for: currencyCode))\(amountString)"
    }

    public static func normalizedDigits(_ cardNumber: String) -> String {
        cardNumber.filter { $0 >= "0" && $0 <= "9" }
    }

    public static func duplicateCards(
        for cardNumber: String,
        excludingCardID: String? = nil,
        in cards: [SharedCard]
    ) -> [SharedCard] {
        let digits = normalizedDigits(cardNumber)
        guard digits.count >= 8 else { return [] }
        return cards.filter { item in
            item.id != excludingCardID && normalizedDigits(item.cardNumber) == digits
        }
    }

    public static func pool(_ card: SharedCard) -> CreditPool {
        CreditPool(country: card.country.trimmingCharacters(in: .whitespacesAndNewlines),
                   bank: BankNameNormalizer.normalizedKey(card.bank), currency: currency(card))
    }

    private static func cents(_ value: Double?) -> Decimal {
        guard let value, value.isFinite, value >= 0 else { return 0 }
        var amount = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")) ?? 0
        amount *= 100
        var result = Decimal()
        NSDecimalRound(&result, &amount, 0, .plain)
        return result
    }

    public static func creditLimits(_ cards: [SharedCard]) -> [String: Double] {
        var shared: [CreditPool: Decimal] = [:]
        var totals: [String: Decimal] = [:]
        for card in cards where card.cardCategory != "debit" {
            let key = pool(card), amount = cents(card.limit)
            if card.isSharedLimit && !key.bank.isEmpty {
                shared[key] = max(shared[key] ?? 0, amount)
            } else {
                totals[key.currency, default: 0] += amount
            }
        }
        for (key, amount) in shared { totals[key.currency, default: 0] += amount }
        return totals.mapValues { NSDecimalNumber(decimal: $0 / 100).doubleValue }
    }

    /// Remaining interest-free days for a purchase today; invalid/debit cards return -1.
    public static func interestFreeDays(_ card: SharedCard, today: Date = Date(), timeZone: TimeZone = .current) -> Int {
        guard card.cardCategory != "debit",
              let bill = Int((card.accountBillDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
              let due = Int((card.dueDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...31).contains(bill), (1...31).contains(due) else { return -1 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let day = cal.startOfDay(for: today)
        guard let month = cal.date(from: cal.dateComponents([.year, .month], from: day)),
              let range = cal.range(of: .day, in: .month, for: month) else { return -1 }
        let actualBill = min(bill, range.count), spend = cal.component(.day, from: day)
        let next = card.billingDaySpendingToNextBill ? spend >= actualBill : spend > actualBill
        guard let billMonth = cal.date(byAdding: .month, value: next ? 1 : 0, to: month),
              let dueMonth = cal.date(byAdding: .month, value: due <= bill ? 1 : 0, to: billMonth),
              let dueRange = cal.range(of: .day, in: .month, for: dueMonth),
              let target = cal.date(byAdding: .day, value: min(due, dueRange.count) - 1, to: dueMonth) else { return -1 }
        return max(0, cal.dateComponents([.day], from: day, to: target).day ?? 0)
    }

    public static func settingAnnualStatus(_ status: String, for card: SharedCard, now: Date = Date()) -> SharedCard {
        guard card.cardCategory != "debit" else { return card }
        if status == "1", card.isQualified == "1", DateCalculator.annualFeeDetection(for: card, now: now) == nil { return card }
        var result = card
        result.isQualified = status
        if status == "1" { result.nextAnnualFeeCollectionTime = DateCalculator.timestampByAddingOneYear(card.nextAnnualFeeCollectionTime) }
        if status == "3" { result.nextAnnualFeeCollectionTime = nil }
        result.lastModifyTime = now.timeIntervalSince1970 * 1000
        return result
    }

    /// Display fields only: never index CVV, image data, passwords or sync credentials.
    public static func searchText(_ card: SharedCard) -> String {
        let category = card.cardCategory == "debit" ? "储蓄卡 儲蓄卡 debit" : "信用卡 credit"
        var fields: [String] = [card.bank, card.cardNumber, card.country, category]
        fields.append(card.alias ?? "")
        fields.append(card.level ?? "")
        fields.append(card.type ?? "")
        fields.append(card.equity ?? "")
        fields.append(card.remark ?? "")
        fields.append(String(card.limit ?? 0))
        if card.isInitialScan {
            fields.append("初始扫描 initial scan 初始掃描")
        }
        let brand = CardBrand.detect(from: card.cardNumber, level: card.level)
        fields.append(brand.displayName)
        fields.append(brand.searchKeywords)
        return fields.joined(separator: "\n").lowercased()
    }

    public static func matches(_ card: SharedCard, query: String, index: String? = nil) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.isEmpty { return true }
        let compact = text.replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
        guard !compact.isEmpty else { return false }
        let isNumber = compact.unicodeScalars.allSatisfy { (48...57).contains($0.value) }
        let number = card.cardNumber.replacingOccurrences(of: "[\\s-]", with: "", options: .regularExpression)
        return (index ?? searchText(card)).contains(text) || (isNumber && number.contains(compact))
    }

    public static func effectiveAnnualFee(_ card: SharedCard) -> Double {
        if card.cardCategory == "debit" || card.isQualified == "3" { return 0.0 }
        guard let fee = card.annualFee, fee.isFinite, fee > 0 else { return 0.0 }
        return fee
    }

    public static func addedTimestamp(_ card: SharedCard) -> Double {
        if let created = card.createdAt, created.isFinite, created > 0 {
            return created
        }
        return card.lastModifyTime
    }

    /// Parses `MM/YY`, `MM/YYYY`, or `YYYY-MM[-DD]` into `year * 12 + month` (`1...12` month), returning `nil` if invalid.
    public static func expiryMonthIndex(_ valid: String?) -> Int? {
        guard let raw = valid?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        if let match = mmyySlashRegex.firstMatch(in: raw, range: range),
           let mRange = Range(match.range(at: 1), in: raw),
           let yRange = Range(match.range(at: 2), in: raw),
           let month = Int(raw[mRange]),
           let rawYear = Int(raw[yRange]),
           (1...12).contains(month) {
            let yearText = raw[yRange]
            let year = yearText.count == 2 ? (2000 + rawYear) : rawYear
            return year * 12 + month
        }
        if let match = isoExpiryRegex.firstMatch(in: raw, range: range),
           let yRange = Range(match.range(at: 1), in: raw),
           let mRange = Range(match.range(at: 2), in: raw),
           let year = Int(raw[yRange]),
           let month = Int(raw[mRange]),
           (1...12).contains(month) {
            return year * 12 + month
        }
        return nil
    }

    @inline(__always)
    public static func utf16Compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        var lIter = lhs.utf16.makeIterator()
        var rIter = rhs.utf16.makeIterator()
        while true {
            switch (lIter.next(), rIter.next()) {
            case let (l?, r?):
                if l != r { return l < r ? .orderedAscending : .orderedDescending }
            case (nil, _?):
                return .orderedAscending
            case (_?, nil):
                return .orderedDescending
            case (nil, nil):
                return .orderedSame
            }
        }
    }

    private static func compareTrimmedIdentity(_ a: SharedCard, _ b: SharedCard) -> ComparisonResult {
        let fields: [(String, String)] = [
            (a.country.trimmingCharacters(in: .whitespacesAndNewlines), b.country.trimmingCharacters(in: .whitespacesAndNewlines)),
            (a.bank.trimmingCharacters(in: .whitespacesAndNewlines), b.bank.trimmingCharacters(in: .whitespacesAndNewlines)),
            ((a.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines), (b.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        for (left, right) in fields {
            let cmp = utf16Compare(left, right)
            if cmp != .orderedSame { return cmp }
        }
        return utf16Compare(a.id, b.id)
    }

    public static func sorted(_ cards: [SharedCard], key: String, today: Date = Date(), timeZone: TimeZone = .current) -> [SharedCard] {
        let needsDays = key.hasPrefix("interest-")
        let needsExpiry = key.hasPrefix("expiry-")
        let rows = cards.map { card in
            (
                card: card,
                days: needsDays ? interestFreeDays(card, today: today, timeZone: timeZone) : 0,
                expiry: needsExpiry ? expiryMonthIndex(card.valid) : nil
            )
        }
        return rows.sorted { a, b in
            switch key {
            case "manual":
                if let lo = a.card.sortOrder, let ro = b.card.sortOrder {
                    if lo != ro { return lo < ro }
                } else if a.card.sortOrder != nil {
                    return true
                } else if b.card.sortOrder != nil {
                    return false
                }
                return compareTrimmedIdentity(a.card, b.card) == .orderedAscending

            case "addedTime", "added-asc":
                let left = addedTimestamp(a.card)
                let right = addedTimestamp(b.card)
                if left != right { return key == "added-asc" ? left < right : left > right }

            case "country-asc":
                let lc = a.card.country.trimmingCharacters(in: .whitespacesAndNewlines)
                let rc = b.card.country.trimmingCharacters(in: .whitespacesAndNewlines)
                if lc.isEmpty != rc.isEmpty { return !lc.isEmpty }
                let countryCmp = utf16Compare(lc, rc)
                if countryCmp != .orderedSame { return countryCmp == .orderedAscending }
                let bankCmp = utf16Compare(
                    a.card.bank.trimmingCharacters(in: .whitespacesAndNewlines),
                    b.card.bank.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if bankCmp != .orderedSame { return bankCmp == .orderedAscending }
                let aliasCmp = utf16Compare(
                    (a.card.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    (b.card.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if aliasCmp != .orderedSame { return aliasCmp == .orderedAscending }

            case "fee-desc", "fee-asc":
                let left = effectiveAnnualFee(a.card)
                let right = effectiveAnnualFee(b.card)
                if left != right { return key == "fee-asc" ? left < right : left > right }

            case "expiry-asc", "expiry-desc":
                switch (a.expiry, b.expiry) {
                case let (l?, r?):
                    if l != r { return key == "expiry-asc" ? l < r : l > r }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }

            case "limit-asc", "limit-desc":
                let leftVal = (a.card.limit?.isFinite == true) ? a.card.limit! : 0
                let rightVal = (b.card.limit?.isFinite == true) ? b.card.limit! : 0
                let left = a.card.cardCategory == "debit" ? 0 : max(0, leftVal)
                let right = b.card.cardCategory == "debit" ? 0 : max(0, rightVal)
                if left != right { return key == "limit-asc" ? left < right : left > right }

            case "interest-asc", "interest-desc":
                if a.days < 0 && b.days >= 0 { return false }
                if a.days >= 0 && b.days < 0 { return true }
                if a.days != b.days { return key == "interest-asc" ? a.days < b.days : a.days > b.days }

            case "modifyTime":
                if a.card.lastModifyTime != b.card.lastModifyTime { return a.card.lastModifyTime > b.card.lastModifyTime }

            default:
                return compareTrimmedIdentity(a.card, b.card) == .orderedAscending
            }
            return utf16Compare(a.card.id, b.card.id) == .orderedAscending
        }.map { $0.card }
    }
}
