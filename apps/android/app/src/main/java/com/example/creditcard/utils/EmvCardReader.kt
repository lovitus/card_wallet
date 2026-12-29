package com.example.creditcard.utils

import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.util.Log
import java.io.IOException
import java.util.Locale

/**
 * 银联 / Visa / MasterCard / Amex / JCB / Discover / Diners 等 EMV 规范银行卡 NFC 读卡器。
 * 支持 PPSE 动态探测、PDOL (9F38) 动态构建 GPO、BER-TLV 精确节点遍历及跨包容错回退。
 */
object EmvCardReader {
    private const val TAG = "EmvCardReader"

    private val AIDS = arrayOf(
        "A000000333010101", // UnionPay Debit
        "A000000333010102", // UnionPay Credit
        "A000000333010106", // UnionPay Quasi-Credit
        "A0000000031010",   // Visa
        "A0000000032010",   // Visa Electron
        "A0000000041010",   // Mastercard Credit/Debit
        "A0000000042203",   // Mastercard Debit
        "A0000000043060",   // Maestro
        "A00000002501",     // American Express
        "A000000025010801", // American Express ExpressPay
        "A0000000651010",   // JCB
        "A0000000071010",   // JCB Legacy
        "A0000001523010",   // Discover
        "A0000001524010",   // Diners Club
        "A000000333010103"  // UnionPay Electronic Cash
    )

    internal data class TlvNode(val tag: String, val value: ByteArray)

