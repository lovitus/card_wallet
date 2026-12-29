package com.example.creditcard.utils

import android.graphics.Bitmap
import android.graphics.Matrix
import com.example.creditcard.data.CardReferenceData
import com.example.creditcard.ui.wallet.WalletBank
import com.example.creditcard.ui.wallet.WalletLogoCatalog
import com.example.creditcard.ui.wallet.WalletNetwork
import com.google.mlkit.vision.text.Text
import java.util.Locale
import kotlin.math.abs

data class SpatialOcrLine(
    val text: String,
    val centerY: Int = 0,
    val left: Int = 0,
    val height: Int = 0
)

data class CardScanDetection(
    val cardNumber: String = "",
    val valid: String = "",
    val bank: String = "",
    val country: String = "",
    val currency: String = "",
    val levelBrandHint: String = "",
    val score: Int = 0
) {
    val hasValidPan: Boolean get() = cardNumber.length in 13..19 && CardOcrAnalyzer.luhnCheck(cardNumber)
}

/**
 * 离线高精度银行卡 OCR 解析与多帧共识引擎：
 * 1. 基于 ML Kit TextBlock/Line 空间 Y 聚类 + X 排序还原同行分段凸印卡号；
 * 2. 仅在数字候选上下文中执行 OCR 易混字符纠错（不污染银行名与 VALID THRU 关键字）；
 * 3. 区分 VALID FROM / MEMBER SINCE 与 VALID THRU / EXP，支持凸印斜杠误识修复；
 * 4. 结合离线银行目录与 BIN 规则自动识别发卡银行、国家/地区、默认币种与卡组织。
 */
object CardOcrAnalyzer {
    private val digitCandidateSpanRegex =
        Regex("[0-9０-９OoQDIl|!ZzSsGbB][0-9０-９OoQDIl|!ZzSsGbB\\s\\-·•]{11,28}")
    private val separatedDateRegex =
        Regex("(?<!\\d)(0?[1-9]|1[0-2])\\s*[/\\.\\-]\\s*(\\d{2}|\\d{4})(?!\\d)")
    private val embossedSlashDateRegex =
        Regex("(?i)(?:VALID|THRU|EXP|GOOD|UNTIL|有效期|到期)\\D{0,12}(0[1-9]|1[0-2])[1/|](\\d{2})(?!\\d)")
    private val validFromKeywordRegex =
        Regex("(?i)(VALID\\s*FROM|FROM|SINCE|MEMBER\\s*SINCE|开卡)\\s*[:.]?\\s*$")
    private val validThruKeywordRegex =
        Regex("(?i)(VALID\\s*THRU|GOOD\\s*THRU|EXPIRES|EXPIRY|EXP|THRU|UNTIL|有效期|到期)\\s*[:./]?\\s*$")

    private val sortedReferenceBanks: List<String> by lazy {
        CardReferenceData.banks.sortedByDescending { it.length }
    }

    private val hkBanks = setOf(
        "中银香港", "汇丰银行", "恒生银行", "渣打银行", "东亚银行", "众安银行", "招商永隆银行",
        "Mox Bank", "汇立银行", "理慧银行", "天星银行", "蚂蚁银行", "富融银行", "平安壹账通银行",
        "工银亚洲", "建行亚洲", "交银香港", "中信银行（国际）", "富邦银行（香港）", "大新银行",
        "创兴银行", "南洋商业银行", "上海商业银行", "集友银行", "大众银行（香港）"
    )
    private val moBanks = setOf(
        "大丰银行", "大西洋银行", "澳门国际银行", "澳门商业银行", "中国银行澳门分行",
        "工银澳门", "广发银行澳门分行", "华人银行", "立桥银行", "蚂蚁银行（澳门）"
    )
    private val twBanks = setOf(
        "中国信托银行", "国泰世华银行", "台北富邦银行", "玉山银行", "台新银行", "台湾银行",
        "兆丰国际商业银行", "第一银行", "华南银行", "合作金库银行", "永丰银行", "王道银行",
        "彰化银行", "上海商业储蓄银行", "凯基银行", "远东国际商业银行", "新光银行", "元大银行"
    )
    private val usBanks = setOf(
        "摩根大通银行", "美国银行", "富国银行", "U.S. Bank", "Capital One", "PNC Bank",
        "Truist Bank", "Discover Bank", "Charles Schwab", "Fidelity", "SoFi", "Ally Bank",
        "Chime", "Citizens Bank", "Fifth Third Bank", "Navy Federal Credit Union", "USAA"
    )

