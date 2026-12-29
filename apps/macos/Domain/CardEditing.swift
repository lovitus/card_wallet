import Foundation

enum CardEditing {
    static func applySubmission(_ submitted: SharedCard, previous: SharedCard?, to cards: [SharedCard], now: Date = Date()) -> [SharedCard] {
        var result = cards
        var card = submitted
        let nowMillis = DateCalculator.timestamp(from: now)
        if card.isInitialScan && WalletCardRules.hasCompleteRequiredFields(card) {
            card.isInitialScan = false
        }
        if let previous {
            guard let index = result.firstIndex(where: { $0.id == card.id }) else { return result }
            if card.createdAt == nil {
                card.createdAt = previous.createdAt
            }
            if card.sortOrder == nil {
                card.sortOrder = previous.sortOrder
            }
            if previous.isQualified != "1" && card.isQualified == "1" {
                card.nextAnnualFeeCollectionTime = DateCalculator.timestampByAddingOneYear(card.nextAnnualFeeCollectionTime)
            }
            if previous.bank != card.bank && !card.bank.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !previous.bank.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                for position in result.indices where result[position].id != card.id && BankNameNormalizer.namesReferToSameBank(result[position].bank, previous.bank) {
                    result[position].bank = card.bank
                    result[position].lastModifyTime = nowMillis
                }
            }
            result[index] = card
        } else {
            if card.createdAt == nil || (card.createdAt ?? 0) <= 0 {
                card.createdAt = nowMillis
            }
            result.append(card)
        }
        if card.cardCategory != "debit" && card.isSharedLimit && !BankNameNormalizer.normalizedKey(card.bank).isEmpty {
            for index in result.indices where result[index].id != card.id && result[index].cardCategory != "debit" && result[index].isSharedLimit {
                if result[index].country == card.country,
                   WalletCardRules.currency(result[index]) == WalletCardRules.currency(card),
                   BankNameNormalizer.namesReferToSameBank(result[index].bank, card.bank) {
                    result[index].limit = card.limit
                    result[index].lastModifyTime = nowMillis
                }
            }
        }
        return result
    }

    static func settingAnnualStatus(_ status: String, for card: SharedCard, now: Date = Date()) -> SharedCard {
        WalletCardRules.settingAnnualStatus(status, for: card, now: now)
    }

    /// 显式拖拽或移动卡片顺序时，按最新手动序列写入 0, 1, 2... 的 sortOrder，仅更新顺序实际发生变化的卡片时间戳。
    static func applyingManualReorder(moving sourceID: String, to targetID: String, in cards: [SharedCard], now: Date = Date()) -> [SharedCard] {
        guard sourceID != targetID else { return cards }
        var ordered = WalletCardRules.sorted(cards, key: "manual")
        guard let fromIndex = ordered.firstIndex(where: { $0.id == sourceID }),
              let toIndex = ordered.firstIndex(where: { $0.id == targetID }) else {
            return cards
        }
        let moved = ordered.remove(at: fromIndex)
        ordered.insert(moved, at: toIndex)
        return assigningSequentialSortOrders(ordered, original: cards, now: now)
    }

    static func applyingManualStep(moving cardID: String, offset: Int, visibleIDs: [String], in cards: [SharedCard], now: Date = Date()) -> [SharedCard] {
        guard offset != 0,
              let visibleIndex = visibleIDs.firstIndex(of: cardID) else {
            return cards
        }
        let targetVisibleIndex = min(max(0, visibleIndex + offset), visibleIDs.count - 1)
        guard targetVisibleIndex != visibleIndex else { return cards }
        return applyingManualReorder(moving: cardID, to: visibleIDs[targetVisibleIndex], in: cards, now: now)
    }

    private static func assigningSequentialSortOrders(_ ordered: [SharedCard], original: [SharedCard], now: Date) -> [SharedCard] {
        let nowMillis = DateCalculator.timestamp(from: now)
        var updatedByID: [String: SharedCard] = [:]
        for (index, var item) in ordered.enumerated() {
            if item.sortOrder != index {
                item.sortOrder = index
                item.lastModifyTime = nowMillis
            }
            updatedByID[item.id] = item
        }
        return original.map { updatedByID[$0.id] ?? $0 }
    }
}
