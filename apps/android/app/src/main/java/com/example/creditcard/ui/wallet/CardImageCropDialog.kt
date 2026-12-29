package com.example.creditcard.ui.wallet

import android.graphics.Bitmap
import android.graphics.Matrix
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Rotate90DegreesCw
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.example.creditcard.R
import com.example.creditcard.utils.CardImageCodec
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 零第三方依赖原生 Compose 1.586:1 银行卡比例裁切器：
 * 支持双指缩放、拖拽平移、双击复位、90° 旋转，并直接指定设为卡片正面 (front) 或背面 (back)。
 */
@Composable
fun CardImageCropDialog(
    sourceBitmap: Bitmap,
    initialSide: String = "front",
    onDismiss: () -> Unit,
    onConfirmCrop: (croppedBitmap: Bitmap, selectedSide: String) -> Unit
) {
    var quarterTurns by remember(sourceBitmap) { mutableIntStateOf(0) }
    var scale by remember(sourceBitmap) { mutableFloatStateOf(1f) }
    var offset by remember(sourceBitmap) { mutableStateOf(Offset.Zero) }
    var selectedSide by remember(initialSide) {
        mutableStateOf(if (initialSide == "back") "back" else "front")
    }
    var canvasSize by remember { mutableStateOf(IntSize.Zero) }

    val workingBitmap = remember(sourceBitmap, quarterTurns) {
        val turns = ((quarterTurns % 4) + 4) % 4
        if (turns == 0) {
            sourceBitmap
        } else {
            val matrix = Matrix().apply { postRotate(turns * 90f) }
            Bitmap.createBitmap(sourceBitmap, 0, 0, sourceBitmap.width, sourceBitmap.height, matrix, true)
        }
    }

    DisposableEffect(workingBitmap) {
        onDispose {
            if (workingBitmap !== sourceBitmap && !workingBitmap.isRecycled) {
                workingBitmap.recycle()
            }
        }
    }

    fun clampOffset(candidate: Offset, targetScale: Float, container: IntSize, bmp: Bitmap): Offset {
        if (container.width <= 0 || container.height <= 0 || bmp.width <= 0 || bmp.height <= 0) return Offset.Zero
        val cw = container.width.toFloat()
        val ch = container.height.toFloat()
        val cropW = min(cw * 0.90f, (ch * 0.80f) * CardImageCodec.CARD_ASPECT_RATIO)
        val cropH = cropW / CardImageCodec.CARD_ASPECT_RATIO
        val baseScale = max(cropW / bmp.width.toFloat(), cropH / bmp.height.toFloat())
        val dw = bmp.width.toFloat() * baseScale * targetScale
        val dh = bmp.height.toFloat() * baseScale * targetScale
        val maxX = ((dw - cropW) / 2f).coerceAtLeast(0f)
        val maxY = ((dh - cropH) / 2f).coerceAtLeast(0f)
        return Offset(
            candidate.x.coerceIn(-maxX, maxX),
            candidate.y.coerceIn(-maxY, maxY)
        )
    }

    fun extractCroppedBitmap(): Bitmap {
        val cw = canvasSize.width.toFloat()
        val ch = canvasSize.height.toFloat()
        if (cw <= 0f || ch <= 0f) return Bitmap.createBitmap(workingBitmap)

        val cropW = min(cw * 0.90f, (ch * 0.80f) * CardImageCodec.CARD_ASPECT_RATIO)
        val cropH = cropW / CardImageCodec.CARD_ASPECT_RATIO
        val cx = cw / 2f
        val cy = ch / 2f
        val cropLeft = cx - cropW / 2f
        val cropTop = cy - cropH / 2f

        val baseScale = max(cropW / workingBitmap.width.toFloat(), cropH / workingBitmap.height.toFloat())
        val totalScale = (baseScale * scale).coerceAtLeast(0.0001f)
        val clamped = clampOffset(offset, scale, canvasSize, workingBitmap)
        val dw = workingBitmap.width.toFloat() * totalScale
        val dh = workingBitmap.height.toFloat() * totalScale
        val imgLeft = cx + clamped.x - dw / 2f
        val imgTop = cy + clamped.y - dh / 2f

        val srcX = ((cropLeft - imgLeft) / totalScale).roundToInt().coerceIn(0, workingBitmap.width - 1)
        val srcY = ((cropTop - imgTop) / totalScale).roundToInt().coerceIn(0, workingBitmap.height - 1)
        val srcW = (cropW / totalScale).roundToInt().coerceIn(1, workingBitmap.width - srcX)
        val srcH = (cropH / totalScale).roundToInt().coerceIn(1, workingBitmap.height - srcY)
        return Bitmap.createBitmap(workingBitmap, srcX, srcY, srcW, srcH)
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0xFF090B0F))
                .statusBarsPadding()
                .navigationBarsPadding()
                .testTag("wallet_crop_dialog")
        ) {
            // 顶栏
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = onDismiss) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = stringResource(R.string.wallet_cancel),
                        tint = Color.White
                    )
                }
                Text(
                    text = stringResource(R.string.crop_dialog_title),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                    modifier = Modifier.weight(1f)
                )
                IconButton(
                    onClick = {
                        quarterTurns = (quarterTurns + 1) % 4
                        scale = 1f
                        offset = Offset.Zero
                    },
                    modifier = Modifier.testTag("wallet_crop_rotate")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Rotate90DegreesCw,
                        contentDescription = stringResource(R.string.crop_rotate_90),
                        tint = Color.White
                    )
                }
                IconButton(
                    onClick = {
                        scale = 1f
                        offset = Offset.Zero
                    }
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Refresh,
                        contentDescription = stringResource(R.string.crop_reset),
                        tint = Color.White
                    )
                }
            }

            // 中央交互式 1.586:1 卡面裁切画布
            val imageBitmap = remember(workingBitmap) { workingBitmap.asImageBitmap() }
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .clipToBounds()
                    .onSizeChanged { size ->
                        canvasSize = size
                        offset = clampOffset(offset, scale, size, workingBitmap)
                    }
                    .pointerInput(workingBitmap, canvasSize) {
                        detectTransformGestures { _, pan, zoom, _ ->
                            val nextScale = (scale * zoom).coerceIn(1f, 5f)
                            scale = nextScale
                            offset = clampOffset(offset + pan, nextScale, canvasSize, workingBitmap)
                        }
                    }
                    .pointerInput(workingBitmap, canvasSize) {
                        detectTapGestures(
                            onDoubleTap = {
                                scale = if (scale > 1.05f) 1f else 2f
                                offset = clampOffset(offset, scale, canvasSize, workingBitmap)
                            }
                        )
                    }
            ) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val cw = size.width
                    val ch = size.height
                    if (cw <= 0f || ch <= 0f) return@Canvas

                    val cropW = min(cw * 0.90f, (ch * 0.80f) * CardImageCodec.CARD_ASPECT_RATIO)
                    val cropH = cropW / CardImageCodec.CARD_ASPECT_RATIO
                    val cx = cw / 2f
                    val cy = ch / 2f
                    val cropLeft = cx - cropW / 2f
                    val cropTop = cy - cropH / 2f

                    val baseScale = max(cropW / workingBitmap.width.toFloat(), cropH / workingBitmap.height.toFloat())
                    val totalScale = baseScale * scale
                    val clamped = clampOffset(offset, scale, IntSize(cw.roundToInt(), ch.roundToInt()), workingBitmap)
                    val dw = workingBitmap.width.toFloat() * totalScale
                    val dh = workingBitmap.height.toFloat() * totalScale
                    val imgLeft = cx + clamped.x - dw / 2f
                    val imgTop = cy + clamped.y - dh / 2f

                    drawImage(
                        image = imageBitmap,
                        dstOffset = IntOffset(imgLeft.roundToInt(), imgTop.roundToInt()),
                        dstSize = IntSize(dw.roundToInt().coerceAtLeast(1), dh.roundToInt().coerceAtLeast(1))
                    )

                    val cornerPx = 20.dp.toPx()
                    val cutoutPath = Path().apply {
                        addRoundRect(
                            RoundRect(
                                rect = Rect(cropLeft, cropTop, cropLeft + cropW, cropTop + cropH),
                                cornerRadius = CornerRadius(cornerPx, cornerPx)
                            )
                        )
                    }
                    clipPath(cutoutPath, clipOp = ClipOp.Difference) {
                        drawRect(Color.Black.copy(alpha = 0.66f))
                    }

                    // 三分参考网格与高光卡片边框
                    val gridColor = Color.White.copy(alpha = 0.22f)
                    for (step in 1..2) {
                        val gx = cropLeft + cropW * (step / 3f)
                        val gy = cropTop + cropH * (step / 3f)
                        drawLine(gridColor, Offset(gx, cropTop), Offset(gx, cropTop + cropH), strokeWidth = 0.8.dp.toPx())
                        drawLine(gridColor, Offset(cropLeft, gy), Offset(cropLeft + cropW, gy), strokeWidth = 0.8.dp.toPx())
                    }
                    drawRoundRect(
                        color = Color.White.copy(alpha = 0.88f),
                        topLeft = Offset(cropLeft, cropTop),
                        size = Size(cropW, cropH),
                        cornerRadius = CornerRadius(cornerPx, cornerPx),
                        style = Stroke(width = 1.8.dp.toPx())
                    )
                }

                Text(
                    text = stringResource(R.string.crop_gesture_hint),
                    style = MaterialTheme.typography.labelMedium,
                    color = Color.White.copy(alpha = 0.76f),
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 14.dp)
                )
            }

            // 底部正反面指派与确认区
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Color(0xFF12161E))
                    .padding(horizontal = 20.dp, vertical = 16.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    listOf(
                        "front" to R.string.crop_assign_front,
                        "back" to R.string.crop_assign_back
                    ).forEach { (sideKey, labelRes) ->
                        val active = selectedSide == sideKey
                        Surface(
                            onClick = { selectedSide = sideKey },
                            modifier = Modifier
                                .weight(1f)
                                .height(42.dp)
                                .testTag("wallet_crop_side_$sideKey"),
                            shape = CircleShape,
                            color = if (active) Color.White else Color.White.copy(alpha = 0.10f),
                            border = BorderStroke(
                                1.dp,
                                if (active) Color.White else Color.White.copy(alpha = 0.22f)
                            )
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(
                                    text = stringResource(labelRes),
                                    style = MaterialTheme.typography.labelLarge,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (active) Color(0xFF111827) else Color.White
                                )
                            }
                        }
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OutlinedButton(
                        onClick = onDismiss,
                        modifier = Modifier.weight(1f).height(48.dp),
                        shape = CircleShape,
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = Color.White),
                        border = BorderStroke(1.dp, Color.White.copy(alpha = 0.28f))
                    ) {
                        Text(stringResource(R.string.wallet_cancel))
                    }
                    Button(
                        onClick = {
                            val cropped = extractCroppedBitmap()
                            onConfirmCrop(cropped, selectedSide)
                        },
                        modifier = Modifier
                            .weight(1.35f)
                            .height(48.dp)
                            .testTag("wallet_crop_confirm"),
                        shape = CircleShape,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = Color.White,
                            contentColor = Color(0xFF111827)
                        )
                    ) {
                        Text(
                            text = stringResource(
                                if (selectedSide == "back") R.string.crop_save_as_back else R.string.crop_save_as_front
                            ),
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
            }
        }
    }
}
