package com.example.creditcard.utils

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.example.creditcard.data.CardImageAsset
import com.example.creditcard.data.SharedCard
import com.example.creditcard.ui.wallet.WalletDisplayMode
import com.example.creditcard.ui.wallet.WalletPreferences
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], manifest = Config.NONE)
class CardOcrAndContractV11Test {

    @Test
    fun ocrDisambiguatesEmbossedDigitsWithoutCorruptingKeywordsOrBankName() {
        val text = """
            招商银行
            4I11 1111 1111 111I
            VALID FROM 05/22  VALID THRU 05/29
        """.trimIndent()

        val det = CardOcrAnalyzer.analyzeText(text)
        assertNotNull(det)
        assertEquals("4111111111111111", det?.cardNumber)
        assertEquals("05/29", det?.valid)
        assertEquals("招商银行", det?.bank)
        assertEquals("中国", det?.country)
        assertEquals("CNY", det?.currency)
    }

    @Test
    fun ocrRepairsEmbossedSlashMisreadAsOneAndPrefersValidThru() {
        val text = """
            Capital One
            3782 822463 10005
            MEMBER SINCE 09/20
            VALID THRU 08128
        """.trimIndent()

        val det = CardOcrAnalyzer.analyzeText(text)
        assertNotNull(det)
        assertEquals("378282246310005", det?.cardNumber)
        assertEquals("08/28", det?.valid)
        assertEquals("Capital One", det?.bank)
        assertEquals("美国", det?.country)
        assertEquals("USD", det?.currency)
    }

    @Test
    fun spatialLineClusteringReunitesSplitFourDigitBlocksInOrder() {
        val lines = listOf(
            SpatialOcrLine(text = "中银香港", centerY = 40, left = 30, height = 24),
            SpatialOcrLine(text = "1111", centerY = 182, left = 320, height = 26),
            SpatialOcrLine(text = "4111", centerY = 180, left = 40, height = 26),
            SpatialOcrLine(text = "1111", centerY = 181, left = 135, height = 26),
            SpatialOcrLine(text = "1111", centerY = 183, left = 228, height = 26),
            SpatialOcrLine(text = "GOOD THRU 11 / 30", centerY = 260, left = 180, height = 20)
        )
        // Simulate horizontal ordering within same Y band
        val orderedRow = lines.filter { it.centerY in 170..195 }.sortedBy { it.left }.joinToString(" ") { it.text }
        val det = CardOcrAnalyzer.analyzeLines(
            listOf(
                lines[0],
                SpatialOcrLine(text = orderedRow, centerY = 181, left = 40, height = 26),
                lines[5]
            ),
            imageHeight = 360
        )
        assertNotNull(det)
        assertEquals("4111111111111111", det?.cardNumber)
        assertEquals("11/30", det?.valid)
        assertEquals("中银香港", det?.bank)
        assertEquals("香港特别行政区", det?.country)
        assertEquals("HKD", det?.currency)
    }

    @Test
    fun multiFrameConsensusRejectsSingleFrameNoiseAndMergesAcrossFrames() {
        val tracker = CardScanConsensusTracker(requiredFrames = 2, windowMs = 2500L)
        // Frame 1: noisy wrong Luhn-passing number seen once
        assertNull(tracker.onFrame(CardScanDetection(cardNumber = "5500000000000004", valid = "12/28"), nowMs = 1000L))
        // Frame 2: real card number without expiry yet
        assertNull(tracker.onFrame(CardScanDetection(cardNumber = "4111111111111111", bank = "招商银行"), nowMs = 1350L))
        // Frame 3: real card number with expiry -> locks immediately with merged bank + expiry!
        val locked = tracker.onFrame(CardScanDetection(cardNumber = "4111111111111111", valid = "09/30"), nowMs = 1700L)
        assertNotNull(locked)
        assertEquals("4111111111111111", locked?.cardNumber)
        assertEquals("09/30", locked?.valid)
        assertEquals("招商银行", locked?.bank)
    }

