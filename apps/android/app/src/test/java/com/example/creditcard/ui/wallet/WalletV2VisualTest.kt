package com.example.creditcard.ui.wallet

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.example.creditcard.data.DatabaseHelper
import com.example.creditcard.data.SharedCard
import com.example.creditcard.theme.CreditCardTheme
import com.example.creditcard.ui.CardDetailScreen
import com.example.creditcard.ui.main.MainScreen
import com.example.creditcard.ui.main.SettingsMainPanel
import com.example.creditcard.utils.*
import java.io.File
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Synthetic fixtures only. PNGs are rendered by the same Compose code as the APK. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "zh-rCN-w393dp-h852dp-xhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class WalletV2VisualTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()
    private val context get() = ApplicationProvider.getApplicationContext<Context>()
    private val banks = listOf("招商银行", "北京银行", "Capital One", "AMEX", "中国银行", "HSBC", "Revolut", "平安银行")
    private fun sample(i: Int) = SharedCard(id = "demo-$i", bank = banks[i % banks.size], alias = "示例卡 ${i + 1}",
        cardCategory = if (i % 3 == 0) "debit" else "credit", country = if (i % 8 == 2 || i % 8 == 3) "美国" else "中国",
        cardNumber = if (i % 8 == 3) "378282246310005" else "4111111111111111", cvv = "987", valid = "12/30",
        isQualified = "3", sortOrder = i, lastModifyTime = 200000L - i)

    private fun home(dark: Boolean = false, count: Int = 115, fontScale: Float = 1f, attention: Boolean = false) {
        context.getSharedPreferences(WalletPreferences.FILE, Context.MODE_PRIVATE).edit().clear().commit()
        context.getSharedPreferences("credit_card_sync_prefs", Context.MODE_PRIVATE).edit().clear().commit()
        DatabaseHelper(context).use { db -> repeat(count) { db.saveCard(if (attention && it == 0) sample(it).copy(valid = "01/20") else sample(it)) } }
        ThemeManager.setThemeMode(context, if (dark) AppThemeMode.DARK else AppThemeMode.LIGHT)
        SecurityLockManager.init(context)
        SyncCoordinator.initLocalData(context)
        // MainActivity mounts MainScreen only after READY; the fixture uses the same gate.
        compose.waitUntil(timeoutMillis = 10_000) {
            SyncCoordinator.localDataState.value == com.example.creditcard.utils.LocalCardLoadState.READY
        }
        compose.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, fontScale)) {
                CreditCardTheme(dark) { MainScreen(onItemClick = {}) }
            }
        }
    }

    @Test fun compactLightHomeAndLongListRemainLazy() {
        home()
        compose.onNodeWithTag("wallet_header").assertIsDisplayed()
        val header = compose.onNodeWithTag("wallet_header").getUnclippedBoundsInRoot()
        assertTrue("Toolbar must not consume most of the phone", (header.bottom - header.top).value < 230f)
        compose.onNodeWithTag("wallet_card_demo-0").assertIsDisplayed()
        val instantiated = compose.onAllNodes(SemanticsMatcher("wallet card") {
            it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("wallet_card_demo-") == true
        }).fetchSemanticsNodes().size
        assertTrue("Only viewport and prefetch cards should be composed", instantiated < 24)
        capture("v2-home-cards-light")
        compose.onNode(hasScrollToIndexAction()).performScrollToNode(hasTestTag("wallet_card_demo-114"))
        compose.onNodeWithTag("wallet_card_demo-114").assertIsDisplayed()
        capture("v2-stack-last-card")
    }

    @Test fun darkHomeAndListModeAreBothLegible() {
        home(dark = true)
        capture("v2-home-cards-dark")
        compose.onNodeWithTag("wallet_mode_list").performClick()
        compose.onNodeWithTag("wallet_list_demo-0").assertIsDisplayed()
        capture("v2-home-list-dark")
    }

    @Test fun lightListAndEmptyFavoritesHaveNoDuplicateAddOverlay() {
        home()
        compose.onNodeWithTag("wallet_mode_list").performClick()
        capture("v2-home-list-light")
        compose.onNodeWithTag("wallet_favorites_filter").assertIsDisplayed().performClick()
        compose.onNodeWithText("查看全部卡片").assertIsDisplayed()
        compose.onNodeWithText("新增信用卡").assertDoesNotExist()
        capture("v2-empty-starred")
        compose.onNodeWithText("查看全部卡片").performClick()
        compose.onNodeWithTag("wallet_list_demo-0").assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "zh-rCN-w320dp-h700dp-xhdpi")
    fun narrowPhoneWithLargeTextKeepsControlsReachable() {
        home(fontScale = 1.6f)
        compose.onNodeWithTag("wallet_mode_list").assertIsDisplayed().performClick()
        compose.onNodeWithTag("wallet_list_demo-0").assertIsDisplayed()
        compose.onNodeWithTag("wallet_favorites_filter").assertIsDisplayed()
        capture("v2-small-large-font")
    }

    @Test fun detailUsesTheNewCardAndMaskedNumber() {
        DatabaseHelper(context).use { it.saveCard(sample(2)) }
        ThemeManager.setThemeMode(context, AppThemeMode.LIGHT)
        compose.setContent { CreditCardTheme(false) { CardDetailScreen("demo-2", {}, {}) } }
        compose.onNodeWithTag("wallet_detail_number").assertExists()
        compose.onNodeWithText(sample(2).cardNumber, substring = true).assertDoesNotExist()
        capture("v2-detail-light")
    }

    @Test
    @Config(qualifiers = "zh-rCN-w320dp-h700dp-xhdpi")
    fun nineteenDigitNumberDoesNotWrapAtLargeFont() {
        DatabaseHelper(context).use {
            it.saveCard(sample(2).copy(id = "demo-19", cardNumber = "4000000000000000001"))
        }
        ThemeManager.setThemeMode(context, AppThemeMode.LIGHT)
        compose.setContent {
            CompositionLocalProvider(LocalDensity provides Density(2f, 1.6f)) {
                CreditCardTheme(false) { CardDetailScreen("demo-19", {}, {}) }
            }
        }
        compose.onNodeWithText("看卡号").performClick()
        val layouts = mutableListOf<TextLayoutResult>()
        compose.onNodeWithTag("wallet_detail_number").performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        assertEquals(1, layouts.single().lineCount)
        assertFalse(layouts.single().hasVisualOverflow)
        capture("v2-number-19-digits-large-font")
    }

    @Test fun settingsHasCompactThemeCollapsedIconAndChipToggle() {
        ThemeManager.setThemeMode(context, AppThemeMode.LIGHT)
        SecurityLockManager.init(context)
        compose.setContent { CreditCardTheme(false) {
            SettingsMainPanel(false, {}, {}, {}, {}, {}, {}, {})
        } }
        compose.onNodeWithTag("wallet_theme_LIGHT").assertIsSelected()
        val picker = compose.onNodeWithTag("wallet_theme_picker").getUnclippedBoundsInRoot()
        assertTrue((picker.bottom - picker.top).value < 100f)
        // 应用图标默认收起，点击后才展开 4 套图标抽屉
        compose.onNodeWithTag("wallet_app_icon_sheet").assertDoesNotExist()
        compose.onNodeWithTag("wallet_app_icon_picker").performClick()
        compose.onNodeWithTag("wallet_app_icon_sheet").assertIsDisplayed()
        compose.onNodeWithTag("wallet_chip_toggle").assertExists()
        capture("v2-settings-light")
    }

    @Test fun configuredSyncAndEditorNeverShowAnOffSwitch() {
        // This only persists synthetic configuration. No connection button is pressed.
        SyncCoordinator.saveConfig(context, WebDAVConfig("https://example.invalid/dav", "demo", "not-a-real-password", "demo-key-12345", false))
        assertTrue(SyncCoordinator.loadConfig(context).isEnabled)
        compose.setContent { CreditCardTheme(false) { WalletSyncSettings({}) } }
        compose.onNodeWithText("配置完成后自动同步").assertExists()
        compose.onNodeWithText("开启双向自动同步").assertDoesNotExist()
        capture("v2-sync-status")
        compose.onNodeWithText("修改配置").performClick()
        compose.onNodeWithTag("sync_url").assertExists()
        capture("v2-sync-editor")
        compose.onNodeWithTag("sync_url").performTextReplacement("https://cancelled.invalid")
        compose.onNodeWithText("取消").performScrollTo().performClick()
        assertEquals("https://example.invalid/dav", SyncCoordinator.loadConfig(context).url)
    }

    @Test fun emptyWalletHasOneAddAction() {
        home(count = 0)
        compose.onNodeWithTag("wallet_empty").assertIsDisplayed()
        compose.onNodeWithTag("wallet_empty_add_button").assertIsDisplayed().assertHasClickAction()
        compose.onNodeWithTag("wallet_add_fab").assertDoesNotExist()
        compose.onNodeWithTag("wallet_reminders").assertDoesNotExist()
        capture("v2-empty-wallet")
        compose.onNodeWithTag("wallet_empty_add_button").performClick()
        compose.onNodeWithText("新增信用卡").assertExists()
        compose.onNodeWithText("新增储蓄卡").assertExists()
    }

    @Test fun remindersUseHeaderBellBadgeInsteadOfABanner() {
        home(attention = true)
        compose.onNodeWithTag("wallet_reminders").assertIsDisplayed()
        compose.onNodeWithTag("wallet_reminders_badge", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("发现", substring = true).assertDoesNotExist()
        capture("v2-home-with-reminder")
    }

    @Test fun phase2ShowcaseStackFlipSortReorderCropperAndInitialScan() {
        context.getSharedPreferences(WalletPreferences.FILE, Context.MODE_PRIVATE).edit().clear().commit()
        context.getSharedPreferences("credit_card_sync_prefs", Context.MODE_PRIVATE).edit().clear().commit()
        val lowResBmp = Bitmap.createBitmap(640, 404, Bitmap.Config.ARGB_8888).apply {
            eraseColor(android.graphics.Color.rgb(30, 58, 95))
        }
        val lowResFront = checkNotNull(CardImageCodec.encodeScanSnapshot(lowResBmp, side = "front"))
        lowResBmp.recycle()

        val cards = listOf(
            SharedCard(id = "p2-1", bank = "招商银行", alias = "经典白金", country = "中国", type = "CNY",
                cardNumber = "4111111111111234", valid = "09/29", annualFee = 3600.0, isQualified = "2",
                sortOrder = 0, createdAt = 1767000001000L),
            SharedCard(id = "p2-2", bank = "Capital One", alias = "Venture X", country = "美国", type = "USD",
                cardNumber = "378282246310005", valid = "11/30", annualFee = 395.0, isQualified = "1",
                sortOrder = 1, createdAt = 1767000002000L),
            SharedCard(id = "p2-3", bank = "中银香港", alias = "大湾区开户卡", country = "香港特别行政区", type = "HKD",
                cardCategory = "debit", cardNumber = "6225888888886789", valid = "06/31",
                sortOrder = 2, createdAt = 1767000003000L),
            SharedCard(id = "p2-scan", bank = "", alias = "", country = "", type = "",
                cardNumber = "5500000000000004", cvv = "842", valid = "",
                sortOrder = 3, createdAt = 1767000004000L, isInitialScan = true,
                cardImages = listOf(lowResFront))
        )
        DatabaseHelper(context).use { db -> cards.forEach(db::saveCard) }
        ThemeManager.setThemeMode(context, AppThemeMode.LIGHT)
        SecurityLockManager.init(context)
        SyncCoordinator.initLocalData(context)
        compose.waitUntil(timeoutMillis = 10_000) {
            SyncCoordinator.localDataState.value == LocalCardLoadState.READY
        }

        var darkState by mutableStateOf(false)
        var route by mutableStateOf("home")
        compose.setContent {
            CreditCardTheme(darkState) {
                when (route) {
                    "home" -> MainScreen(onItemClick = {})
                    "detail" -> CardDetailScreen("p2-scan", onBack = { route = "home" }, onEdit = {})
                    "crop" -> {
                        val sampleBmp = remember {
                            Bitmap.createBitmap(760, 480, Bitmap.Config.ARGB_8888).apply {
                                val c = Canvas(this)
                                val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
                                p.color = android.graphics.Color.rgb(24, 52, 92)
                                c.drawRect(0f, 0f, 760f, 480f, p)
                                p.color = android.graphics.Color.rgb(228, 196, 120)
                                c.drawRoundRect(68f, 180f, 168f, 250f, 14f, 14f, p)
                                p.color = android.graphics.Color.WHITE
                                p.textSize = 34f
                                c.drawText("SYNTHETIC CARD FACE", 68f, 108f, p)
                                c.drawText("5500  0000  0000  0004", 68f, 336f, p)
                            }
                        }
                        CardImageCropDialog(
                            sourceBitmap = sampleBmp,
                            initialSide = "front",
                            onDismiss = {},
                            onConfirmCrop = { _, _ -> }
                        )
                    }
                }
            }
        }

        // 1. Light Apple Wallet Stack with Initial Scan filter chip & cropped front card
        compose.onNodeWithTag("wallet_initial_scan_filter").assertIsDisplayed()
        compose.onNodeWithTag("wallet_card_p2-scan").assertIsDisplayed()
        capture("p2-wallet-stack-light")

        // 2. Organize & Sort sheet (3 display layouts + 5 sort modes + manual reorder)
        compose.onNodeWithTag("wallet_manage_button").performClick()
        compose.onNodeWithTag("sheet_display_stack").assertIsDisplayed()
        compose.onNodeWithTag("sheet_sort_manual").assertIsDisplayed()
        capture("p2-organize-sort-sheet")
        compose.onNodeWithTag("sheet_toggle_reorder").performClick()
        compose.onNodeWithTag("wallet_reorder_bar").assertIsDisplayed()
        compose.onNodeWithText("完成排序").performClick()

        // 3. Dark theme + 3D flipped Back card face
        darkState = true
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_card_flip_btn").performClick()
        compose.waitForIdle()
        capture("p2-wallet-back-dark")

        // 4. Initial Scan Card Detail screen with completion banner & Front/Back toggle
        darkState = false
        route = "detail"
        compose.waitForIdle()
        compose.onNodeWithText("去补全资料").assertIsDisplayed()
        compose.onNodeWithTag("detail_face_back").performClick()
        capture("p2-initial-scan-detail")

        // 5. Zero-dependency 1.586:1 Front/Back Card Cropper Dialog
        route = "crop"
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_crop_dialog").assertIsDisplayed()
        compose.onNodeWithTag("wallet_crop_side_back").performClick()
        capture("p2-front-back-cropper")
    }

    @Test fun batch25CardDemoStackFlipSortAndInitialScanRenders() {
        context.getSharedPreferences(WalletPreferences.FILE, Context.MODE_PRIVATE).edit().clear().commit()
        context.getSharedPreferences("credit_card_sync_prefs", Context.MODE_PRIVATE).edit().clear().commit()

        val cards = buildSynthetic25BatchCards()
        assertEquals(25, cards.size)
        assertEquals(19, cards.count { it.cardCategory != "debit" })
        assertEquals(6, cards.count { it.cardCategory == "debit" })
        assertEquals(4, cards.count { it.isInitialScan })
        assertEquals(5, cards.count { it.isFavorite })

        // Verify all 5 Contract v1.1 sort dimensions on the 25-card batch dataset
        val manualSorted = WalletCardRules.sorted(cards, "manual")
        assertEquals(listOf("batch-01", "batch-02", "batch-03", "batch-04", "batch-05", "batch-06", "batch-07", "batch-08"), manualSorted.take(8).map { it.id })

        val addedSorted = WalletCardRules.sorted(cards, "addedTime")
        assertEquals("batch-25", addedSorted.first().id)
        assertEquals("batch-09", addedSorted.last().id)

        val countrySorted = WalletCardRules.sorted(cards, "country-asc")
        assertEquals("中国", countrySorted.first().country)
        assertTrue(countrySorted.takeLast(3).all { it.country.isEmpty() })

        val feeSorted = WalletCardRules.sorted(cards, "fee-desc")
        assertEquals("batch-05", feeSorted.first().id) // 6800
        val zeroTailIds = feeSorted.takeLast(12).map { it.id }.toSet()
        assertTrue("Lifetime-free ('3') nominal 1800 must sort as 0", "batch-09" in zeroTailIds && "batch-12" in zeroTailIds)
        assertTrue("Debit nominal 140 must sort as 0", "batch-20" in zeroTailIds)

        val expiryAsc = WalletCardRules.sorted(cards, "expiry-asc")
        val expiryDesc = WalletCardRules.sorted(cards, "expiry-desc")
        assertEquals("batch-06", expiryAsc.first().id) // 01/27
        assertEquals("batch-07", expiryDesc.first().id) // 06/33
        assertTrue(expiryAsc.takeLast(3).all { it.valid.isEmpty() })
        assertTrue(expiryDesc.takeLast(3).all { it.valid.isEmpty() })

        DatabaseHelper(context).use { db -> cards.forEach(db::saveCard) }
        ThemeManager.setThemeMode(context, AppThemeMode.LIGHT)
        SecurityLockManager.init(context)
        SyncCoordinator.initLocalData(context)
        compose.waitUntil(timeoutMillis = 10_000) {
            SyncCoordinator.localDataState.value == LocalCardLoadState.READY
        }

        var darkState by mutableStateOf(false)
        compose.setContent {
            CreditCardTheme(darkState) {
                MainScreen(onItemClick = {})
            }
        }

        // 1. 25-card Apple Wallet Stack: tap batch-02 (Chase Sapphire Reserve with custom Front/Back photos) in stack to expand
        compose.onNodeWithTag("wallet_initial_scan_filter").assertIsDisplayed()
        compose.onNodeWithTag("wallet_card_batch-02").performClick()
        compose.waitForIdle()
        capture("batch25-stack-front-light")

        // 2. Flip batch-02 in Dark theme to show custom rendered Back specimen image
        darkState = true
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_card_flip_btn").performClick()
        compose.waitForIdle()
        capture("batch25-stack-back-dark")

        // 3. Switch to Annual Fee High->Low + Compact List view in Light theme
        darkState = false
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_manage_button").performClick()
        compose.onNodeWithTag("sheet_sort_fee-desc").performClick()
        compose.onNodeWithTag("wallet_manage_button").performClick()
        compose.onNodeWithTag("sheet_display_list").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_list_batch-05").assertIsDisplayed()
        capture("batch25-sort-fee-list-light")

        // 4. Switch back to Stack + tap "初始扫描 4" filter chip
        compose.onNodeWithTag("wallet_manage_button").performClick()
        compose.onNodeWithTag("sheet_display_stack").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_initial_scan_filter").performClick()
        compose.waitForIdle()
        Thread.sleep(90)
        compose.waitForIdle()
        compose.onNodeWithTag("wallet_card_batch-22").assertIsDisplayed()
        capture("batch25-initial-scan-4-light")
    }

    private fun luhnPan(prefix: String, length: Int): String {
        val body = prefix.filter(Char::isDigit).padEnd(length - 1, '0').take(length - 1)
        var sum = 0
        for (i in body.indices) {
            var d = body[body.length - 1 - i] - '0'
            if (i % 2 == 0) {
                d *= 2
                if (d > 9) d -= 9
            }
            sum += d
        }
        val check = (10 - (sum % 10)) % 10
        return body + ('0' + check)
    }

    private fun renderCardSpecimenAsset(
        title: String,
        subtitle: String,
        side: String,
        c1: Int,
        c2: Int,
        scanLowRes: Boolean = false
    ): com.example.creditcard.data.CardImageAsset {
        val bmp = Bitmap.createBitmap(720, 454, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        paint.shader = android.graphics.LinearGradient(
            0f, 0f, 720f, 454f, c1, c2, android.graphics.Shader.TileMode.CLAMP
        )
        canvas.drawRect(0f, 0f, 720f, 454f, paint)
        paint.shader = null
        if (side == "back") {
            paint.color = android.graphics.Color.rgb(18, 22, 30)
            canvas.drawRect(0f, 48f, 720f, 126f, paint)
            paint.color = android.graphics.Color.rgb(236, 240, 246)
            canvas.drawRoundRect(48f, 168f, 520f, 236f, 10f, 10f, paint)
            paint.color = android.graphics.Color.WHITE
            canvas.drawRoundRect(520f, 168f, 654f, 236f, 10f, 10f, paint)
            paint.color = android.graphics.Color.rgb(30, 41, 59)
            paint.textSize = 26f
            paint.isFakeBoldText = true
            canvas.drawText("CVV 889", 538f, 212f, paint)
            paint.color = android.graphics.Color.argb(225, 255, 255, 255)
            paint.textSize = 24f
            canvas.drawText("CUSTOM CROPPED BACK · $title", 48f, 386f, paint)
        } else {
            paint.color = android.graphics.Color.rgb(232, 198, 116)
            canvas.drawRoundRect(54f, 172f, 146f, 238f, 12f, 12f, paint)
            paint.color = android.graphics.Color.WHITE
            paint.isFakeBoldText = true
            paint.textSize = 30f
            canvas.drawText(title, 54f, 86f, paint)
            paint.isFakeBoldText = false
            paint.textSize = 22f
            canvas.drawText(subtitle, 54f, 124f, paint)
            paint.textSize = 26f
            canvas.drawText(if (scanLowRes) "INITIAL SCAN SNAPSHOT 720P" else "CUSTOM CROPPED FRONT · 1.586:1", 54f, 360f, paint)
        }
        val asset = if (scanLowRes) {
            checkNotNull(CardImageCodec.encodeScanSnapshot(bmp, side = "front"))
        } else {
            checkNotNull(CardImageCodec.fromBitmap(bitmap = bmp, source = "cropped", name = "card_${side}.jpg", side = side))
        }
        bmp.recycle()
        return asset
    }

    private fun buildSynthetic25BatchCards(): List<SharedCard> {
        val f1 = renderCardSpecimenAsset("招行百夫长白金", "CMB AMEX PLATINUM", "front", android.graphics.Color.rgb(44, 62, 95), android.graphics.Color.rgb(20, 29, 49))
        val b1 = renderCardSpecimenAsset("招行百夫长白金", "CMB AMEX PLATINUM", "back", android.graphics.Color.rgb(34, 49, 78), android.graphics.Color.rgb(15, 23, 38))
        val f2 = renderCardSpecimenAsset("CHASE SAPPHIRE", "RESERVE VISA INFINITE", "front", android.graphics.Color.rgb(18, 56, 116), android.graphics.Color.rgb(10, 28, 66))
        val b2 = renderCardSpecimenAsset("CHASE SAPPHIRE", "RESERVE VISA INFINITE", "back", android.graphics.Color.rgb(15, 45, 96), android.graphics.Color.rgb(9, 22, 52))
        val f3 = renderCardSpecimenAsset("HSBC PREMIER", "WORLD ELITE MASTERCARD", "front", android.graphics.Color.rgb(138, 24, 38), android.graphics.Color.rgb(54, 14, 22))
        val b3 = renderCardSpecimenAsset("HSBC PREMIER", "WORLD ELITE MASTERCARD", "back", android.graphics.Color.rgb(110, 20, 32), android.graphics.Color.rgb(42, 12, 18))
        val f4 = renderCardSpecimenAsset("SMBC OLIVE", "PLATINUM JCB", "front", android.graphics.Color.rgb(24, 88, 66), android.graphics.Color.rgb(13, 46, 35))
        val b4 = renderCardSpecimenAsset("SMBC OLIVE", "PLATINUM JCB", "back", android.graphics.Color.rgb(20, 72, 54), android.graphics.Color.rgb(10, 38, 29))

        val s1 = renderCardSpecimenAsset("UNIDENTIFIED MC", "SCAN DRAFT #1", "front", android.graphics.Color.rgb(56, 68, 89), android.graphics.Color.rgb(28, 36, 48), scanLowRes = true)
        val s2 = renderCardSpecimenAsset("CITI VISA DRAFT", "SCAN DRAFT #2", "front", android.graphics.Color.rgb(32, 74, 118), android.graphics.Color.rgb(18, 42, 68), scanLowRes = true)
        val s3 = renderCardSpecimenAsset("JCB DEBIT DRAFT", "SCAN DRAFT #3", "front", android.graphics.Color.rgb(66, 58, 92), android.graphics.Color.rgb(34, 29, 52), scanLowRes = true)
        val s4 = renderCardSpecimenAsset("SMBC VISA DRAFT", "SCAN DRAFT #4", "front", android.graphics.Color.rgb(38, 82, 72), android.graphics.Color.rgb(20, 44, 38), scanLowRes = true)

        return listOf(
            SharedCard(id = "batch-01", cardCategory = "credit", country = "中国", bank = "招商银行", alias = "百夫长白金卡", level = "美国运通-白金卡", cardNumber = luhnPan("37828200100010", 15), cvv = "8123", valid = "09/29", limit = 150000.0, type = "CNY", isSharedLimit = true, annualFee = 3600.0, isQualified = "2", isFavorite = true, sortOrder = 0, createdAt = 1739577600000L, lastModifyTime = 1766000001000L, cardImages = listOf(f1, b1)),
            SharedCard(id = "batch-02", cardCategory = "credit", country = "美国", bank = "摩根大通银行", alias = "Sapphire Reserve", level = "Visa-无限卡", cardNumber = luhnPan("411111002000200", 16), cvv = "412", valid = "11/28", limit = 35000.0, type = "USD", isSharedLimit = false, annualFee = 950.0, isQualified = "2", isFavorite = true, sortOrder = 1, createdAt = 1744675200000L, lastModifyTime = 1766000002000L, cardImages = listOf(f2, b2)),
            SharedCard(id = "batch-03", cardCategory = "credit", country = "香港特别行政区", bank = "汇丰银行", alias = "卓越理财万事达", level = "万事达-世界之极卡", cardNumber = luhnPan("541275003000300", 16), cvv = "519", valid = "08/30", limit = 200000.0, type = "HKD", isSharedLimit = true, annualFee = 550.0, isQualified = "1", isFavorite = true, sortOrder = 2, createdAt = 1749945600000L, lastModifyTime = 1766000003000L, cardImages = listOf(f3, b3)),
            SharedCard(id = "batch-04", cardCategory = "credit", country = "日本", bank = "三井住友银行", alias = "Olive Platinum", level = "JCB-白金卡", cardNumber = luhnPan("353011004000400", 16), cvv = "604", valid = "05/27", limit = 3000000.0, type = "JPY", isSharedLimit = false, annualFee = 550.0, isQualified = "1", isFavorite = false, sortOrder = 3, createdAt = 1755216000000L, lastModifyTime = 1766000004000L, cardImages = listOf(f4, b4)),
            SharedCard(id = "batch-05", cardCategory = "credit", country = "美国", bank = "美国运通", alias = "Centurion 百夫长黑金", level = "美国运通-黑金卡", cardNumber = luhnPan("37144900500050", 15), cvv = "9901", valid = "12/31", limit = 100000.0, type = "USD", isSharedLimit = false, annualFee = 6800.0, isQualified = "2", isFavorite = true, sortOrder = 4, createdAt = 1726358400000L, lastModifyTime = 1766000005000L),
            SharedCard(id = "batch-06", cardCategory = "credit", country = "中国", bank = "工商银行", alias = "牡丹超惠真金白金", level = "银联-白金卡", cardNumber = luhnPan("622588006000600", 16), cvv = "308", valid = "01/27", limit = 100000.0, type = "CNY", isSharedLimit = true, annualFee = 2000.0, isQualified = "1", isFavorite = true, sortOrder = 5, createdAt = 1715731200000L, lastModifyTime = 1766000006000L),
            SharedCard(id = "batch-07", cardCategory = "credit", country = "新加坡", bank = "星展银行", alias = "DBS Altitude Visa", level = "Visa-御玺卡", cardNumber = luhnPan("453201007000700", 16), cvv = "741", valid = "06/33", limit = 28000.0, type = "SGD", isSharedLimit = false, annualFee = 200.0, isQualified = "1", isFavorite = false, sortOrder = 6, createdAt = 1766534400000L, lastModifyTime = 1766000007000L),
            SharedCard(id = "batch-08", cardCategory = "credit", country = "英国", bank = "巴克莱银行", alias = "Barclaycard Avios", level = "万事达-世界卡", cardNumber = luhnPan("524368008000800", 16), cvv = "285", valid = "04/29", limit = 18000.0, type = "GBP", isSharedLimit = false, annualFee = 240.0, isQualified = "2", isFavorite = false, sortOrder = 7, createdAt = 1731628800000L, lastModifyTime = 1766000008000L),
            SharedCard(id = "batch-09", cardCategory = "credit", country = "中国", bank = "中国银行", alias = "长城卓隽留学白金", level = "Visa-白金卡", cardNumber = luhnPan("411111009000900", 16), cvv = "119", valid = "10/29", limit = 80000.0, type = "CNY", isSharedLimit = true, annualFee = 1800.0, isQualified = "3", sortOrder = null, createdAt = null, lastModifyTime = 1705276800000L),
            SharedCard(id = "batch-10", cardCategory = "credit", country = "中国", bank = "建设银行", alias = "大山白尊享白金", level = "银联-白金卡", cardNumber = luhnPan("622588010001000", 16), cvv = "223", valid = "07/28", limit = 120000.0, type = "CNY", isSharedLimit = true, annualFee = 1800.0, isQualified = "1", sortOrder = null, createdAt = 1721001600000L, lastModifyTime = 1765000010000L),
            SharedCard(id = "batch-11", cardCategory = "credit", country = "中国", bank = "招商银行", alias = "经典版白金卡", level = "银联-白金卡", cardNumber = luhnPan("622588011001100", 16), cvv = "334", valid = "03/29", limit = 150000.0, type = "CNY", isSharedLimit = true, annualFee = 3600.0, isQualified = "1", sortOrder = null, createdAt = null, lastModifyTime = 1707955200000L),
            SharedCard(id = "batch-12", cardCategory = "credit", country = "中国", bank = "平安银行", alias = "平安Safari精英白", level = "万事达-白金卡", cardNumber = luhnPan("541275012001200", 16), cvv = "445", valid = "12/28", limit = 90000.0, type = "CNY", isSharedLimit = true, annualFee = 1800.0, isQualified = "3", sortOrder = null, createdAt = 1734220800000L, lastModifyTime = 1765000012000L),
            SharedCard(id = "batch-13", cardCategory = "credit", country = "中国", bank = "中信银行", alias = "万豪旅享家精逸白", level = "银联-白金卡", cardNumber = luhnPan("622588013001300", 16), cvv = "556", valid = "08/29", limit = 85000.0, type = "CNY", isSharedLimit = true, annualFee = 980.0, isQualified = "2", sortOrder = null, createdAt = 1736899200000L, lastModifyTime = 1765000013000L),
            SharedCard(id = "batch-14", cardCategory = "credit", country = "美国", bank = "Capital One", alias = "Venture X Rewards", level = "Visa-无限卡", cardNumber = luhnPan("453201014001400", 16), cvv = "667", valid = "06/30", limit = 30000.0, type = "USD", isSharedLimit = false, annualFee = 395.0, isQualified = "1", sortOrder = null, createdAt = 1742083200000L, lastModifyTime = 1765000014000L),
            SharedCard(id = "batch-15", cardCategory = "credit", country = "美国", bank = "Discover Bank", alias = "Discover it Cash Back", level = "", cardNumber = luhnPan("601100015001500", 16), cvv = "778", valid = "02/30", limit = 16000.0, type = "USD", isSharedLimit = false, annualFee = 0.0, isQualified = "3", sortOrder = null, createdAt = 1747267200000L, lastModifyTime = 1765000015000L),
            SharedCard(id = "batch-16", cardCategory = "credit", country = "美国", bank = "花旗银行", alias = "Citi Prestige Diners", level = "", cardNumber = luhnPan("3612340160016", 14), cvv = "889", valid = "09/28", limit = 25000.0, type = "USD", isSharedLimit = false, annualFee = 495.0, isQualified = "2", sortOrder = null, createdAt = null, lastModifyTime = 1710460800000L),
            SharedCard(id = "batch-17", cardCategory = "credit", country = "香港特别行政区", bank = "汇丰银行", alias = "汇丰 Red 信用卡", level = "万事达-世界卡", cardNumber = luhnPan("541275017001700", 16), cvv = "901", valid = "11/30", limit = 200000.0, type = "HKD", isSharedLimit = true, annualFee = 0.0, isQualified = "3", sortOrder = null, createdAt = 1752537600000L, lastModifyTime = 1765000017000L),
            SharedCard(id = "batch-18", cardCategory = "debit", country = "中国", bank = "招商银行", alias = "一卡通金葵花储蓄卡", level = "银联-白金卡", cardNumber = luhnPan("622202018001800180", 19), cvv = "", valid = "12/32", type = "CNY", annualFee = 0.0, sortOrder = null, createdAt = 1718409600000L, lastModifyTime = 1765000018000L),
            SharedCard(id = "batch-19", cardCategory = "debit", country = "香港特别行政区", bank = "中银香港", alias = "大湾区开户提款卡", level = "银联-金卡", cardNumber = luhnPan("622588019001900", 16), cvv = "", valid = "05/31", type = "HKD", annualFee = 0.0, sortOrder = null, createdAt = 1757894400000L, lastModifyTime = 1765000019000L),
            SharedCard(id = "batch-20", cardCategory = "debit", country = "英国", bank = "Revolut", alias = "Revolut Metal Debit", level = "Visa-白金卡", cardNumber = luhnPan("411111020002000", 16), cvv = "312", valid = "03/31", type = "GBP", annualFee = 140.0, sortOrder = null, createdAt = 1760486400000L, lastModifyTime = 1765000020000L),
            SharedCard(id = "batch-21", cardCategory = "debit", country = "新加坡", bank = "星展银行", alias = "DBS Multiplier Debit", level = "万事达-白金卡", cardNumber = luhnPan("524368021002100", 16), cvv = "423", valid = "10/31", type = "SGD", annualFee = 0.0, sortOrder = null, createdAt = 1763164800000L, lastModifyTime = 1765000021000L),
            SharedCard(id = "batch-22", cardCategory = "credit", country = "", bank = "", alias = "", level = "", cardNumber = luhnPan("541275022002200", 16), cvv = "618", valid = "", type = "SGD", sortOrder = null, createdAt = 1798100022000L, lastModifyTime = 1798100022000L, isInitialScan = true, cardImages = listOf(s1)),
            SharedCard(id = "batch-23", cardCategory = "credit", country = "", bank = "花旗银行", alias = "", level = "", cardNumber = luhnPan("453201023002300", 16), cvv = "", valid = "", type = "USD", sortOrder = null, createdAt = 1798100023000L, lastModifyTime = 1798100023000L, isInitialScan = true, cardImages = listOf(s2)),
            SharedCard(id = "batch-24", cardCategory = "debit", country = "", bank = "", alias = "", level = "", cardNumber = luhnPan("356600024002400", 16), cvv = "", valid = "07/29", type = "JPY", sortOrder = null, createdAt = 1798100024000L, lastModifyTime = 1798100024000L, isInitialScan = true, cardImages = listOf(s3)),
            SharedCard(id = "batch-25", cardCategory = "debit", country = "日本", bank = "三井住友银行", alias = "", level = "", cardNumber = luhnPan("411111025002500", 16), cvv = "", valid = "", type = "JPY", sortOrder = null, createdAt = 1798100025000L, lastModifyTime = 1798100025000L, isInitialScan = true, cardImages = listOf(s4))
        )
    }

    private fun capture(name: String) {
        compose.waitForIdle()
        compose.runOnIdle {
            val view = compose.activity.window.decorView
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            view.draw(Canvas(bitmap))
            val folder = File("build/outputs/ui-review").apply { mkdirs() }
            File(folder, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
    }
}
