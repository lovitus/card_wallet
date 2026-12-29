package com.example.creditcard.utils

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.util.Base64
import android.util.LruCache
import androidx.exifinterface.media.ExifInterface
import com.example.creditcard.data.CardImageAsset
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.util.UUID
import kotlin.math.max

object CardImageCodec {
    const val MAX_COUNT = 20
    const val MAX_INPUT_BYTES = 10 * 1024 * 1024
    const val MAX_STORED_BYTES = 2 * 1024 * 1024
    const val MAX_EDGE = 1600
    const val SCAN_MAX_EDGE = 720
    const val SCAN_JPEG_QUALITY = 68
    const val SCAN_MAX_STORED_BYTES = 256 * 1024
    const val CARD_ASPECT_RATIO = 1.586f
    fun canAppend(existing: Int, incoming: Int) = incoming > 0 && existing >= 0 && existing + incoming <= MAX_COUNT
    private const val JPEG_QUALITY = 84
    private const val DATA_URL_PREFIX = "data:image/jpeg;base64,"
    private val bitmapCache: LruCache<String, Bitmap> by lazy {
        val maxKb = (Runtime.getRuntime().maxMemory() / 1024L / 8L).toInt().coerceIn(4 * 1024, 24 * 1024)
        object : LruCache<String, Bitmap>(maxKb) {
            override fun sizeOf(key: String, value: Bitmap): Int = (value.allocationByteCount / 1024).coerceAtLeast(1)
        }
    }

    /** 锁屏或清空数据时立即释放解码图片缓存。 */
    fun clearCache() {
        bitmapCache.evictAll()
    }

    fun fromBitmap(
        bitmap: Bitmap,
        source: String,
        name: String = "",
        side: String? = null,
        maxEdge: Int = MAX_EDGE,
        jpegQuality: Int = JPEG_QUALITY,
        maxStoredBytes: Int = MAX_STORED_BYTES
    ): CardImageAsset? {
        return try {
            val normalized = resizeIfNeeded(bitmap, maxEdge)
            val output = ByteArrayOutputStream()
            var currentQuality = jpegQuality.coerceIn(30, 95)
            var compressed = normalized.compress(Bitmap.CompressFormat.JPEG, currentQuality, output)
            while (compressed && output.size() > maxStoredBytes && currentQuality > 42) {
                output.reset()
                currentQuality -= 12
                compressed = normalized.compress(Bitmap.CompressFormat.JPEG, currentQuality, output)
            }
            if (normalized !== bitmap) {
                normalized.recycle()
            }
            if (!compressed || output.size() > maxStoredBytes) return null
            val validSide = side?.takeIf { it == "front" || it == "back" }
            CardImageAsset(
                id = UUID.randomUUID().toString(),
                mimeType = "image/jpeg",
                data = DATA_URL_PREFIX + Base64.encodeToString(output.toByteArray(), Base64.NO_WRAP),
                createdAt = System.currentTimeMillis(),
                source = source,
                name = name.ifBlank { "${source}_${System.currentTimeMillis()}.jpg" },
                side = validSide
            )
        } catch (e: Exception) {
            null
        }
    }

    /** 扫描卡片时自动保存低分辨率快照（720px、质量 0.68、<= 256 KB）。 */
    fun encodeScanSnapshot(bitmap: Bitmap, side: String? = "front", name: String = ""): CardImageAsset? {
        return fromBitmap(
            bitmap = bitmap,
            source = "scan_lowres",
            name = name.ifBlank { "scan_lowres_${System.currentTimeMillis()}.jpg" },
            side = side,
            maxEdge = SCAN_MAX_EDGE,
            jpegQuality = SCAN_JPEG_QUALITY,
            maxStoredBytes = SCAN_MAX_STORED_BYTES
        )
    }

    fun encodeScanSnapshotFromFile(file: File, side: String? = "front"): CardImageAsset? = try {
        file.inputStream().use { input ->
            readBounded(input)?.let {
                fromBytes(
                    bytes = it,
                    source = "scan_lowres",
                    name = file.name.ifBlank { "scan_lowres_${System.currentTimeMillis()}.jpg" },
                    side = side,
                    maxEdge = SCAN_MAX_EDGE,
                    jpegQuality = SCAN_JPEG_QUALITY,
                    maxStoredBytes = SCAN_MAX_STORED_BYTES
                )
            }
        }
    } catch (_: Exception) { null }

    /** 单张卡片最多保留一张正面 ("front") 与一张背面 ("back")，指定新正/背面时自动清除同面旧标记。 */
    fun withAssignedSide(images: List<CardImageAsset>, targetId: String, side: String?): List<CardImageAsset> {
        val validSide = side?.takeIf { it == "front" || it == "back" }
        return images.map { item ->
            when {
                item.id == targetId -> item.copy(side = validSide)
                validSide != null && item.side == validSide -> item.copy(side = null)
                else -> item
            }
        }
    }

