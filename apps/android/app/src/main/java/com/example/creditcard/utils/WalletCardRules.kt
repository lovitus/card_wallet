package com.example.creditcard.utils

import com.example.creditcard.ui.main.getCardBrand
import com.example.creditcard.ui.wallet.WalletNetwork
import com.example.creditcard.data.SharedCard
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.Locale

/** Contract v1.1; deterministic cross-platform credit, billing, search, duplicate, and sorting rules. */
object WalletCardRules {
    private val mmYyRegex = Regex("^(\\d{1,2})\\s*/\\s*(\\d{2}|\\d{4})$")
    private val yyyyMmRegex = Regex("^(\\d{4})-(\\d{1,2})(?:-\\d{1,2})?$")

    data class CreditPool(val country: String, val bank: String, val currency: String)
    fun currency(card: SharedCard): String = card.type.trim().uppercase(Locale.ROOT)
    fun pool(card: SharedCard) = CreditPool(card.country.trim(), normalizeBankNameForMatch(card.bank), currency(card))
    private fun cents(value: Double): BigDecimal = if (value.isFinite() && value >= 0)
        BigDecimal.valueOf(value).movePointRight(2).setScale(0, RoundingMode.HALF_UP) else BigDecimal.ZERO

    /** 统一卡号数字规范化（用于扫描冲突检测、表单防重提示、快速验卡与资料检查）。 */
    fun normalizeCardDigits(value: String?): String = value.orEmpty().filter { it in '0'..'9' }

    fun findDuplicateCards(
        cards: List<SharedCard>,
        candidateNumber: String?,
        excludeCardId: String? = null
    ): List<SharedCard> {
        val digits = normalizeCardDigits(candidateNumber)
        if (digits.length < 8) return emptyList()
        return cards.filter { card ->
            card.id != excludeCardId && normalizeCardDigits(card.cardNumber) == digits
        }
    }

    fun creditLimits(cards: List<SharedCard>): Map<String, Double> {
        val shared = mutableMapOf<CreditPool, BigDecimal>()
        val totals = mutableMapOf<String, BigDecimal>()
        cards.filter { it.cardCategory != "debit" }.forEach { card ->
            val key = pool(card)
            val amount = cents(card.limit)
            if (card.isSharedLimit && key.bank.isNotEmpty()) {
                shared[key] = (shared[key] ?: BigDecimal.ZERO).max(amount)
            } else totals[key.currency] = (totals[key.currency] ?: BigDecimal.ZERO) + amount
        }
        shared.forEach { (key, amount) -> totals[key.currency] = (totals[key.currency] ?: BigDecimal.ZERO) + amount }
        return totals.mapValues { it.value.movePointLeft(2).toDouble() }.toSortedMap()
    }

    fun interestFreeDays(card: SharedCard, today: LocalDate = LocalDate.now()): Int {
        if (card.cardCategory == "debit") return -1
        val bill = card.accountBillDate.trim().toIntOrNull() ?: return -1
        val due = card.dueDate.trim().toIntOrNull() ?: return -1
        if (bill !in 1..31 || due !in 1..31) return -1
        val actualBill = minOf(bill, today.lengthOfMonth())
        val next = if (card.billingDaySpendingToNextBill) today.dayOfMonth >= actualBill else today.dayOfMonth > actualBill
        val month = today.withDayOfMonth(1).plusMonths(if (next) 1 else 0)
        val dueMonth = month.plusMonths(if (due <= bill) 1 else 0)
        val target = dueMonth.withDayOfMonth(minOf(due, dueMonth.lengthOfMonth()))
        return ChronoUnit.DAYS.between(today, target).toInt().coerceAtLeast(0)
    }

    fun searchText(card: SharedCard): String = listOf(
        card.bank,
        card.alias,
        card.cardNumber,
        card.level,
        card.type,
        card.country,
        card.equity,
        card.remark,
        card.limit.toString(),
        if (card.cardCategory == "debit") "储蓄卡 儲蓄卡 debit" else "信用卡 credit",
        if (card.isInitialScan) "初始扫描 initial scan" else "",
        getCardBrand(card.cardNumber, card.level),
        WalletNetwork.fromCard(card.cardNumber, card.level).searchKeywords()
    ).joinToString("\n").lowercase(Locale.ROOT)

    fun matches(card: SharedCard, query: String, index: String = searchText(card)): Boolean {
        val text = query.trim().lowercase(Locale.ROOT)
        if (text.isEmpty()) return true
        val compact = text.replace(Regex("[\\s-]"), "")
        if (compact.isEmpty()) return false
        val number = card.cardNumber.replace(Regex("[\\s-]"), "")
        return index.contains(text) || (compact.all { it in '0'..'9' } && number.contains(compact))
    }

