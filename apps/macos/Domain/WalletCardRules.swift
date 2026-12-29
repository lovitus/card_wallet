import Foundation

/// Contract v1: currency-separated credit pools and Gregorian civil-day calculations.
public enum WalletCardRules {
    public struct CreditPool: Hashable, Sendable {
        public let country: String
        public let bank: String
        public let currency: String
    }

    public static func currency(_ card: SharedCard) -> String {
        (card.type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public static func normalizedDigits(_ cardNumber: String) -> String {
        String(cardNumber.filter { $0 >= "0" && $0 <= "9" })
    }

    public static func hasCompleteRequiredFields(_ card: SharedCard) -> Bool {
        !card.country.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !card.bank.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (13...19).contains(normalizedDigits(card.cardNumber).count)
            && expiryMonthIndex(card.valid) != nil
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
        let brand = CardBrand.detect(from: card.cardNumber, level: card.level)
        fields.append(brand.displayName)
        fields.append(brand.searchKeywords)
        if card.isInitialScan {
            fields.append("初始扫描 初始掃描 initial scan")
        }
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

    private static let slashExpiryRegex = try! NSRegularExpression(pattern: #"^(\d{1,2})\s*/\s*(\d{2}|\d{4})$"#)
    private static let isoExpiryRegex = try! NSRegularExpression(pattern: #"^(\d{4})-(\d{1,2})(?:-\d{1,2})?$"#)

    public static func expiryMonthIndex(_ valid: String?) -> Int? {
        guard let trimmed = valid?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if let match = slashExpiryRegex.firstMatch(in: trimmed, range: nsRange),
           let monthRange = Range(match.range(at: 1), in: trimmed),
           let yearRange = Range(match.range(at: 2), in: trimmed),
           let month = Int(trimmed[monthRange]),
           let rawYear = Int(trimmed[yearRange]),
           (1...12).contains(month) {
            let yearText = trimmed[yearRange]
            let year = yearText.count == 2 ? (2000 + rawYear) : rawYear
            return year * 12 + month
        }
        if let match = isoExpiryRegex.firstMatch(in: trimmed, range: nsRange),
           let yearRange = Range(match.range(at: 1), in: trimmed),
           let monthRange = Range(match.range(at: 2), in: trimmed),
           let year = Int(trimmed[yearRange]),
           let month = Int(trimmed[monthRange]),
           (1...12).contains(month) {
            return year * 12 + month
        }
        return nil
    }

    public static func effectiveAnnualFee(_ card: SharedCard) -> Double {
        if card.cardCategory == "debit" || card.isQualified == "3" { return 0.0 }
        if let fee = card.annualFee, fee.isFinite, fee > 0 { return fee }
        return 0.0
    }

    public static func addedTimestamp(_ card: SharedCard) -> Double {
        if let created = card.createdAt, created.isFinite, created > 0 {
            return created
        }
        return card.lastModifyTime
    }

    private static func compareUTF16(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if lhs.utf16.elementsEqual(rhs.utf16) { return .orderedSame }
        return lhs.utf16.lexicographicallyPrecedes(rhs.utf16) ? .orderedAscending : .orderedDescending
    }

    private static func compareTrimmedLexical(_ lhs: SharedCard, _ rhs: SharedCard) -> ComparisonResult {
        let pairs: [(String, String)] = [
            (lhs.country.trimmingCharacters(in: .whitespacesAndNewlines), rhs.country.trimmingCharacters(in: .whitespacesAndNewlines)),
            (lhs.bank.trimmingCharacters(in: .whitespacesAndNewlines), rhs.bank.trimmingCharacters(in: .whitespacesAndNewlines)),
            ((lhs.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines), (rhs.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        for (left, right) in pairs {
            let cmp = compareUTF16(left, right)
            if cmp != .orderedSame { return cmp }
        }
        return compareUTF16(lhs.id, rhs.id)
    }

    public static func sortItems<T>(
        _ items: [T],
        key: String,
        today: Date = Date(),
        timeZone: TimeZone = .current,
        cardOf: (T) -> SharedCard,
        precomputedDays: ((T) -> Int?)? = nil
    ) -> [T] {
        let needsInterest = key == "interest-asc" || key == "interest-desc"
        let needsExpiry = key == "expiry-asc" || key == "expiry-desc"
        let rows = items.map { item -> (item: T, card: SharedCard, days: Int, expiry: Int?) in
            let card = cardOf(item)
            let days: Int
            if needsInterest {
                if let precomputed = precomputedDays {
                    days = precomputed(item) ?? -1
                } else {
                    days = interestFreeDays(card, today: today, timeZone: timeZone)
                }
            } else {
                days = 0
            }
            let expiry = needsExpiry ? expiryMonthIndex(card.valid) : nil
            return (item: item, card: card, days: days, expiry: expiry)
        }
        return rows.sorted { a, b in
            switch key {
            case "limit-asc", "limit-desc":
                let left = a.card.cardCategory == "debit" ? 0 : max(0, (a.card.limit?.isFinite == true ? a.card.limit! : 0))
                let right = b.card.cardCategory == "debit" ? 0 : max(0, (b.card.limit?.isFinite == true ? b.card.limit! : 0))
                if left != right { return key == "limit-asc" ? left < right : left > right }
            case "interest-asc", "interest-desc":
                if a.days < 0 && b.days >= 0 { return false }
                if a.days >= 0 && b.days < 0 { return true }
                if a.days != b.days { return key == "interest-asc" ? a.days < b.days : a.days > b.days }
            case "modifyTime":
                if a.card.lastModifyTime != b.card.lastModifyTime { return a.card.lastModifyTime > b.card.lastModifyTime }
            case "addedTime", "added-asc":
                let left = addedTimestamp(a.card)
                let right = addedTimestamp(b.card)
                if left != right { return key == "added-asc" ? left < right : left > right }
            case "country-asc":
                let lc = a.card.country.trimmingCharacters(in: .whitespacesAndNewlines)
                let rc = b.card.country.trimmingCharacters(in: .whitespacesAndNewlines)
                if lc.isEmpty != rc.isEmpty { return !lc.isEmpty }
                let countryCmp = compareUTF16(lc, rc)
                if countryCmp != .orderedSame { return countryCmp == .orderedAscending }
                let bankCmp = compareUTF16(
                    a.card.bank.trimmingCharacters(in: .whitespacesAndNewlines),
                    b.card.bank.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if bankCmp != .orderedSame { return bankCmp == .orderedAscending }
                let aliasCmp = compareUTF16(
                    (a.card.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    (b.card.alias ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if aliasCmp != .orderedSame { return aliasCmp == .orderedAscending }
            case "fee-desc", "fee-asc":
                let left = effectiveAnnualFee(a.card)
                let right = effectiveAnnualFee(b.card)
                if left != right { return key == "fee-asc" ? left < right : left > right }
            case "expiry-asc", "expiry-desc":
                if a.expiry == nil && b.expiry != nil { return false }
                if a.expiry != nil && b.expiry == nil { return true }
                if let left = a.expiry, let right = b.expiry, left != right {
                    return key == "expiry-asc" ? left < right : left > right
                }
            default:
                // "manual" and legacy default fallback
                if let lo = a.card.sortOrder, let ro = b.card.sortOrder {
                    if lo != ro { return lo < ro }
                } else if a.card.sortOrder != nil && b.card.sortOrder == nil {
                    return true
                } else if a.card.sortOrder == nil && b.card.sortOrder != nil {
                    return false
                }
                return compareTrimmedLexical(a.card, b.card) == .orderedAscending
            }
            return compareUTF16(a.card.id, b.card.id) == .orderedAscending
        }.map(\.item)
    }

    public static func sorted(_ cards: [SharedCard], key: String, today: Date = Date(), timeZone: TimeZone = .current) -> [SharedCard] {
        sortItems(cards, key: key, today: today, timeZone: timeZone, cardOf: { $0 })
    }
}