    @Test
    fun duplicateCardDetectionNormalizesSpacesAndHyphens() {
        val existing = listOf(
            SharedCard(id = "c1", bank = "招商银行", cardNumber = "6225 8888-8888 1234"),
            SharedCard(id = "c2", bank = "中国银行", cardNumber = "4111111111111111")
        )
        val matches = WalletCardRules.findDuplicateCards(existing, "6225888888881234")
        assertEquals(listOf("c1"), matches.map { it.id })
        assertTrue(WalletCardRules.findDuplicateCards(existing, "6225888888881234", excludeCardId = "c1").isEmpty())
    }

    @Test
    fun lowResScanSnapshotStaysCompactAndSideAssignmentRemainsUnique() {
        val largeBitmap = Bitmap.createBitmap(1920, 1210, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.rgb(28, 45, 78))
        }
        val scanAsset = CardImageCodec.encodeScanSnapshot(largeBitmap, side = "front")
        largeBitmap.recycle()

        assertNotNull(scanAsset)
        assertEquals("scan_lowres", scanAsset!!.source)
        assertEquals("front", scanAsset.side)
        val storedBytes = CardImageCodec.dataByteSize(scanAsset)
        assertTrue("Expected <= 256 KB, actual=$storedBytes", storedBytes in 1..CardImageCodec.SCAN_MAX_STORED_BYTES.toLong())

        val decoded = CardImageCodec.decodeBitmap(scanAsset)
        assertNotNull(decoded)
        assertTrue(maxOf(decoded!!.width, decoded.height) <= CardImageCodec.SCAN_MAX_EDGE)

        val second = CardImageAsset(id = "img-2", data = scanAsset.data, side = "back")
        val third = CardImageAsset(id = "img-3", data = scanAsset.data)
        val list = listOf(scanAsset, second, third)
        val reassigned = CardImageCodec.withAssignedSide(list, targetId = "img-3", side = "front")
        assertNull(reassigned.first { it.id == scanAsset.id }.side)
        assertEquals("back", reassigned.first { it.id == "img-2" }.side)
        assertEquals("front", reassigned.first { it.id == "img-3" }.side)
    }

    @Test
    fun emvReaderBuildsDynamicPdolAndParsesBerTlvTrack2() {
        // FCI response with Tag 6F -> Tag A5 -> Tag 9F38 (PDOL requesting 9F66 len 4, 9F02 len 6)
        val selectResp = byteArrayOf(
            0x6F, 0x0B,
            0xA5.toByte(), 0x09,
            0x9F.toByte(), 0x38, 0x06,
            0x9F.toByte(), 0x66, 0x04,
            0x9F.toByte(), 0x02, 0x06,
            0x90.toByte(), 0x00
        )
        val gpo = EmvCardReader.buildGpoFromSelectResponse(selectResp)
        assertEquals("80A800000C830A3600000000000000000000", gpo)

        // Record response with Tag 70 -> Tag 57 (Track 2 for Amex 378282246310005D301220100000F)
        val track2Resp = byteArrayOf(
            0x70, 0x10,
            0x57, 0x0E,
            0x37, 0x82.toByte(), 0x82.toByte(), 0x24, 0x63, 0x10, 0x00, 0x5D, 0x30, 0x12, 0x20, 0x10, 0x00, 0x0F,
            0x90.toByte(), 0x00
        )
        val parsed = EmvCardReader.parseCardInfo(listOf(track2Resp))
        assertEquals("378282246310005" to "12/30", parsed)
    }

    @Test
    fun displayModePreferencePersistsLocallyAcrossStackExpandedAndList() {
        val prefs = RuntimeEnvironment.getApplication()
            .getSharedPreferences(WalletPreferences.FILE, Context.MODE_PRIVATE)
        prefs.edit().clear().commit()
        val store = WalletPreferences(prefs)
        assertEquals(WalletDisplayMode.STACK, store.state.displayMode)
        assertFalse(store.state.isList)

        store.setDisplayMode(WalletDisplayMode.EXPANDED)
        assertEquals(WalletDisplayMode.EXPANDED, WalletPreferences(prefs).state.displayMode)
        assertFalse(WalletPreferences(prefs).state.isList)

        store.setDisplayMode(WalletDisplayMode.LIST)
        assertEquals(WalletDisplayMode.LIST, WalletPreferences(prefs).state.displayMode)
        assertTrue(WalletPreferences(prefs).state.isList)
    }
}
