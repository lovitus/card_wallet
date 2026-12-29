package com.example.creditcard.utils

import java.util.Locale

/** 统一文件体积、货币金额与卡号分段格式化工具，消除多页面重复实现。 */
object WalletFormatters {
    fun formatFileSize(bytes: Long): String {
        val value = bytes.coerceAtLeast(0L)
        return when {
            value < 1024L -> "$value B"
            value < 1024L * 1024L -> String.format(Locale.CHINA, "%.1f KB", value / 1024.0)
            value < 1024L * 1024L * 1024L -> String.format(Locale.CHINA, "%.1f MB", value / 1024.0 / 1024.0)
            else -> String.format(Locale.CHINA, "%.1f GB", value / 1024.0 / 1024.0 / 1024.0)
        }
    }

    fun formatSpacingCardNumber(rawNum: String, separator: String = "  "): String {
        val clean = rawNum.filter { !it.isWhitespace() }
        if (clean.length == 15 && (clean.startsWith("34") || clean.startsWith("37"))) {
            return listOf(clean.take(4), clean.substring(4, 10), clean.substring(10)).joinToString(separator)
        }
        return clean.chunked(4).joinToString(separator)
    }

    fun currencySymbol(currencyCode: String): String = when (currencyCode.trim().uppercase(Locale.ROOT)) {
        "CNY", "CNH", "JPY" -> "¥"
        "USD" -> "$"
        "EUR" -> "€"
        "GBP" -> "£"
        "HKD" -> "HK$"
        "MOP" -> "MOP$"
        "TWD" -> "NT$"
        "SGD" -> "S$"
        "AUD" -> "A$"
        "CAD" -> "C$"
        else -> ""
    }

    fun formatCurrencyAmount(currency: String, value: Double): String {
        val code = currency.trim()
        val symbol = currencySymbol(code)
        val amountText = "$symbol${String.format(Locale.US, "%,.2f", value)}"
        return listOf(code, amountText).filter { it.isNotBlank() }.joinToString(" ")
    }
}
