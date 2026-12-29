package com.example.creditcard.ui.wallet

import android.graphics.Bitmap
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.creditcard.R
import com.example.creditcard.data.SharedCard
import com.example.creditcard.utils.CardImageCodec
import com.example.creditcard.utils.WalletFormatters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 单按钮视图切换（卡面 <-> 简洁列表），更节省移动端横向空间。 */
@Composable
internal fun WalletViewModeButton(
    isList: Boolean,
    onToggle: (Boolean) -> Unit,
    modifier: Modifier = Modifier
) {
    Surface(
        onClick = { onToggle(!isList) },
        modifier = modifier
            .size(34.dp)
            .semantics { selected = isList }
            .testTag(if (isList) "wallet_mode_cards" else "wallet_mode_list"),
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
    ) {
        Box(contentAlignment = Alignment.Center) {
            Icon(
                imageVector = if (isList) Icons.Rounded.CreditCard else Icons.AutoMirrored.Rounded.FormatListBulleted,
                contentDescription = stringResource(if (isList) R.string.wallet_mode_cards else R.string.wallet_mode_list),
                modifier = Modifier.size(17.dp),
                tint = MaterialTheme.colorScheme.onSurface
            )
        }
    }
}

@Composable
internal fun WalletFavoritesChip(
    selected: Boolean,
    count: Int,
    onSelectedChange: (Boolean) -> Unit
) {
    Surface(
        onClick = { onSelectedChange(!selected) },
        modifier = Modifier
            .height(34.dp)
            .semantics { this.selected = selected }
            .testTag("wallet_favorites_filter"),
        shape = CircleShape,
        color = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surface,
        border = BorderStroke(
            1.dp,
            if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant
        )
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            Icon(
                imageVector = if (selected) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                contentDescription = stringResource(R.string.wallet_favorites_count, count),
                modifier = Modifier.size(15.dp),
                tint = if (selected) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                text = count.toString(),
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Medium,
                color = if (selected) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1
            )
        }
    }
}

/** 初始扫描快捷筛选胶囊（仅在卡包存在初始扫描卡片时嵌入单行筛选栏）。 */
@Composable
internal fun WalletInitialScanFilterChip(
    selected: Boolean,
    count: Int,
    onSelectedChange: (Boolean) -> Unit
) {
    val activeBg = Color(0xFFD97706)
    Surface(
        onClick = { onSelectedChange(!selected) },
        modifier = Modifier
            .height(34.dp)
            .semantics { this.selected = selected }
            .testTag("wallet_initial_scan_filter"),
        shape = CircleShape,
        color = if (selected) activeBg else activeBg.copy(alpha = 0.12f),
        border = BorderStroke(
            1.dp,
            if (selected) activeBg else activeBg.copy(alpha = 0.42f)
        )
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            Icon(
                imageVector = Icons.Rounded.DocumentScanner,
                contentDescription = null,
                modifier = Modifier.size(13.dp),
                tint = if (selected) Color.White else activeBg
            )
            Text(
                text = stringResource(R.string.wallet_initial_scan_filter, count),
                style = MaterialTheme.typography.labelMedium,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                color = if (selected) Color.White else activeBg,
                maxLines = 1
            )
        }
    }
}

@Composable
internal fun WalletInitialScanBadge(
    onCard: Boolean,
    modifier: Modifier = Modifier
) {
    val bg = if (onCard) Color(0xE6F59E0B) else Color(0x24D97706)
    val fg = if (onCard) Color(0xFF1C1917) else Color(0xFFD97706)
    Surface(
        modifier = modifier.testTag("wallet_initial_scan_badge"),
        shape = CircleShape,
        color = bg,
        border = if (onCard) null else BorderStroke(0.8.dp, Color(0x66D97706))
    ) {
        Text(
            text = stringResource(R.string.wallet_initial_scan_badge),
            style = MaterialTheme.typography.labelSmall,
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            color = fg,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
        )
    }
}

