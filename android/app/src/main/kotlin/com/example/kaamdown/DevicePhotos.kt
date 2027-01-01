package com.example.kaamdown

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** Picks a single image via Android system pickers and returns a resized, metadata-free copy. */
class DevicePhotos(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    companion object {
        const val REQUEST_PICK_IMAGE = 4102
        const val MAX_BYTES = 5 * 1024 * 1024
        const val MAX_DIMENSION = 512
    }

    private val channel = MethodChannel(messenger, "kaamdown/photos")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            if (call.method != "pick") {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            if (pending != null) {
                reply.error("busy", "A photo picker is already open.", null)
                return@setMethodCallHandler
            }
            pending = reply
            try {
                val intent = if (Build.VERSION.SDK_INT >= 33) {
                    Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                        type = "image/*"
                    }
                } else {
                    Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, false)
                    }
                }
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, REQUEST_PICK_IMAGE)
            } catch (_: Exception) {
                pending = null
                reply.error("picker_unavailable", "Could not open the photo picker.", null)
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_IMAGE) return false
        val reply = pending ?: return true
        pending = null
        if (resultCode != Activity.RESULT_OK) {
            main.post { reply.success(null) }
            return true
        }
        val uri = data?.data
        if (uri == null) {
            main.post { reply.success(null) }
            return true
        }
        worker.execute {
            try {
                val result = process(uri)
                main.post { reply.success(result) }
            } catch (error: IllegalArgumentException) {
                main.post { reply.error("invalid_image", error.message, null) }
            } catch (_: Exception) {
                main.post { reply.error("read_failed", "Could not read that photo.", null) }
            }
        }
        return true
    }

    private fun process(uri: Uri): Map<String, Any> {
        val raw = readBounded(uri)
        val mime = sniffMime(raw)
            ?: throw IllegalArgumentException("Choose a JPEG, PNG or WebP image.")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(raw, 0, raw.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw IllegalArgumentException("That image could not be decoded.")
        }
        val sample = computeSampleSize(bounds.outWidth, bounds.outHeight, MAX_DIMENSION)
        val decodeOptions = BitmapFactory.Options().apply { inSampleSize = sample }
        var bitmap = BitmapFactory.decodeByteArray(raw, 0, raw.size, decodeOptions)
            ?: throw IllegalArgumentException("That image could not be decoded.")
        if (mime == "image/jpeg") {
            bitmap = applyOrientation(raw, bitmap)
        }
        val scaled = scaleDown(bitmap, MAX_DIMENSION)
        if (scaled !== bitmap) bitmap.recycle()
        val hasAlpha = scaled.hasAlpha()
        val output = ByteArrayOutputStream()
        val outMime = if (hasAlpha) {
            scaled.compress(Bitmap.CompressFormat.PNG, 100, output)
            "image/png"
        } else {
            scaled.compress(Bitmap.CompressFormat.JPEG, 88, output)
            "image/jpeg"
        }
        scaled.recycle()
        val cleanBytes = output.toByteArray()
        require(cleanBytes.isNotEmpty() && cleanBytes.size <= MAX_BYTES) {
            "Choose a photo up to 5 MB."
        }
        return mapOf("bytes" to cleanBytes, "mimeType" to outMime)
    }

    private fun readBounded(uri: Uri): ByteArray {
        val stream = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalArgumentException("Could not open that photo.")
        return stream.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16 * 1024)
            var total = 0
            while (true) {
                val read = input.read(buf)
                if (read <= 0) break
                total += read
                require(total <= MAX_BYTES) { "Choose a photo up to 5 MB." }
                out.write(buf, 0, read)
            }
            require(total > 0) { "That image is empty." }
            out.toByteArray()
        }
    }

    private fun sniffMime(bytes: ByteArray): String? {
        if (bytes.size >= 3 &&
            bytes[0] == 0xFF.toByte() &&
            bytes[1] == 0xD8.toByte() &&
            bytes[2] == 0xFF.toByte()
        ) return "image/jpeg"
        if (bytes.size >= 8 &&
            bytes[0] == 0x89.toByte() &&
            bytes[1] == 0x50.toByte() &&
            bytes[2] == 0x4E.toByte() &&
            bytes[3] == 0x47.toByte() &&
            bytes[4] == 0x0D.toByte() &&
            bytes[5] == 0x0A.toByte() &&
            bytes[6] == 0x1A.toByte() &&
            bytes[7] == 0x0A.toByte()
        ) return "image/png"
        if (bytes.size >= 12 &&
            String(bytes, 0, 4, Charsets.US_ASCII) == "RIFF" &&
            String(bytes, 8, 4, Charsets.US_ASCII) == "WEBP"
        ) return "image/webp"
        return null
    }

    private fun computeSampleSize(width: Int, height: Int, maxDim: Int): Int {
        var sample = 1
        while (width / sample > maxDim * 2 || height / sample > maxDim * 2) {
            sample *= 2
        }
        return sample
    }

    private fun applyOrientation(raw: ByteArray, bitmap: Bitmap): Bitmap {
        val orientation = try {
            ExifInterface(ByteArrayInputStream(raw)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            else -> return bitmap
        }
        val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        if (rotated !== bitmap) bitmap.recycle()
        return rotated
    }

    private fun scaleDown(bitmap: Bitmap, maxDim: Int): Bitmap {
        val maxSide = maxOf(bitmap.width, bitmap.height)
        if (maxSide <= maxDim) return bitmap
        val ratio = maxDim.toFloat() / maxSide.toFloat()
        val w = maxOf(1, (bitmap.width * ratio).toInt())
        val h = maxOf(1, (bitmap.height * ratio).toInt())
        return Bitmap.createScaledBitmap(bitmap, w, h, true)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending = null
        worker.shutdown()
    }
}
