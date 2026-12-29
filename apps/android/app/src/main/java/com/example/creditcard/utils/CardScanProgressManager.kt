package com.example.creditcard.utils

import com.example.creditcard.data.CardImageAsset

/**
 * 全局银行卡扫描与重名拦截流转进度管理器
 * 用于管理“扫描 -> 重名比对 -> 查看详情 -> 引导继续/返回”全链路状态共享与决策传递
 */
object CardScanProgressManager {
    var pendingScanCardNumber: String? = null
    var pendingScanValid: String? = null
    var pendingScanBank: String? = null
    var pendingScanCountry: String? = null
    var pendingScanCurrency: String? = null
    var pendingScanImagePath: String? = null
    var pendingScanImageAsset: CardImageAsset? = null

    var scanSource: String = "NFC"
    var isPendingScan: Boolean = false
    var isRejectedFromDetail: Boolean = false

    fun startPending(
        number: String,
        valid: String,
        imagePath: String?,
        source: String,
        bank: String = "",
        country: String = "",
        currency: String = "",
        imageAsset: CardImageAsset? = null
    ) {
        pendingScanCardNumber = number
        pendingScanValid = valid
        pendingScanBank = bank
        pendingScanCountry = country
        pendingScanCurrency = currency
        pendingScanImagePath = imagePath
        pendingScanImageAsset = imageAsset
        scanSource = source
        isPendingScan = true
        isRejectedFromDetail = false
    }

    fun clear() {
        pendingScanCardNumber = null
        pendingScanValid = null
        pendingScanBank = null
        pendingScanCountry = null
        pendingScanCurrency = null
        pendingScanImagePath = null
        pendingScanImageAsset = null
        isPendingScan = false
        isRejectedFromDetail = false
    }
}