@Composable
internal fun WalletFavoriteButton(
    favorite: Boolean,
    cardName: String,
    onClick: () -> Unit,
    onCard: Boolean = false
) {
    IconToggleButton(
        checked = favorite,
        onCheckedChange = { onClick() },
        modifier = Modifier.size(40.dp),
        colors = IconButtonDefaults.iconToggleButtonColors(
            contentColor = if (onCard) Color.White.copy(alpha = 0.82f) else MaterialTheme.colorScheme.onSurfaceVariant,
            checkedContentColor = if (onCard) Color(0xFFFDE047) else Color(0xFFEAB308)
        )
    ) {
        Icon(
            imageVector = if (favorite) Icons.Rounded.Star else Icons.Rounded.StarBorder,
            contentDescription = stringResource(
                if (favorite) R.string.wallet_remove_favorite else R.string.wallet_add_favorite,
                cardName
            ),
            modifier = Modifier.size(19.dp)
        )
    }
}

@Composable
internal fun WalletBankLogo(
    logo: WalletIssuerLogo?,
    name: String,
    onCard: Boolean,
    width: Dp = 36.dp,
    height: Dp = 30.dp
) {
    val lightMark = onCard || MaterialTheme.colorScheme.surface.luminance() < 0.3f
    Box(Modifier.width(width).height(height), contentAlignment = Alignment.Center) {
        if (logo != null) {
            Image(
                painter = painterResource(if (lightMark) logo.cardDrawable else logo.drawable),
                contentDescription = name,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Fit
            )
        } else {
            Icon(
                imageVector = Icons.Rounded.CreditCard,
                contentDescription = stringResource(R.string.wallet_bank_fallback),
                modifier = Modifier.size(minOf(width, height) * 0.8f).testTag("wallet_bank_fallback"),
                tint = if (onCard) Color.White else MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
internal fun WalletNetworkLogo(
    network: WalletNetwork,
    onCard: Boolean = false,
    width: Dp = 44.dp,
    height: Dp = 24.dp
) {
    val lightMark = onCard || MaterialTheme.colorScheme.surface.luminance() < 0.3f
    val asset = WalletBrandAssets.network(network)
    Box(Modifier.width(width).height(height), contentAlignment = Alignment.Center) {
        if (asset != null) {
            Image(
                painter = painterResource(asset),
                contentDescription = network.label,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Fit,
                colorFilter = if (lightMark && network in listOf(WalletNetwork.VISA, WalletNetwork.AMEX)) {
                    ColorFilter.tint(Color.White)
                } else {
                    null
                }
            )
        } else {
            Icon(
                imageVector = Icons.Rounded.CreditCard,
                contentDescription = stringResource(R.string.wallet_network_unknown),
                modifier = Modifier.size(20.dp),
                tint = if (onCard) Color.White.copy(alpha = 0.7f) else MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

/**
 * 精致金属拉丝 EMV 6 触点芯片 + 非接闪付波纹微标。
 */
@Composable
internal fun WalletMetalEmvChip(
    platinum: Boolean = false,
    showContactless: Boolean = true,
    modifier: Modifier = Modifier
) {
    val stops = remember(platinum) {
        if (platinum) {
            listOf(Color(0xFFF8FAFC), Color(0xFFCBD5E1), Color(0xFFE2E8F0), Color(0xFF94A3B8))
        } else {
            listOf(Color(0xFFF5E6BA), Color(0xFFD6B668), Color(0xFFF0E1B2), Color(0xFFB38E40))
        }
    }
    val lineColor = if (platinum) Color(0x7A334155) else Color(0x7A5C4212)
    val rimColor = if (platinum) Color(0x99FFFFFF) else Color(0x99FFF4D2)

    Row(
        modifier = modifier.testTag("wallet_card_chip"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Canvas(
            modifier = Modifier
                .width(36.dp)
                .height(26.dp)
                .clip(RoundedCornerShape(5.dp))
                .background(Brush.linearGradient(stops))
                .border(0.8.dp, rimColor, RoundedCornerShape(5.dp))
        ) {
            val w = size.width
            val h = size.height
            val sw = 0.9.dp.toPx()

            drawLine(lineColor, Offset(w * 0.34f, 0f), Offset(w * 0.34f, h * 0.36f), sw)
            drawLine(lineColor, Offset(w * 0.34f, h * 0.64f), Offset(w * 0.34f, h), sw)
            drawLine(lineColor, Offset(w * 0.66f, 0f), Offset(w * 0.66f, h * 0.36f), sw)
            drawLine(lineColor, Offset(w * 0.66f, h * 0.64f), Offset(w * 0.66f, h), sw)

            drawLine(lineColor, Offset(0f, h * 0.36f), Offset(w * 0.40f, h * 0.36f), sw)
            drawLine(lineColor, Offset(0f, h * 0.64f), Offset(w * 0.40f, h * 0.64f), sw)
            drawLine(lineColor, Offset(w * 0.60f, h * 0.36f), Offset(w, h * 0.36f), sw)
            drawLine(lineColor, Offset(w * 0.60f, h * 0.64f), Offset(w, h * 0.64f), sw)

            drawRoundRect(
                color = Color.White.copy(alpha = 0.16f),
                topLeft = Offset(w * 0.40f, h * 0.28f),
                size = Size(w * 0.20f, h * 0.44f),
                cornerRadius = CornerRadius(2.5.dp.toPx(), 2.5.dp.toPx())
            )
            drawRoundRect(
                color = lineColor,
                topLeft = Offset(w * 0.40f, h * 0.28f),
                size = Size(w * 0.20f, h * 0.44f),
                cornerRadius = CornerRadius(2.5.dp.toPx(), 2.5.dp.toPx()),
                style = Stroke(width = sw)
            )
            drawLine(lineColor, Offset(w * 0.50f, 0f), Offset(w * 0.50f, h * 0.28f), sw * 0.9f)
            drawLine(lineColor, Offset(w * 0.50f, h * 0.72f), Offset(w * 0.50f, h), sw * 0.9f)
        }

        if (showContactless) {
            Canvas(modifier = Modifier.size(16.dp)) {
                val stroke = Stroke(width = 1.6.dp.toPx(), cap = StrokeCap.Round)
                val waveColor = Color.White.copy(alpha = 0.70f)
                val centerY = size.height / 2f
                listOf(0.26f, 0.46f, 0.68f).forEach { ratio ->
                    val r = size.width * ratio
                    drawArc(
                        color = waveColor,
                        startAngle = -38f,
                        sweepAngle = 76f,
                        useCenter = false,
                        topLeft = Offset(size.width * 0.14f - r, centerY - r),
                        size = Size(r * 2f, r * 2f),
                        style = stroke
                    )
                }
            }
        }
    }
}

@Composable
internal fun WalletCountdownRing(
    progress: Float,
    remainingSeconds: Int,
    color: Color,
    size: Dp = 20.dp
) {
    Box(modifier = Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val stroke = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round)
            val inset = 1.5.dp.toPx()
            val arcSize = Size(this.size.width - inset * 2, this.size.height - inset * 2)
            drawArc(
                color = color.copy(alpha = 0.24f),
                startAngle = 0f,
                sweepAngle = 360f,
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = stroke
            )
            drawArc(
                color = color,
                startAngle = -90f,
                sweepAngle = 360f * progress.coerceIn(0f, 1f),
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = stroke
            )
        }
        Text(
            text = remainingSeconds.coerceAtLeast(1).toString(),
            fontSize = 9.sp,
            fontWeight = FontWeight.Bold,
            color = color,
            maxLines = 1
        )
    }
}

@Composable
internal fun WalletAnimatedCountdownRing(
    remainingSeconds: Int,
    totalSeconds: Int = 5,
    color: Color,
    size: Dp = 20.dp
) {
    val targetFraction = (remainingSeconds.toFloat() / totalSeconds.coerceAtLeast(1).toFloat()).coerceIn(0f, 1f)
    val animatedProgress = animateFloatAsState(
        targetValue = targetFraction,
        animationSpec = tween(durationMillis = 300, easing = LinearEasing),
        label = "countdown_arc"
    )
    Box(modifier = Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val stroke = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round)
            val inset = 1.5.dp.toPx()
            val arcSize = Size(this.size.width - inset * 2, this.size.height - inset * 2)
            drawArc(
                color = color.copy(alpha = 0.24f),
                startAngle = 0f,
                sweepAngle = 360f,
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = stroke
            )
            drawArc(
                color = color,
                startAngle = -90f,
                sweepAngle = 360f * animatedProgress.value.coerceIn(0f, 1f),
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = stroke
            )
        }
        Text(
            text = remainingSeconds.coerceAtLeast(1).toString(),
            fontSize = 9.sp,
            fontWeight = FontWeight.Bold,
            color = color,
            maxLines = 1
        )
    }
}

/** Apple Wallet 实体层叠卡槽：下方卡片无缝衔接到当前卡面圆角底部，呈现真实皮夹抽卡景深。 */
private fun Modifier.walletStackOverlap(enabled: Boolean): Modifier = if (!enabled) this else layout { measurable, constraints ->
    val item = measurable.measure(constraints)
    layout(item.width, (item.height - 22.dp.roundToPx()).coerceAtLeast(0)) { item.placeRelative(0, 0) }
}

/**
 * Apple Card / Apple Wallet 质感实体卡面（支持堆叠露头、3D 正反面翻转、用户裁切正反面实拍图贴面与「初始扫描」徽章）。
 */
@Composable
internal fun WalletCardFace(
    card: SharedCard,
    favorite: Boolean,
    onFavoriteClick: () -> Unit,
    selectionMode: Boolean = false,
    selected: Boolean = false,
    collapsed: Boolean = false,
    showChip: Boolean = true,
    revealNumber: Boolean = false,
    showBackFace: Boolean = false,
    revealCvv: Boolean = false,
    reorderMode: Boolean = false,
    canMoveUp: Boolean = false,
    canMoveDown: Boolean = false,
    onMoveUp: () -> Unit = {},
    onMoveDown: () -> Unit = {},
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val issuer = remember(card.bank, card.country) { WalletLogoCatalog.match(card.bank, card.country) }
    val bank = remember(card.bank) { WalletBank.fromName(card.bank) }
    val network = remember(card.cardNumber, card.level) { WalletNetwork.fromCard(card.cardNumber, card.level) }
    val fallbackBankLabel = stringResource(
        if (card.isInitialScan) R.string.wallet_initial_scan_pending_bank else R.string.bank_unset
    )
    val bankName = card.bank.ifBlank { fallbackBankLabel }
    val cardName = card.alias.ifBlank { bankName }
    val category = stringResource(if (card.cardCategory == "debit") R.string.debit_cards else R.string.credit_cards)
    val accent = Color(issuer?.accent ?: bank.accent)
    val platinumChip = remember(accent) { accent.luminance() > 0.14f && accent.red - accent.blue < 0.18f }

    // Apple Card 风格多段拉丝金属高光渐变与玻璃倒角边框
    val metallicBrush = remember(accent) {
        Brush.linearGradient(
            colors = listOf(
                lerp(accent, Color.White, 0.18f),
                accent,
                lerp(accent, Color.Black, 0.16f),
                lerp(accent, Color.White, 0.08f)
            ),
            start = Offset(0f, 0f),
            end = Offset(900f, 620f)
        )
    }
    val rimBrush = remember {
        Brush.verticalGradient(
            listOf(
                Color.White.copy(alpha = 0.42f),
                Color.White.copy(alpha = 0.14f),
                Color.Black.copy(alpha = 0.18f)
            )
        )
    }
    val shape = RoundedCornerShape(
        topStart = 22.dp,
        topEnd = 22.dp,
        bottomStart = if (collapsed) 0.dp else 22.dp,
        bottomEnd = if (collapsed) 0.dp else 22.dp
    )
    val digits = remember(card.cardNumber) { card.cardNumber.filter { it in '0'..'9' } }
    val displayNumber = if (revealNumber && digits.isNotEmpty()) {
        WalletFormatters.formatSpacingCardNumber(digits, " ")
    } else {
        "••••  ••••  ${walletLastFour(card.cardNumber)}"
    }

    val frontAsset = remember(card.cardImages) { card.cardImages.firstOrNull { it.side == "front" } }
    val backAsset = remember(card.cardImages) { card.cardImages.firstOrNull { it.side == "back" } }
    val targetAsset = if (!collapsed && showBackFace) backAsset else if (!collapsed) frontAsset else null
    val customFaceBitmap by produceState<Bitmap?>(initialValue = null, targetAsset?.id, targetAsset?.data) {
        value = if (targetAsset == null) null else withContext(Dispatchers.Default) {
            CardImageCodec.decodeThumbnail(targetAsset, maxEdgePx = 1024)
        }
    }

    val flipRotation by animateFloatAsState(
        targetValue = if (!collapsed && showBackFace) 180f else 0f,
        animationSpec = tween(durationMillis = 360, easing = FastOutSlowInEasing),
        label = "card_face_flip"
    )
    val showingBackContent = flipRotation > 90f
    val density = LocalDensity.current.density

    Surface(
        onClick = onClick,
        modifier = modifier
            .fillMaxWidth()
            .walletStackOverlap(collapsed)
            .animateContentSize(
                animationSpec = spring(
                    dampingRatio = Spring.DampingRatioNoBouncy,
                    stiffness = Spring.StiffnessMediumLow
                )
            )
            .graphicsLayer {
                if (!collapsed && flipRotation > 0f) {
                    rotationY = flipRotation
                    cameraDistance = 14f * density
                }
            }
            .testTag("wallet_card_${card.id}")
            .semantics { if (selectionMode) this.selected = selected },
        shape = shape,
        color = Color.Transparent,
        contentColor = Color.White,
        shadowElevation = if (collapsed) 4.dp else 10.dp,
        border = if (selected) {
            BorderStroke(2.2.dp, MaterialTheme.colorScheme.primary)
        } else {
            BorderStroke(0.9.dp, rimBrush)
        }
    ) {
        BoxWithConstraints(
            Modifier
                .fillMaxWidth()
                .graphicsLayer {
                    if (showingBackContent) rotationY = 180f
                }
                .background(metallicBrush)
        ) {
            // Apple Card 钛金属斜向丝光与顶部漫反射光晕
            Canvas(Modifier.matchParentSize()) {
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(Color.White.copy(alpha = 0.24f), Color.Transparent),
                        center = Offset(size.width * 0.16f, size.height * 0.08f),
                        radius = size.width * 0.65f
                    ),
                    radius = size.width * 0.65f,
                    center = Offset(size.width * 0.16f, size.height * 0.08f)
                )
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(Color.White.copy(alpha = 0.14f), Color.Transparent),
                        center = Offset(size.width * 0.88f, size.height * 0.18f),
                        radius = size.width * 0.50f
                    ),
                    radius = size.width * 0.50f,
                    center = Offset(size.width * 0.88f, size.height * 0.18f)
                )
                drawLine(
                    color = Color.White.copy(alpha = 0.22f),
                    start = Offset(size.width * 0.05f, 1.dp.toPx()),
                    end = Offset(size.width * 0.95f, 1.dp.toPx()),
                    strokeWidth = 1.dp.toPx()
                )
            }

            val fontScale = LocalDensity.current.fontScale.coerceAtLeast(1f)
            val faceHeight = maxOf(maxWidth / 1.586f, (182f * fontScale).dp)

            if (!collapsed && showingBackContent) {
                // ================= 实体卡背面（用户裁切背面图 或 Apple Wallet 磁条签名背面） =================
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(faceHeight)
                ) {
                    val bmp = customFaceBitmap
                    if (bmp != null) {
                        Image(
                            bitmap = bmp.asImageBitmap(),
                            contentDescription = stringResource(R.string.wallet_card_face_back),
                            modifier = Modifier.fillMaxSize(),
                            contentScale = ContentScale.Crop
                        )
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(
                                    Brush.verticalGradient(
                                        listOf(
                                            Color.Black.copy(alpha = 0.22f),
                                            Color.Transparent,
                                            Color.Black.copy(alpha = 0.42f)
                                        )
                                    )
                                )
                        )
                        Row(
                            modifier = Modifier
                                .align(Alignment.BottomBetweenRowAlignment)
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = bankName,
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = Color.White
                            )
                            Surface(
                                shape = CircleShape,
                                color = Color.Black.copy(alpha = 0.52f)
                            ) {
                                Text(
                                    text = stringResource(R.string.wallet_card_face_back),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = Color.White,
                                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 3.dp)
                                )
                            }
                        }
                    } else {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(vertical = 16.dp)
                        ) {
                            Spacer(Modifier.height(6.dp))
                            // 高仿真哑光黑磁条
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(38.dp)
                                    .background(
                                        Brush.verticalGradient(
                                            listOf(Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF090D16))
                                        )
                                    )
                            )
                            Spacer(Modifier.height(16.dp))
                            // 签名条 + CVV 防窥核验框
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 18.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(34.dp)
                                        .clip(RoundedCornerShape(topStart = 6.dp, bottomStart = 6.dp))
                                        .background(
                                            Brush.horizontalGradient(
                                                listOf(Color(0xFFE2E8F0), Color(0xFFF8FAFC), Color(0xFFCBD5E1))
                                            )
                                        )
                                        .padding(horizontal = 10.dp),
                                    contentAlignment = Alignment.CenterStart
                                ) {
                                    Text(
                                        text = card.alias.ifBlank { bankName },
                                        style = MaterialTheme.typography.labelSmall,
                                        color = Color(0xFF475569),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                                Box(
                                    modifier = Modifier
                                        .height(34.dp)
                                        .clip(RoundedCornerShape(topEnd = 6.dp, bottomEnd = 6.dp))
                                        .background(Color.White)
                                        .padding(horizontal = 12.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    val cvvText = when {
                                        card.cvv.isBlank() -> "--"
                                        revealCvv -> card.cvv
                                        else -> "•••"
                                    }
                                    Text(
                                        text = "CVV $cvvText",
                                        fontFamily = FontFamily.Monospace,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = Color(0xFF0F172A)
                                    )
                                }
                            }
                            Spacer(Modifier.weight(1f))
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 18.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                val regionBadge = listOf(card.country.trim(), card.type.trim())
                                    .filter { it.isNotEmpty() }
                                    .joinToString(" · ")
                                    .ifEmpty { category }
                                Text(
                                    text = "$bankName · $regionBadge",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = Color.White.copy(alpha = 0.84f),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f, fill = false)
                                )
                                WalletNetworkLogo(network, onCard = true, width = 40.dp, height = 22.dp)
                            }
                        }
                    }
                }
            } else {
                // ================= 实体卡正面（用户裁切正面实拍图 或 矢量金属卡面） =================
                val frontBmp = if (!collapsed) customFaceBitmap else null
                if (frontBmp != null) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(faceHeight)
                    ) {
                        Image(
                            bitmap = frontBmp.asImageBitmap(),
                            contentDescription = cardName,
                            modifier = Modifier.fillMaxSize(),
                            contentScale = ContentScale.Crop
                        )
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(
                                    Brush.verticalGradient(
                                        listOf(
                                            Color.Black.copy(alpha = 0.34f),
                                            Color.Transparent,
                                            Color.Black.copy(alpha = 0.48f)
                                        )
                                    )
                                )
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 14.dp, end = 8.dp, top = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            if (card.isInitialScan) {
                                WalletInitialScanBadge(onCard = true)
                            }
                            Spacer(Modifier.weight(1f))
                            if (reorderMode) {
                                WalletReorderButtons(
                                    canMoveUp = canMoveUp,
                                    canMoveDown = canMoveDown,
                                    onMoveUp = onMoveUp,
                                    onMoveDown = onMoveDown,
                                    onCard = true
                                )
                            } else if (selectionMode) {
                                Icon(
                                    imageVector = if (selected) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
                                    contentDescription = stringResource(if (selected) R.string.selected else R.string.not_selected),
                                    modifier = Modifier.padding(10.dp).size(22.dp)
                                )
                            } else {
                                WalletFavoriteButton(favorite, cardName, onFavoriteClick, onCard = true)
                            }
                        }
                        Row(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = cardName,
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Text(
                                text = if (revealNumber && digits.isNotEmpty()) displayNumber else "•••• ${walletLastFour(card.cardNumber)}",
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.labelMedium,
                                color = Color.White.copy(alpha = 0.92f)
                            )
                        }
                    }
                } else {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .then(if (collapsed) Modifier else Modifier.height(faceHeight))
                            .padding(start = 16.dp, end = 10.dp, top = 12.dp, bottom = if (collapsed) 30.dp else 16.dp)
                    ) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            WalletBankLogo(issuer, bankName, onCard = true)
                            Spacer(Modifier.width(10.dp))
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Text(
                                        text = bankName,
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f, fill = false)
                                    )
                                    if (card.isInitialScan) {
                                        WalletInitialScanBadge(onCard = true)
                                    }
                                }
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        text = card.alias.ifBlank { category },
                                        modifier = Modifier.weight(1f, fill = false),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = Color.White.copy(alpha = 0.82f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    if (collapsed) {
                                        Text(
                                            text = " · ${walletLastFour(card.cardNumber)}",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = Color.White.copy(alpha = 0.82f),
                                            maxLines = 1,
                                            softWrap = false
                                        )
                                    }
                                }
                            }
                            Spacer(Modifier.width(6.dp))
                            WalletNetworkLogo(network, onCard = true)
                            when {
                                reorderMode -> {
                                    WalletReorderButtons(
                                        canMoveUp = canMoveUp,
                                        canMoveDown = canMoveDown,
                                        onMoveUp = onMoveUp,
                                        onMoveDown = onMoveDown,
                                        onCard = true
                                    )
                                }
                                selectionMode -> {
                                    Icon(
                                        imageVector = if (selected) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
                                        contentDescription = stringResource(if (selected) R.string.selected else R.string.not_selected),
                                        modifier = Modifier.padding(10.dp).size(22.dp)
                                    )
                                }
                                else -> {
                                    WalletFavoriteButton(favorite, cardName, onFavoriteClick, onCard = true)
                                }
                            }
                        }
                        if (!collapsed) {
                            Spacer(Modifier.weight(1f))
                            if (showChip) {
                                WalletMetalEmvChip(
                                    platinum = platinumChip,
                                    modifier = Modifier.padding(start = 2.dp, bottom = 10.dp)
                                )
                            }
                            Text(
                                text = displayNumber,
                                fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.Medium,
                                letterSpacing = if (revealNumber) 0.5.sp else 1.5.sp,
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(start = 2.dp, end = 6.dp)
                            )
                            Spacer(Modifier.weight(1f))
                            Row(
                                Modifier.fillMaxWidth().padding(start = 2.dp, end = 6.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                val metaLeft = listOfNotNull(
                                    category,
                                    card.country.trim().takeIf { it.isNotEmpty() }
                                ).joinToString(" · ")
                                Text(
                                    text = metaLeft,
                                    style = MaterialTheme.typography.labelMedium,
                                    color = Color.White.copy(alpha = 0.86f),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    text = stringResource(R.string.wallet_card_expiry_prefix, card.valid.ifBlank { "--/--" }),
                                    fontFamily = FontFamily.Monospace,
                                    style = MaterialTheme.typography.labelMedium,
                                    color = Color.White.copy(alpha = 0.88f)
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

private val Alignment.Companion.BottomBetweenRowAlignment: Alignment
    get() = Alignment.BottomCenter

/** Apple Wallet 展开态卡面底部快捷操作胶囊（正反面翻转 / 查看详情 / 编辑补全）。 */
@Composable
internal fun WalletExpandedCardActionBar(
    showingBack: Boolean,
    isInitialScan: Boolean,
    onToggleFlip: () -> Unit,
    onOpenDetails: () -> Unit,
    onEditCard: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 8.dp, bottom = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Surface(
            onClick = onToggleFlip,
            modifier = Modifier.weight(1f).height(36.dp).testTag("wallet_card_flip_btn"),
            shape = CircleShape,
            color = MaterialTheme.colorScheme.surface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 10.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Rounded.FlipCameraAndroid,
                    contentDescription = null,
                    modifier = Modifier.size(15.dp),
                    tint = MaterialTheme.colorScheme.onSurface
                )
                Spacer(Modifier.width(5.dp))
                Text(
                    text = stringResource(if (showingBack) R.string.wallet_card_flip_to_front else R.string.wallet_card_flip_to_back),
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1
                )
            }
        }

        if (isInitialScan) {
            Surface(
                onClick = onEditCard,
                modifier = Modifier.weight(1f).height(36.dp),
                shape = CircleShape,
                color = Color(0xFFD97706)
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = Icons.Rounded.EditNote,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp),
                        tint = Color.White
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = stringResource(R.string.wallet_initial_scan_complete_btn),
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                        maxLines = 1
                    )
                }
            }
        }

        Surface(
            onClick = onOpenDetails,
            modifier = Modifier.weight(1f).height(36.dp),
            shape = CircleShape,
            color = MaterialTheme.colorScheme.primary
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 10.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = stringResource(R.string.wallet_card_open_details),
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onPrimary,
                    maxLines = 1
                )
                Spacer(Modifier.width(2.dp))
                Icon(
                    imageVector = Icons.Rounded.ChevronRight,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp),
                    tint = MaterialTheme.colorScheme.onPrimary
                )
            }
        }
    }
}