    fun extractSpatialLines(visionText: Text): List<SpatialOcrLine> {
        val rawLines = visionText.textBlocks.flatMap { block ->
            block.lines.mapNotNull { line ->
                val text = line.text.trim()
                if (text.isEmpty()) null
                else {
                    val box = line.boundingBox
                    SpatialOcrLine(
                        text = text,
                        centerY = box?.centerY() ?: 0,
                        left = box?.left ?: 0,
                        height = box?.height()?.coerceAtLeast(1) ?: 24
                    )
                }
            }
        }
        if (rawLines.isEmpty()) return emptyList()

        val sortedByY = rawLines.sortedBy { it.centerY }
        val clusters = mutableListOf<MutableList<SpatialOcrLine>>()
        for (item in sortedByY) {
            val matchingCluster = clusters.lastOrNull { cluster ->
                val avgY = cluster.sumOf { it.centerY } / cluster.size
                val avgH = (cluster.sumOf { it.height } / cluster.size).coerceAtLeast(16)
                abs(item.centerY - avgY) <= (avgH * 0.58f).toInt().coerceAtLeast(14)
            }
            if (matchingCluster != null) {
                matchingCluster.add(item)
            } else {
                clusters.add(mutableListOf(item))
            }
        }

        return clusters.map { cluster ->
            val ordered = cluster.sortedBy { it.left }
            SpatialOcrLine(
                text = ordered.joinToString(" ") { it.text },
                centerY = ordered.sumOf { it.centerY } / ordered.size,
                left = ordered.first().left,
                height = ordered.maxOf { it.height }
            )
        }
    }

    fun analyzeVisionText(visionText: Text, imageHeight: Int = 0): CardScanDetection? {
        val spatialLines = extractSpatialLines(visionText)
        if (spatialLines.isEmpty()) return analyzeText(visionText.text)
        return analyzeLines(spatialLines, imageHeight) ?: analyzeText(visionText.text)
    }

    fun analyzeText(text: String): CardScanDetection? {
        if (text.isBlank()) return null
        val lines = text.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .mapIndexed { idx, line -> SpatialOcrLine(text = line, centerY = idx * 36) }
            .toList()
        return analyzeLines(lines, imageHeight = 0)
    }

    fun analyzeLines(lines: List<SpatialOcrLine>, imageHeight: Int = 0): CardScanDetection? {
        if (lines.isEmpty()) return null
        val joinedRaw = lines.joinToString("\n") { it.text }

        val scoredCandidates = mutableMapOf<String, Int>()
        val dateKeywordLineRegex = Regex("(?i)(VALID|THRU|EXP|FROM|SINCE|有效期|到期)")
        lines.forEach { line ->
            val yBonus = if (imageHeight > 0) {
                val ratio = line.centerY.toFloat() / imageHeight.toFloat()
                if (ratio in 0.24f..0.84f) 15 else 0
            } else 0
            collectScoredPanCandidates(line.text, yBonus, scoredCandidates)
        }
        // 跨行拼接兜底（仅对不含日期关键字的相邻两行尝试拼接，防止卡号与下一行 MM/YY 误拼）
        for (i in 0 until lines.lastIndex) {
            if (!dateKeywordLineRegex.containsMatchIn(lines[i].text) &&
                !dateKeywordLineRegex.containsMatchIn(lines[i + 1].text)
            ) {
                collectScoredPanCandidates("${lines[i].text} ${lines[i + 1].text}", 0, scoredCandidates)
            }
        }

        val bestEntry = scoredCandidates.entries
            .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenByDescending { it.key.length })
            .firstOrNull()

        val bestPan = bestEntry?.key.orEmpty()
        val bestPanScore = bestEntry?.value ?: 0
        val expiry = extractBestExpiry(joinedRaw)
        val detectedBank = detectBankFromText(joinedRaw)
        val (inferredCountry, inferredCurrency) = inferRegionAndCurrency(detectedBank, bestPan)
        val brandHint = inferLevelBrandHint(bestPan)