    fun effectiveAddedAt(card: SharedCard): Long =
        card.createdAt?.takeIf { it > 0L } ?: card.lastModifyTime

    fun effectiveAnnualFee(card: SharedCard): Double =
        if (card.cardCategory == "debit" || card.isQualified == "3") 0.0
        else (card.annualFee.takeIf { it.isFinite() && it > 0.0 } ?: 0.0)

    fun expiryMonthIndex(valid: String?): Int? {
        val trimmed = valid?.trim().orEmpty()
        if (trimmed.isEmpty()) return null

        mmYyRegex.matchEntire(trimmed)?.let { match ->
            val month = match.groupValues[1].toIntOrNull() ?: return null
            val yearToken = match.groupValues[2]
            val rawYear = yearToken.toIntOrNull() ?: return null
            if (month !in 1..12) return null
            val year = if (yearToken.length == 2) 2000 + rawYear else rawYear
            return year * 12 + month
        }

        yyyyMmRegex.matchEntire(trimmed)?.let { match ->
            val year = match.groupValues[1].toIntOrNull() ?: return null
            val month = match.groupValues[2].toIntOrNull() ?: return null
            if (month !in 1..12) return null
            return year * 12 + month
        }

        return null
    }

    private fun compareTrimmedIdentity(a: SharedCard, b: SharedCard): Int {
        val cCmp = a.country.trim().compareTo(b.country.trim())
        if (cCmp != 0) return cCmp
        val bCmp = a.bank.trim().compareTo(b.bank.trim())
        if (bCmp != 0) return bCmp
        return a.alias.trim().compareTo(b.alias.trim())
    }

    fun sorted(cards: List<SharedCard>, key: String, today: LocalDate = LocalDate.now()): List<SharedCard> {
        val days = if (key.startsWith("interest-")) cards.associate { it.id to interestFreeDays(it, today) } else emptyMap()
        val expiries = if (key.startsWith("expiry-")) cards.associate { it.id to expiryMonthIndex(it.valid) } else emptyMap()
        return cards.sortedWith { a, b ->
            val order = when (key) {
                "manual" -> {
                    val ao = a.sortOrder
                    val bo = b.sortOrder
                    when {
                        ao != null && bo == null -> -1
                        ao == null && bo != null -> 1
                        ao != null && bo != null && ao != bo -> ao.compareTo(bo)
                        else -> compareTrimmedIdentity(a, b)
                    }
                }
                "addedTime", "added-asc" -> {
                    val left = effectiveAddedAt(a)
                    val right = effectiveAddedAt(b)
                    if (key == "added-asc") left.compareTo(right) else right.compareTo(left)
                }
                "country-asc" -> {
                    val ac = a.country.trim()
                    val bc = b.country.trim()
                    when {
                        ac.isEmpty() && bc.isNotEmpty() -> 1
                        ac.isNotEmpty() && bc.isEmpty() -> -1
                        ac != bc -> ac.compareTo(bc)
                        else -> {
                            val bankCmp = a.bank.trim().compareTo(b.bank.trim())
                            if (bankCmp != 0) bankCmp else a.alias.trim().compareTo(b.alias.trim())
                        }
                    }
                }
                "fee-desc", "fee-asc" -> {
                    val left = effectiveAnnualFee(a)
                    val right = effectiveAnnualFee(b)
                    if (key == "fee-asc") left.compareTo(right) else right.compareTo(left)
                }
                "expiry-asc", "expiry-desc" -> {
                    val am = expiries.getValue(a.id)
                    val bm = expiries.getValue(b.id)
                    when {
                        am == null && bm == null -> 0
                        am == null -> 1
                        bm == null -> -1
                        key == "expiry-asc" -> am.compareTo(bm)
                        else -> bm.compareTo(am)
                    }
                }
                "limit-desc", "limit-asc" -> {
                    val left = if (a.cardCategory == "debit") 0.0 else a.limit.coerceAtLeast(0.0)
                    val right = if (b.cardCategory == "debit") 0.0 else b.limit.coerceAtLeast(0.0)
                    if (key == "limit-asc") left.compareTo(right) else right.compareTo(left)
                }
                "interest-desc", "interest-asc" -> {
                    val left = days.getValue(a.id)
                    val right = days.getValue(b.id)
                    when {
                        left < 0 && right >= 0 -> 1
                        left >= 0 && right < 0 -> -1
                        key == "interest-asc" -> left.compareTo(right)
                        else -> right.compareTo(left)
                    }
                }
                "modifyTime" -> b.lastModifyTime.compareTo(a.lastModifyTime)
                "bank-asc" -> compareValuesBy(a, b, { it.bank }, { it.alias })
                else -> compareTrimmedIdentity(a, b)
            }
            if (order != 0) order else a.id.compareTo(b.id)
        }
    }
}