@Composable
internal fun WalletReorderButtons(
    canMoveUp: Boolean,
    canMoveDown: Boolean,
    onMoveUp: () -> Unit,
    onMoveDown: () -> Unit,
    onCard: Boolean
) {
    val tint = if (onCard) Color.White else MaterialTheme.colorScheme.onSurface
    val disabledTint = tint.copy(alpha = 0.30f)
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(
            onClick = onMoveUp,
            enabled = canMoveUp,
            modifier = Modifier.size(34.dp).testTag("wallet_reorder_up")
        ) {
            Icon(
                imageVector = Icons.Rounded.KeyboardArrowUp,
                contentDescription = stringResource(R.string.wallet_reorder_move_up),
                tint = if (canMoveUp) tint else disabledTint,
                modifier = Modifier.size(20.dp)
            )
        }
        IconButton(
            onClick = onMoveDown,
            enabled = canMoveDown,
            modifier = Modifier.size(34.dp).testTag("wallet_reorder_down")
        ) {
            Icon(
                imageVector = Icons.Rounded.KeyboardArrowDown,
                contentDescription = stringResource(R.string.wallet_reorder_move_down),
                tint = if (canMoveDown) tint else disabledTint,
                modifier = Modifier.size(20.dp)
            )
        }
    }
}

