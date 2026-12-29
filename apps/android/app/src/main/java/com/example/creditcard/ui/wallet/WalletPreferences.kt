package com.example.creditcard.ui.wallet

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext

/** 移动端本地卡片展示模式偏好（纯本机展示状态，绝不改动 SharedCard 或 lastModifyTime）。 */
internal enum class WalletDisplayMode(val storedValue: String) {
    STACK("stack"),       // Apple Wallet 堆叠卡包（移动端默认卡面展示）
    EXPANDED("expanded"), // 平铺完整卡面
    LIST("list");         // 紧凑列表

    companion object {
        fun from(value: String?, legacyIsList: Boolean): WalletDisplayMode {
            return entries.firstOrNull { it.storedValue == value }
                ?: if (legacyIsList) LIST else STACK
        }
    }
}

/** 三项独立卡片提醒开关（仅本地偏好，不写入 SyncV4 云端数据）。 */
internal data class ReminderPreferences(
    val bill: Boolean = false,
    val annual: Boolean = true,
    val expiry: Boolean = true
) {
    val anyEnabled: Boolean get() = bill || annual || expiry
}

/** Presentation preferences only: never changes card timestamps or the shared SyncV4 schema. */
internal data class WalletPreferenceState(
    val displayMode: WalletDisplayMode = WalletDisplayMode.STACK,
    val isList: Boolean = false,
    val favoritesOnly: Boolean = false,
    val showCardChip: Boolean = true,
    val startupReminderPopupEnabled: Boolean = false,
    val reminderBillEnabled: Boolean = false,
    val reminderAnnualEnabled: Boolean = true,
    val reminderExpiryEnabled: Boolean = true
) {
    val reminders: ReminderPreferences
        get() = ReminderPreferences(
            bill = reminderBillEnabled,
            annual = reminderAnnualEnabled,
            expiry = reminderExpiryEnabled
        )
}

internal class WalletPreferences(private val preferences: SharedPreferences) {
    var state by mutableStateOf(read())
        private set