    fun readCard(tag: Tag): Pair<String, String>? {
        val isoDep = IsoDep.get(tag) ?: return null
        try {
            isoDep.connect()
            isoDep.timeout = 3500

            var aidsToTry = AIDS.toList()
            val ppseResp = transceive(isoDep, "00A404000E325041592E5359532E444446303100")
            if (isSuccess(ppseResp)) {
                val detectedAids = parseAidsFromPpse(ppseResp)
                if (detectedAids.isNotEmpty()) {
                    aidsToTry = detectedAids + AIDS.toList()
                }
            }

            for (aid in aidsToTry.distinct()) {
                if (!isoDep.isConnected) {
                    try {
                        isoDep.close()
                        isoDep.connect()
                    } catch (_: Exception) {
                        continue
                    }
                }

                val lenHex = String.format(Locale.ROOT, "%02X", aid.length / 2)
                val selectCmd = "00A40400${lenHex}${aid}00"
                var selectResp = transceive(isoDep, selectCmd)

                if (isSuccess(selectResp)) {
                    val responseDataList = mutableListOf<ByteArray>()
                    responseDataList.add(selectResp)

                    val dynamicPdolGpo = buildGpoFromSelectResponse(selectResp)
                    val isUnionPay = aid.startsWith("A000000333", ignoreCase = true)
                    val fallbackTemplates = if (isUnionPay) {
                        listOf("80A8000002830000")
                    } else {
                        listOf(
                            "80A8000002830000",
                            "80A800000D830B000000000000000000000000",
                            "80A800000683040000000000",
                            "80A80000178315000000000000000000000000000000000000000000"
                        )
                    }
                    val gpoTemplates = (listOfNotNull(dynamicPdolGpo) + fallbackTemplates).distinct()

                    var gpoRespBytes: ByteArray? = null
                    for (gpoHex in gpoTemplates) {
                        if (!isoDep.isConnected) {
                            try {
                                isoDep.close()
                                Thread.sleep(30)
                                isoDep.connect()
                                selectResp = transceive(isoDep, selectCmd)
                            } catch (_: Exception) {
                                break
                            }
                        }

                        try {
                            val gpoResp = isoDep.transceive(hexStringToByteArray(gpoHex))
                            if (isSuccess(gpoResp)) {
                                responseDataList.add(gpoResp)
                                gpoRespBytes = gpoResp
                                parseCardInfo(responseDataList)?.let { return it }
                                break
                            }
                        } catch (e: Exception) {
                            Log.w(TAG, "GPO template $gpoHex failed, reconnecting...", e)
                            try {
                                isoDep.close()
                                Thread.sleep(50)
                                isoDep.connect()
                                selectResp = transceive(isoDep, selectCmd)
                            } catch (reconnectEx: Exception) {
                                Log.e(TAG, "RF reconnect failed", reconnectEx)
                            }
                        }
                    }

                    // 优先按 AFL (Tag 94) 指定扇区精准读取，随后再做 SFI 1..5 兜底扫描
                    val aflRecords = gpoRespBytes?.let { extractAflRecords(it) }.orEmpty()
                    for ((sfi, record) in aflRecords) {
                        if (!isoDep.isConnected) break
                        val p2Hex = String.format(Locale.ROOT, "%02X", (sfi shl 3) or 4)
                        val recHex = String.format(Locale.ROOT, "%02X", record)
                        val recordResp = transceive(isoDep, "00B2${recHex}${p2Hex}00")
                        if (isSuccess(recordResp)) {
                            responseDataList.add(recordResp)
                            parseCardInfo(responseDataList)?.let { return it }
                        }
                    }

                    val visited = aflRecords.toSet()
                    for (sfi in 1..5) {
                        if (!isoDep.isConnected) break
                        val p2Hex = String.format(Locale.ROOT, "%02X", (sfi shl 3) or 4)
                        for (record in 1..12) {
                            if ((sfi to record) in visited) continue
                            if (!isoDep.isConnected) break
                            val recordHex = String.format(Locale.ROOT, "%02X", record)
                            val recordResp = transceive(isoDep, "00B2${recordHex}${p2Hex}00")
                            if (isSuccess(recordResp)) {
                                responseDataList.add(recordResp)
                                parseCardInfo(responseDataList)?.let { return it }
                            }
                        }
                    }

                    parseCardInfo(responseDataList)?.let { return it }
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "NFC EMV interaction error", e)
        } finally {
            try {
                isoDep.close()
            } catch (_: IOException) {
            }
        }
        return null
    }

    private fun transceive(isoDep: IsoDep, hexCmd: String): ByteArray {
        val cmd = hexStringToByteArray(hexCmd)
        return try {
            Thread.sleep(15)
            isoDep.transceive(cmd)
        } catch (_: Exception) {
            ByteArray(0)
        }
    }

    private fun isSuccess(resp: ByteArray): Boolean {
        if (resp.size < 2) return false
        val sw1 = resp[resp.size - 2].toInt() and 0xFF
        val sw2 = resp[resp.size - 1].toInt() and 0xFF
        return sw1 == 0x90 && sw2 == 0x00
    }

    private fun stripStatusWord(resp: ByteArray): ByteArray =
        if (resp.size >= 2) resp.copyOfRange(0, resp.size - 2) else resp

    /** BER-TLV 递归解析器，避免把证书或密文字节中的 0x57 / 0x5A 误判为卡号标签。 */
    internal fun collectTlvNodes(payload: ByteArray, out: MutableList<TlvNode> = mutableListOf()): List<TlvNode> {
        var i = 0
        while (i < payload.size) {
            val first = payload[i].toInt() and 0xFF
            if (first == 0x00 || first == 0xFF) {
                i++
                continue
            }
            val constructed = (first and 0x20) != 0
            val tagStart = i
            i++
            if ((first and 0x1F) == 0x1F) {
                while (i < payload.size && (payload[i].toInt() and 0x80) != 0) i++
                if (i >= payload.size) break
                i++
            }
            if (i >= payload.size) break
            val tagHex = byteArrayToHexString(payload.copyOfRange(tagStart, i))

            val lenFirst = payload[i].toInt() and 0xFF
            i++
            val length = if ((lenFirst and 0x80) == 0) {
                lenFirst
            } else {
                val count = lenFirst and 0x7F
                if (count == 0 || count > 3 || i + count > payload.size) break
                var acc = 0
                repeat(count) {
                    acc = (acc shl 8) or (payload[i].toInt() and 0xFF)
                    i++
                }
                acc
            }
            if (length < 0 || i + length > payload.size) break
            val value = payload.copyOfRange(i, i + length)
            out.add(TlvNode(tagHex, value))
            if (constructed) {
                collectTlvNodes(value, out)
            }
            i += length
        }
        return out
    }

    internal fun buildGpoFromSelectResponse(selectResp: ByteArray): String? {
        val nodes = collectTlvNodes(stripStatusWord(selectResp))
        val pdol = nodes.firstOrNull { it.tag.equals("9F38", ignoreCase = true) }?.value ?: return null
        val pdolBytes = buildDefaultPdolPayload(pdol) ?: return null
        val pdolHex = byteArrayToHexString(pdolBytes)
        val tag83Len = pdolBytes.size
        val dataHex = if (tag83Len < 0x80) {
            String.format(Locale.ROOT, "83%02X%s", tag83Len, pdolHex)
        } else {
            String.format(Locale.ROOT, "8381%02X%s", tag83Len, pdolHex)
        }
        val lc = dataHex.length / 2
        if (lc > 250) return null
        return String.format(Locale.ROOT, "80A80000%02X%s00", lc, dataHex)
    }

    private fun buildDefaultPdolPayload(pdol: ByteArray): ByteArray? {
        val out = ArrayList<Byte>()
        var i = 0
        while (i < pdol.size) {
            val first = pdol[i].toInt() and 0xFF
            val tagStart = i
            i++
            if ((first and 0x1F) == 0x1F) {
                while (i < pdol.size && (pdol[i].toInt() and 0x80) != 0) i++
                if (i >= pdol.size) return null
                i++
            }
            if (i >= pdol.size) return null
            val tag = byteArrayToHexString(pdol.copyOfRange(tagStart, i))
            val len = pdol[i].toInt() and 0xFF
            i++
            if (len < 0 || len > 64) return null
            val value = ByteArray(len)
            when (tag.uppercase(Locale.ROOT)) {
                "9F66" -> if (len >= 1) value[0] = 0x36.toByte() // TTQ: contactless EMV / MSD supported
                "9F1A", "5F2A" -> if (len == 2) { value[0] = 0x01; value[1] = 0x56 } // CN/CNY 0156
                "9A" -> if (len == 3) { value[0] = 0x26; value[1] = 0x01; value[2] = 0x01 }
                "9C" -> if (len == 1) value[0] = 0x00
                "9F37" -> for (idx in value.indices) value[idx] = (idx + 1).toByte()
            }
            value.forEach(out::add)
        }
        return out.toByteArray()
    }

    private fun extractAflRecords(gpoResp: ByteArray): List<Pair<Int, Int>> {
        val payload = stripStatusWord(gpoResp)
        val nodes = collectTlvNodes(payload)
        val afl = nodes.firstOrNull { it.tag.equals("94", ignoreCase = true) }?.value
            ?: nodes.firstOrNull { it.tag.equals("80", ignoreCase = true) && it.value.size >= 6 }?.value?.let {
                it.copyOfRange(2, it.size)
            }
            ?: return emptyList()
        if (afl.size % 4 != 0) return emptyList()
        val result = mutableListOf<Pair<Int, Int>>()
        var i = 0
        while (i + 3 < afl.size) {
            val sfi = (afl[i].toInt() and 0xFF) ushr 3
            val firstRec = afl[i + 1].toInt() and 0xFF
            val lastRec = afl[i + 2].toInt() and 0xFF
            if (sfi in 1..30 && firstRec in 1..lastRec && lastRec <= 32) {
                for (r in firstRec..lastRec) result.add(sfi to r)
            }
            i += 4
        }
        return result
    }

    internal fun parseAidsFromPpse(ppseResp: ByteArray): List<String> {
        val tlvAids = collectTlvNodes(stripStatusWord(ppseResp))
            .filter { it.tag.equals("4F", ignoreCase = true) && it.value.size in 5..16 }
            .map { byteArrayToHexString(it.value).uppercase(Locale.ROOT) }
        if (tlvAids.isNotEmpty()) return tlvAids

        val aids = mutableListOf<String>()
        val hex = byteArrayToHexString(ppseResp)
        var index = 0
        while (true) {
            val idx = hex.indexOf("4F", index, ignoreCase = true)
            if (idx == -1) break
            if (idx % 2 == 0 && idx + 4 <= hex.length) {
                runCatching {
                    val len = hex.substring(idx + 2, idx + 4).toInt(16)
                    if (len in 5..16 && idx + 4 + len * 2 <= hex.length) {
                        aids.add(hex.substring(idx + 4, idx + 4 + len * 2).uppercase(Locale.ROOT))
                    }
                }
                index = idx + 2
            } else {
                index = idx + 1
            }
        }
        return aids
    }

    internal fun parseCardInfo(dataList: List<ByteArray>): Pair<String, String>? {
        val allNodes = dataList.flatMap { collectTlvNodes(stripStatusWord(it)) }
        val tlvExpiry = allNodes.firstOrNull { it.tag.equals("5F24", ignoreCase = true) && it.value.size == 3 }
            ?.let { parseBcdExpiry(byteArrayToHexString(it.value)) }
            .orEmpty()

        // 1. 优先从 TLV 节点提取 Track 2 (Tag 57)
        for (node in allNodes) {
            if (node.tag.equals("57", ignoreCase = true)) {
                parseTrack2Hex(byteArrayToHexString(node.value))?.let { (pan, exp) ->
                    return pan to exp.ifEmpty { tlvExpiry }
                }
            }
        }
        // 2. 备用从 TLV 节点提取 PAN (Tag 5A)
        for (node in allNodes) {
            if (node.tag.equals("5A", ignoreCase = true)) {
                val pan = byteArrayToHexString(node.value).uppercase(Locale.ROOT).trimEnd('F')
                if (pan.length in 13..19 && pan.all { it.isDigit() }) {
                    val globalHex = dataList.joinToString("") { byteArrayToHexString(it) }
                    return pan to tlvExpiry.ifEmpty { findExpiry(globalHex) }
                }
            }
        }

        // 3. 兼容非标准封装的原始 Hex 扫描兜底
        val globalHex = dataList.joinToString("") { byteArrayToHexString(it) }
        var index = 0
        while (true) {
            val idx = globalHex.indexOf("57", index, ignoreCase = true)
            if (idx == -1) break
            if (idx % 2 == 0 && idx + 4 <= globalHex.length) {
                runCatching {
                    val len = globalHex.substring(idx + 2, idx + 4).toInt(16)
                    if (len in 8..19 && idx + 4 + len * 2 <= globalHex.length) {
                        parseTrack2Hex(globalHex.substring(idx + 4, idx + 4 + len * 2))?.let { return it }
                    }
                }
                index = idx + 2
            } else {
                index = idx + 1
            }
        }

        index = 0
        while (true) {
            val idx = globalHex.indexOf("5A", index, ignoreCase = true)
            if (idx == -1) break
            if (idx % 2 == 0 && idx + 4 <= globalHex.length) {
                runCatching {
                    val len = globalHex.substring(idx + 2, idx + 4).toInt(16)
                    if (len in 7..10 && idx + 4 + len * 2 <= globalHex.length) {
                        val pan = globalHex.substring(idx + 4, idx + 4 + len * 2).uppercase(Locale.ROOT).trimEnd('F')
                        if (pan.length in 13..19 && pan.all { it.isDigit() }) {
                            return pan to findExpiry(globalHex)
                        }
                    }
                }
                index = idx + 2
            } else {
                index = idx + 1
            }
        }
        return null
    }

    private fun parseTrack2Hex(track2: String): Pair<String, String>? {
        val dIdx = track2.indexOfFirst { it == 'D' || it == 'd' || it == '=' }
        if (dIdx <= 0 || dIdx + 5 > track2.length) return null
        val cardNumber = track2.substring(0, dIdx)
        val expiryYYMM = track2.substring(dIdx + 1, dIdx + 5)
        if (cardNumber.length !in 13..19 || !cardNumber.all { it.isDigit() }) return null
        val month = expiryYYMM.substring(2, 4).toIntOrNull()
        val formattedExpiry = if (expiryYYMM.all { it.isDigit() } && month != null && month in 1..12) {
            "${expiryYYMM.substring(2, 4)}/${expiryYYMM.substring(0, 2)}"
        } else {
            ""
        }
        return cardNumber to formattedExpiry
    }

    private fun parseBcdExpiry(yymmdd: String): String {
        if (yymmdd.length < 4 || !yymmdd.take(4).all { it.isDigit() }) return ""
        val month = yymmdd.substring(2, 4).toIntOrNull() ?: return ""
        return if (month in 1..12) "${yymmdd.substring(2, 4)}/${yymmdd.substring(0, 2)}" else ""
    }

    internal fun findExpiry(hex: String): String {
        var startIndex = 0
        while (startIndex < hex.length) {
            val idx = hex.indexOf("5F24", startIndex, ignoreCase = true)
            if (idx == -1) break
            if (idx % 2 == 0) {
                if (idx + 12 <= hex.length) {
                    val len = hex.substring(idx + 4, idx + 6).toIntOrNull(16)
                    if (len == 3) {
                        val expiryYYMMDD = hex.substring(idx + 6, idx + 12)
                        val month = expiryYYMMDD.substring(2, 4).toIntOrNull()
                        if (expiryYYMMDD.all { it.isDigit() } && month != null && month in 1..12) {
                            return "${expiryYYMMDD.substring(2, 4)}/${expiryYYMMDD.substring(0, 2)}"
                        }
                    }
                }
                startIndex = idx + 2
            } else {
                startIndex = idx + 1
            }
        }
        return ""
    }

    private fun hexStringToByteArray(s: String): ByteArray {
        val len = s.length
        val data = ByteArray(len / 2)
        var i = 0
        while (i < len) {
            data[i / 2] = ((Character.digit(s[i], 16) shl 4) + Character.digit(s[i + 1], 16)).toByte()
            i += 2
        }
        return data
    }

    private fun byteArrayToHexString(bytes: ByteArray): String {
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            sb.append(String.format(Locale.ROOT, "%02X", b))
        }
        return sb.toString()
    }
}