@Composable
internal fun WalletListRow(
    card: SharedCard,
    favorite: Boolean,
    onFavoriteClick: () -> Unit,
    selectionMode: Boolean = false,
    selected: Boolean = false,
    reorderMode: Boolean = false,
    canMoveUp: Boolean = false,
    canMoveDown: Boolean = false,
    onMoveUp: () -> Unit = {},
    onMoveDown: () -> Unit = {},
    first: Boolean = true,
    last: Boolean = true,
    onClick: () -> Unit
) {
    val issuer = remember(card.bank, card.country) { WalletLogoCatalog.match(card.bank, card.country) }
    val network = remember(card.cardNumber, card.level) { WalletNetwork.fromCard(card.cardNumber, card.level) }
    val fallbackBankLabel = stringResource(
        if (card.isInitialScan) R.string.wallet_initial_scan_pending_bank else R.string.bank_unset
    )
    val bankName = card.bank.ifBlank { fallbackBankLabel }
    val cardName = card.alias.ifBlank { bankName }
    val shape = RoundedCornerShape(
        topStart = if (first) 20.dp else 0.dp,
        topEnd = if (first) 20.dp else 0.dp,
        bottomStart = if (last) 20.dp else 0.dp,
        bottomEnd = if (last) 20.dp else 0.dp
    )
    Surface(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .testTag("wallet_list_${card.id}")
            .semantics { if (selectionMode) this.selected = selected },
        color = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface,
        shape = shape,
        border = if (first && last) {
            BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
        } else {
            null
        }
    ) {
        Column {
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 68.dp)
                    .padding(start = 14.dp, end = 6.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .width(42.dp)
                        .height(36.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                    contentAlignment = Alignment.Center
                ) {
                    WalletBankLogo(issuer, bankName, onCard = false, width = 32.dp, height = 26.dp)
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = cardName,
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (card.isInitialScan) {
                            WalletInitialScanBadge(onCard = false)
                        }
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            text = bankName,
                            modifier = Modifier.weight(1f, fill = false),
                            style = MaterialTheme.typography.bodySmall,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Text(
                            text = " · ${walletLastFour(card.cardNumber)}",
                            style = MaterialTheme.typography.bodySmall,
                            maxLines = 1,
                            softWrap = false,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                Spacer(Modifier.width(8.dp))
                WalletNetworkLogo(network, onCard = false, width = 40.dp, height = 22.dp)
                when {
                    reorderMode -> {
                        WalletReorderButtons(
                            canMoveUp = canMoveUp,
                            canMoveDown = canMoveDown,
                            onMoveUp = onMoveUp,
                            onMoveDown = onMoveDown,
                            onCard = false
                        )
                    }
                    selectionMode -> {
                        Icon(
                            imageVector = if (selected) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
                            contentDescription = stringResource(if (selected) R.string.selected else R.string.not_selected),
                            modifier = Modifier.padding(10.dp).size(22.dp),
                            tint = MaterialTheme.colorScheme.primary
                        )
                    }
                    else -> {
                        WalletFavoriteButton(favorite, cardName, onFavoriteClick)
                    }
                }
            }
            if (!last) {
                HorizontalDivider(
                    Modifier.padding(start = 68.dp, end = 16.dp),
                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)
                )
            }
        }
    }
}