    private fun read(): WalletPreferenceState {
        val reminders = readReminderPreferences(preferences)
        val legacyIsList = preferences.getBoolean(LIST_KEY, false)
        val mode = WalletDisplayMode.from(
            value = if (preferences.contains(DISPLAY_MODE_KEY)) preferences.getString(DISPLAY_MODE_KEY, null) else null,
            legacyIsList = legacyIsList
        )
        return WalletPreferenceState(
            displayMode = mode,
            isList = mode == WalletDisplayMode.LIST,
            favoritesOnly = preferences.getBoolean(ONLY_FAVORITES_KEY, false),
            showCardChip = preferences.getBoolean(SHOW_CARD_CHIP_KEY, true),
            startupReminderPopupEnabled = preferences.getBoolean(STARTUP_REMINDER_POPUP_KEY, false),
            reminderBillEnabled = reminders.bill,
            reminderAnnualEnabled = reminders.annual,
            reminderExpiryEnabled = reminders.expiry
        )
    }

    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == null ||
            key == DISPLAY_MODE_KEY ||
            key == LIST_KEY ||
            key == ONLY_FAVORITES_KEY ||
            key == SHOW_CARD_CHIP_KEY ||
            key == STARTUP_REMINDER_POPUP_KEY ||
            key == REMINDER_BILL_KEY ||
            key == REMINDER_ANNUAL_KEY ||
            key == REMINDER_EXPIRY_KEY
        ) {
            state = read()
        }
    }

    fun start() {
        preferences.registerOnSharedPreferenceChangeListener(listener)
        state = read()
    }

    fun stop() = preferences.unregisterOnSharedPreferenceChangeListener(listener)

    fun setFavoritesOnly(value: Boolean) {
        preferences.edit().putBoolean(ONLY_FAVORITES_KEY, value).apply()
        state = read()
    }

    fun setDisplayMode(mode: WalletDisplayMode) {
        preferences.edit()
            .putString(DISPLAY_MODE_KEY, mode.storedValue)
            .putBoolean(LIST_KEY, mode == WalletDisplayMode.LIST)
            .apply()
        state = read()
    }

    fun setListMode(isList: Boolean) {
        val nextMode = if (isList) {
            WalletDisplayMode.LIST
        } else {
            if (state.displayMode == WalletDisplayMode.EXPANDED) WalletDisplayMode.EXPANDED else WalletDisplayMode.STACK
        }
        setDisplayMode(nextMode)
    }

    fun setShowCardChip(show: Boolean) {
        preferences.edit().putBoolean(SHOW_CARD_CHIP_KEY, show).apply()
        state = read()
    }

    fun setStartupReminderPopupEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(STARTUP_REMINDER_POPUP_KEY, enabled).apply()
        state = read()
    }

    fun setReminderBillEnabled(enabled: Boolean) {
        val current = readReminderPreferences(preferences)
        setReminderPreferences(current.copy(bill = enabled))
    }

    fun setReminderAnnualEnabled(enabled: Boolean) {
        val current = readReminderPreferences(preferences)
        setReminderPreferences(current.copy(annual = enabled))
    }

    fun setReminderExpiryEnabled(enabled: Boolean) {
        val current = readReminderPreferences(preferences)
        setReminderPreferences(current.copy(expiry = enabled))
    }

    fun setReminderPreferences(reminders: ReminderPreferences) {
        preferences.edit()
            .putBoolean(REMINDER_BILL_KEY, reminders.bill)
            .putBoolean(REMINDER_ANNUAL_KEY, reminders.annual)
            .putBoolean(REMINDER_EXPIRY_KEY, reminders.expiry)
            .apply()
        state = read()
    }

    companion object {
        const val ONLY_FAVORITES_KEY = "wallet_favorites_only"
        const val FILE = "card_list_preferences"
        const val LIST_KEY = "card_is_compact_view"
        const val DISPLAY_MODE_KEY = "wallet_display_mode_v2"
        const val SHOW_CARD_CHIP_KEY = "wallet_show_card_chip"
        const val STARTUP_REMINDER_POPUP_KEY = "wallet_startup_reminder_popup_v1"
        const val REMINDER_BILL_KEY = "wallet_reminder_bill_v1"
        const val REMINDER_ANNUAL_KEY = "wallet_reminder_annual_v1"
        const val REMINDER_EXPIRY_KEY = "wallet_reminder_expiry_v1"

        fun readReminderPreferences(context: Context): ReminderPreferences {
            val prefs = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)
            return readReminderPreferences(prefs)
        }

        fun readReminderPreferences(preferences: SharedPreferences): ReminderPreferences {
            val hasNew = preferences.contains(REMINDER_BILL_KEY) ||
                preferences.contains(REMINDER_ANNUAL_KEY) ||
                preferences.contains(REMINDER_EXPIRY_KEY)
            if (!hasNew &&
                preferences.contains(STARTUP_REMINDER_POPUP_KEY) &&
                !preferences.getBoolean(STARTUP_REMINDER_POPUP_KEY, false)
            ) {
                return ReminderPreferences(bill = false, annual = false, expiry = false)
            }
            return ReminderPreferences(
                bill = if (preferences.contains(REMINDER_BILL_KEY)) preferences.getBoolean(REMINDER_BILL_KEY, false) else false,
                annual = if (preferences.contains(REMINDER_ANNUAL_KEY)) preferences.getBoolean(REMINDER_ANNUAL_KEY, true) else true,
                expiry = if (preferences.contains(REMINDER_EXPIRY_KEY)) preferences.getBoolean(REMINDER_EXPIRY_KEY, true) else true
            )
        }
    }
}

@Composable
internal fun rememberWalletPreferences(): WalletPreferences {
    val context = LocalContext.current.applicationContext
    val preferences = remember(context) {
        WalletPreferences(context.getSharedPreferences(WalletPreferences.FILE, Context.MODE_PRIVATE))
    }
    DisposableEffect(preferences) {
        preferences.start()
        onDispose { preferences.stop() }
    }
    return preferences
}