        if (bestPan.isEmpty() && expiry.isEmpty() && detectedBank.isEmpty()) return null
        return CardScanDetection(
            cardNumber = bestPan,
            valid = expiry,
            bank = detectedBank,
            country = inferredCountry,
            currency = inferredCurrency,
            levelBrandHint = brandHint,
            score = bestPanScore + (if (expiry.isNotEmpty()) 20 else 0) + (if (detectedBank.isNotEmpty()) 10 else 0)
        )
    }

    private fun collectScoredPanCandidates(
        source: String,
        positionBonus: Int,
        out: MutableMap<String, Int>
    ) {
        val asciiDigitsSource = normalizeFullWidthDigits(source)

        // 1. 纯数字组精确拼接（零字符替换，置信度最高）
        val pureGroups = Regex("\\d+").findAll(asciiDigitsSource).map { it.value }.toList()
        for (start in pureGroups.indices) {
            val sb = StringBuilder()
            for (idx in start until pureGroups.size) {
                sb.append(pureGroups[idx])
                val candidate = sb.toString()
                if (candidate.length in 13..19) {
                    scorePanCandidate(candidate, pureDigits = true, positionBonus = positionBonus)?.let { score ->
                        out[candidate] = maxOf(out[candidate] ?: 0, score)
                    }
                } else if (candidate.length > 19) {
                    break
                }
            }
        }

        // 2. 仅在数字占主导（>=65% 为真实数字）的候选片段内执行 OCR 凸印易混字符纠错
        digitCandidateSpanRegex.findAll(asciiDigitsSource).forEach { match ->
            val rawSpan = match.value
            val nonSep = rawSpan.filterNot { it.isWhitespace() || it == '-' || it == '·' || it == '•' }
            if (nonSep.length < 13) return@forEach
            val actualDigitCount = nonSep.count { it in '0'..'9' }
            if (actualDigitCount.toFloat() / nonSep.length.toFloat() < 0.65f) return@forEach

            val disambiguated = disambiguateNumericToken(nonSep)
            if (disambiguated.length in 13..19 && disambiguated.all { it in '0'..'9' }) {
                scorePanCandidate(disambiguated, pureDigits = disambiguated == nonSep, positionBonus = positionBonus)?.let { score ->
                    out[disambiguated] = maxOf(out[disambiguated] ?: 0, score)
                }
            } else if (disambiguated.length > 19) {
                for (start in 0..(disambiguated.length - 13)) {
                    for (len in listOf(16, 15, 19, 14, 13, 17, 18)) {
                        if (start + len <= disambiguated.length) {
                            val sub = disambiguated.substring(start, start + len)
                            if (sub.all { it in '0'..'9' }) {
                                scorePanCandidate(sub, pureDigits = false, positionBonus = positionBonus)?.let { score ->
                                    out[sub] = maxOf(out[sub] ?: 0, score - 8)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private fun scorePanCandidate(pan: String, pureDigits: Boolean, positionBonus: Int): Int? {
        if (pan.length !in 13..19 || !pan.all { it in '0'..'9' }) return null
        if (pan.toSet().size <= 1) return null // 排除 0000... 等单一重复噪声串
        if (!luhnCheck(pan)) return null

        val network = WalletNetwork.fromNumber(pan)
        var score = 50 + positionBonus
        if (pureDigits) score += 25 else score += 8
        if (network != WalletNetwork.UNKNOWN) score += 40
        when (pan.length) {
            16 -> score += 18
            15 -> if (pan.startsWith("34") || pan.startsWith("37")) score += 22 else score += 6
            19 -> if (pan.startsWith("62")) score += 18 else score += 8
            14 -> if (network == WalletNetwork.DINERS) score += 16
        }
        return score
    }

    private fun normalizeFullWidthDigits(text: String): String = buildString(text.length) {
        for (ch in text) {
            if (ch in '０'..'９') append(('0'.code + (ch.code - '０'.code)).toChar())
            else append(ch)
        }
    }

    private fun disambiguateNumericToken(token: String): String = buildString(token.length) {
        for (ch in token) {
            append(
                when (ch) {
                    'O', 'o', 'Q', 'D' -> '0'
                    'I', 'l', '|', '!' -> '1'
                    'Z', 'z' -> '2'
                    'S', 's' -> '5'
                    'G', 'b' -> '6'
                    'B' -> '8'
                    else -> ch
                }
            )
        }
    }

    /**
     * 提取卡片到期日（MM/YY）：
     * - 显式排除 VALID FROM / MEMBER SINCE 开卡日期；
     * - 优先选择紧跟 VALID THRU / GOOD THRU / EXP / 有效期 的日期；
     * - 同等优先级下选择更晚的有效年月（解决双日期并排印刷）。
     */
    fun extractBestExpiry(rawText: String): String {
        val text = normalizeFullWidthDigits(rawText)
        data class DateHit(val month: Int, val year2: Int, val tier: Int) {
            val monthIndex: Int get() = (2000 + year2) * 12 + month
            fun formatted(): String = String.format(Locale.ROOT, "%02d/%02d", month, year2)
        }

        val hits = mutableListOf<DateHit>()

        separatedDateRegex.findAll(text).forEach { match ->
            val month = match.groupValues[1].toIntOrNull() ?: return@forEach
            val rawYear = match.groupValues[2]
            val fullYear = if (rawYear.length == 4) rawYear.toIntOrNull() else rawYear.toIntOrNull()?.plus(2000)
            if (month !in 1..12 || fullYear == null || fullYear !in 2016..2049) return@forEach
            val year2 = fullYear % 100

            val prefixStart = (match.range.first - 26).coerceAtLeast(0)
            val prefix = text.substring(prefixStart, match.range.first)
            val isThru = validThruKeywordRegex.containsMatchIn(prefix)
            val isFrom = !isThru && validFromKeywordRegex.containsMatchIn(prefix)
            val tier = when {
                isThru -> 2
                isFrom -> -1
                else -> 1
            }
            hits.add(DateHit(month, year2, tier))
        }

        embossedSlashDateRegex.findAll(text).forEach { match ->
            val month = match.groupValues[1].toIntOrNull() ?: return@forEach
            val year2 = match.groupValues[2].toIntOrNull() ?: return@forEach
            val fullYear = 2000 + year2
            if (month in 1..12 && fullYear in 2016..2049) {
                hits.add(DateHit(month, year2, tier = 2))
            }
        }

        val nonFromHits = hits.filter { it.tier > 0 }
        val pool = if (nonFromHits.isNotEmpty()) nonFromHits else emptyList()
        val best = pool.maxWithOrNull(compareBy<DateHit> { it.tier }.thenBy { it.monthIndex })
        return best?.formatted().orEmpty()
    }

    fun detectBankFromText(rawText: String): String {
        if (rawText.isBlank()) return ""
        val lines = rawText.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList()

        // 1. 直接匹配参考银行全称（最长名称优先，避免“中国银行”抢匹配“中国农业银行”/“中国银行澳门分行”）
        for (bank in sortedReferenceBanks) {
            if (rawText.contains(bank, ignoreCase = true)) {
                return bank
            }
        }

        // 2. 按行查询离线 460+ 银行别名库 WalletLogoCatalog
        for (line in lines) {
            val matchedLogo = WalletLogoCatalog.match(line)
            if (matchedLogo != null) {
                val canonical = sortedReferenceBanks.firstOrNull { ref ->
                    WalletLogoCatalog.match(ref)?.id == matchedLogo.id
                }
                return canonical ?: matchedLogo.name
            }
        }

        // 3. WalletBank 常见简称兜底（如 CMB / ICBC / BOCOM / AMEX）
        for (line in lines) {
            val wb = WalletBank.fromName(line)
            if (wb != WalletBank.UNKNOWN) {
                return when (wb) {
                    WalletBank.CMB -> "招商银行"
                    WalletBank.BOC -> "中国银行"
                    WalletBank.ICBC -> "工商银行"
                    WalletBank.ABC -> "农业银行"
                    WalletBank.CCB -> "建设银行"
                    WalletBank.BOCOM -> "交通银行"
                    WalletBank.CITIC -> "中信银行"
                    WalletBank.CGB -> "广发银行"
                    WalletBank.PINGAN -> "平安银行"
                    WalletBank.SPDB -> "浦发银行"
                    WalletBank.CIB -> "兴业银行"
                    WalletBank.CEB -> "光大银行"
                    WalletBank.CMBC -> "民生银行"
                    WalletBank.PSBC -> "邮储银行"
                    WalletBank.HXB -> "华夏银行"
                    WalletBank.HSBC -> "汇丰银行"
                    WalletBank.BOA -> "美国银行"
                    WalletBank.CITI -> "花旗银行"
                    WalletBank.CHASE -> "摩根大通银行"
                    WalletBank.SC -> "渣打银行"
                    WalletBank.HANGSENG -> "恒生银行"
                    WalletBank.DBS -> "星展银行"
                    WalletBank.AMEX -> "美国运通"
                    WalletBank.UNKNOWN -> ""
                }
            }
        }
        return ""
    }

    fun inferRegionAndCurrency(bank: String, pan: String): Pair<String, String> {
        if (bank in hkBanks) return "香港特别行政区" to "HKD"
        if (bank in moBanks) return "澳门特别行政区" to "MOP"
        if (bank in twBanks) return "台湾" to "TWD"
        if (bank in usBanks) return "美国" to "USD"
        if (bank.isNotBlank() && bank.any { it.code in 0x4E00..0x9FFF }) {
            return "中国" to "CNY"
        }
        if (pan.startsWith("62") && pan.length in 16..19) {
            return "中国" to "CNY"
        }
        return "" to ""
    }

    fun inferLevelBrandHint(pan: String): String = when (WalletNetwork.fromNumber(pan)) {
        WalletNetwork.UNIONPAY -> "银联"
        WalletNetwork.VISA -> "Visa"
        WalletNetwork.MASTERCARD -> "万事达"
        WalletNetwork.JCB -> "JCB"
        WalletNetwork.AMEX -> "美国运通"
        else -> ""
    }

    fun luhnCheck(number: String): Boolean {
        if (number.isEmpty() || !number.all { it in '0'..'9' }) return false
        var sum = 0
        var alternate = false
        for (i in number.length - 1 downTo 0) {
            var n = number[i] - '0'
            if (alternate) {
                n *= 2
                if (n > 9) n = n % 10 + 1
            }
            sum += n
            alternate = !alternate
        }
        return sum % 10 == 0
    }

    /** 将相机帧按物理旋转方向摆正并裁剪出与屏幕取景框对齐的 1.586:1 卡片 ROI。 */
    fun extractCardRoiBitmap(
        source: Bitmap,
        rotationDegrees: Int = 0,
        widthRatio: Float = 0.88f,
        centerYRatio: Float = 0.48f
    ): Bitmap {
        val upright = if (rotationDegrees != 0) {
            val matrix = Matrix().apply { postRotate(rotationDegrees.toFloat()) }
            Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
        } else {
            source
        }
        val w = upright.width
        val h = upright.height
        if (w <= 0 || h <= 0) return upright

        val cropW = (w * widthRatio).toInt().coerceIn(1, w)
        val cropH = (cropW / CardImageCodec.CARD_ASPECT_RATIO).toInt().coerceIn(1, h)
        val startX = ((w - cropW) / 2).coerceIn(0, w - cropW)
        val startY = ((h * centerYRatio).toInt() - cropH / 2).coerceIn(0, h - cropH)
        val cropped = Bitmap.createBitmap(upright, startX, startY, cropW, cropH)
        if (upright !== source && upright !== cropped) {
            upright.recycle()
        }
        return cropped
    }
}

/**
 * 实时视频流多帧投票共识器：
 * 要求同一 Luhn 合法卡号在时间窗口内至少命中 2 帧才触发自动锁定，
 * 并自动聚合窗口内识别到的最佳有效期与发卡银行，彻底消除单帧噪点误触。
 */
class CardScanConsensusTracker(
    private val requiredFrames: Int = 2,
    private val windowMs: Long = 2600L
) {
    private data class FrameObservation(val timestampMs: Long, val detection: CardScanDetection)
    private val history = ArrayDeque<FrameObservation>()

    @Synchronized
    fun reset() {
        history.clear()
    }

    @Synchronized
    fun onFrame(detection: CardScanDetection?, nowMs: Long = System.currentTimeMillis()): CardScanDetection? {
        while (history.isNotEmpty() && nowMs - history.first().timestampMs > windowMs) {
            history.removeFirst()
        }
        if (detection == null || !detection.hasValidPan) return null
        history.addLast(FrameObservation(nowMs, detection))

        val matching = history.filter { it.detection.cardNumber == detection.cardNumber }
        if (matching.size < requiredFrames) return null

        val mergedValid = matching.map { it.detection.valid }.lastOrNull { it.isNotEmpty() }
            ?: history.map { it.detection.valid }.lastOrNull { it.isNotEmpty() }
            .orEmpty()
        // 若刚满第 2 帧时尚未抓到有效期，给予 1 帧机会等待对焦补齐有效期
        if (mergedValid.isEmpty() && matching.size == requiredFrames) {
            return null
        }

        val mergedBank = matching.map { it.detection.bank }.lastOrNull { it.isNotEmpty() }
            ?: history.map { it.detection.bank }.lastOrNull { it.isNotEmpty() }
            .orEmpty()
        val (country, currency) = CardOcrAnalyzer.inferRegionAndCurrency(mergedBank, detection.cardNumber)

        return detection.copy(
            valid = mergedValid,
            bank = mergedBank,
            country = detection.country.ifEmpty { country },
            currency = detection.currency.ifEmpty { currency },
            levelBrandHint = detection.levelBrandHint.ifEmpty { CardOcrAnalyzer.inferLevelBrandHint(detection.cardNumber) }
        )
    }
}