    fun appendWithUniqueSide(images: List<CardImageAsset>, incoming: CardImageAsset): List<CardImageAsset> {
        val validSide = incoming.side?.takeIf { it == "front" || it == "back" }
        val cleaned = if (validSide != null) {
            images.map { if (it.side == validSide) it.copy(side = null) else it }
        } else {
            images
        }
        return cleaned + incoming.copy(side = validSide)
    }

    fun replaceOrAppendWithUniqueSide(
        images: List<CardImageAsset>,
        targetId: String?,
        replacement: CardImageAsset
    ): List<CardImageAsset> {
        val validSide = replacement.side?.takeIf { it == "front" || it == "back" }
        val normalizedReplacement = replacement.copy(side = validSide)
        val hasTarget = targetId != null && images.any { it.id == targetId }
        if (!hasTarget) return appendWithUniqueSide(images, normalizedReplacement)
        return images.map { item ->
            when {
                item.id == targetId -> normalizedReplacement.copy(id = item.id)
                validSide != null && item.side == validSide -> item.copy(side = null)
                else -> item
            }
        }
    }

    private fun readBounded(input: InputStream): ByteArray? {
        val result = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) break
            if (result.size() + read > MAX_INPUT_BYTES) return null
            result.write(buffer, 0, read)
        }
        return result.toByteArray()
    }

    private fun fromBytes(
        bytes: ByteArray,
        source: String,
        name: String,
        side: String? = null,
        maxEdge: Int = MAX_EDGE,
        jpegQuality: Int = JPEG_QUALITY,
        maxStoredBytes: Int = MAX_STORED_BYTES
    ): CardImageAsset? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        if (options.outWidth <= 0 || options.outHeight <= 0) return null
        options.inSampleSize = 1
        while (max(options.outWidth, options.outHeight) / options.inSampleSize > maxEdge * 2) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        var normalized = decoded
        try {
            val exif = ExifInterface(ByteArrayInputStream(bytes))
            val matrix = Matrix().apply {
                postRotate(exif.rotationDegrees.toFloat())
                if (exif.isFlipped) postScale(-1f, 1f)
            }
            normalized = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
            return fromBitmap(normalized, source, name, side, maxEdge, jpegQuality, maxStoredBytes)
        } finally {
            if (normalized !== decoded) normalized.recycle()
            decoded.recycle()
        }
    }

    fun fromUri(context: Context, uri: Uri, source: String = "gallery", side: String? = null): CardImageAsset? = try {
        context.contentResolver.openInputStream(uri)?.use { input ->
            readBounded(input)?.let { fromBytes(it, source, uri.lastPathSegment.orEmpty(), side) }
        }
    } catch (_: Exception) { null }

    fun fromFile(file: File, source: String = "camera_scan", side: String? = null): CardImageAsset? = try {
        file.inputStream().use { input -> readBounded(input)?.let { fromBytes(it, source, file.name, side) } }
    } catch (_: Exception) { null }

    fun decodeThumbnail(asset: CardImageAsset, maxEdgePx: Int = 640): Bitmap? =
        decodeSampled(asset, maxEdgePx.coerceAtLeast(128))

    fun decodeBitmap(asset: CardImageAsset, maxEdgePx: Int = 2048): Bitmap? =
        decodeSampled(asset, maxEdgePx.coerceAtLeast(256))

    private fun decodeSampled(asset: CardImageAsset, maxEdgePx: Int): Bitmap? {
        val cacheKey = "${asset.id}:${asset.createdAt}:${asset.data.length}:$maxEdgePx"
        bitmapCache.get(cacheKey)?.takeIf { !it.isRecycled }?.let { return it }
        return try {
            val base64 = asset.data.substringAfter("base64,", asset.data)
            val bytes = Base64.decode(base64, Base64.DEFAULT)
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sampleSize = 1
            val largest = max(bounds.outWidth, bounds.outHeight)
            if (largest > 0) {
                while (largest / (sampleSize * 2) >= maxEdgePx) {
                    sampleSize *= 2
                }
            }
            val decodeOptions = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOptions) ?: return null
            bitmapCache.put(cacheKey, bitmap)
            bitmap
        } catch (e: Exception) {
            null
        }
    }

    fun dataByteSize(asset: CardImageAsset): Long {
        val encoded = asset.data.substringAfter("base64,", asset.data)
            .filterNot { it.isWhitespace() }
        if (encoded.isEmpty()) return 0
        val padding = when {
            encoded.endsWith("==") -> 2
            encoded.endsWith("=") -> 1
            else -> 0
        }
        return ((encoded.length.toLong() * 3L / 4L) - padding).coerceAtLeast(0L)
    }

    private fun resizeIfNeeded(bitmap: Bitmap, targetMaxEdge: Int = MAX_EDGE): Bitmap {
        val largestEdge = max(bitmap.width, bitmap.height)
        if (largestEdge <= targetMaxEdge) return bitmap
        val scale = targetMaxEdge.toFloat() / largestEdge.toFloat()
        val width = (bitmap.width * scale).toInt().coerceAtLeast(1)
        val height = (bitmap.height * scale).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(bitmap, width, height, true)
    }
}
