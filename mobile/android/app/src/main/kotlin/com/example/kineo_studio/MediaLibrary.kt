package com.example.kineo_studio

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Gallery picker, media information, thumbnails and device capabilities. */
class MediaLibrary(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "cutvex/media")
    private val main = Handler(Looper.getMainLooper())
    private val workers = Executors.newFixedThreadPool(2)
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(result)
                "probe" -> background(result) { probe(Uri.parse(call.argument<String>("uri")!!)) }
                "thumbnails" -> background(result) { thumbnails(call) }
                "capabilities" -> background(result) { capabilities() }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        workers.shutdown()
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        workers.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("MEDIA", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ---- picker: the system gallery, which needs no storage permission ----

    private fun pick(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("BUSY", "the gallery is already open", null)
            return
        }
        val gallery = if (Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES)
                .putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, MediaStore.getPickImagesMaxLimit())
                // MediaStore.EXTRA_PICK_IMAGES_IN_ORDER: return files in the order they were tapped.
                .putExtra("android.provider.extra.PICK_IMAGES_IN_ORDER", true)
        } else null
        val documents = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("video/*", "image/*"))
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        pending = result
        for (intent in listOfNotNull(gallery, documents)) {
            try {
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, REQUEST)
                return
            } catch (_: android.content.ActivityNotFoundException) {
            }
        }
        pending = null
        result.error("NO_PICKER", "this phone has no gallery picker", null)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uris = mutableListOf<Uri>()
        if (resultCode == Activity.RESULT_OK && data != null) {
            val clip = data.clipData
            if (clip != null) for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
            else data.data?.let { uris.add(it) }
        }
        for (uri in uris) {
            // Keeps access after a restart, so saved projects can reopen their media.
            try {
                activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: SecurityException) {
            }
        }
        result.success(uris.map { it.toString() })
        return true
    }

    // ---- media information ----

    private fun mime(uri: Uri): String =
        activity.contentResolver.getType(uri)
            ?: android.webkit.MimeTypeMap.getSingleton()
                .getMimeTypeFromExtension(uri.toString().substringAfterLast('.').lowercase())
            ?: throw IllegalArgumentException("unknown file type")

    private fun name(uri: Uri): String {
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0)?.let { n -> return n }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: "Clip"
    }

    private fun probe(uri: Uri): Map<String, Any> {
        val mime = mime(uri)
        if (mime.startsWith("image/")) {
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            activity.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }
            require(o.outWidth > 0 && o.outHeight > 0) { "the image cannot be read" }
            val turned = rotation(uri) % 180 != 0
            return mapOf(
                "type" to "image", "mime" to mime, "name" to name(uri), "durationUs" to 0L, "hasAudio" to false,
                "width" to if (turned) o.outHeight else o.outWidth,
                "height" to if (turned) o.outWidth else o.outHeight
            )
        }
        require(mime.startsWith("video/")) { "not a photo or video" }
        return retriever(uri) { r ->
            fun number(key: Int) = r.extractMetadata(key)?.toLongOrNull() ?: 0L
            val w = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH).toInt()
            val h = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT).toInt()
            val ms = number(MediaMetadataRetriever.METADATA_KEY_DURATION)
            require(w > 0 && h > 0 && ms > 0) { "the video cannot be read" }
            val turned = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) % 180 != 0L
            mapOf(
                "type" to "video", "mime" to mime, "name" to name(uri), "durationUs" to ms * 1000,
                "hasAudio" to (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"),
                "width" to if (turned) h else w, "height" to if (turned) w else h
            )
        }
    }

    private fun <T> retriever(uri: Uri, use: (MediaMetadataRetriever) -> T): T {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(activity, uri)
            return use(r)
        } finally {
            r.release()
        }
    }

    private fun rotation(uri: Uri): Int = try {
        activity.contentResolver.openInputStream(uri)!!.use {
            when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                3, 4 -> 180
                5, 6 -> 90
                7, 8 -> 270
                else -> 0
            }
        }
    } catch (_: Exception) {
        0
    }

    // ---- thumbnails, written as small JPEG files ----

    private fun thumbnails(call: MethodCall): Boolean {
        val uri = Uri.parse(call.argument<String>("uri")!!)
        val times = call.argument<List<Number>>("timesUs")!!.map { it.toLong() }
        val paths = call.argument<List<String>>("paths")!!
        val height = call.argument<Int>("height")!!
        if (mime(uri).startsWith("image/")) {
            val bitmap = image(uri, height)
            paths.forEach { write(bitmap, it) }
            return true
        }
        retriever(uri) { r ->
            times.forEachIndexed { i, t ->
                r.getFrameAtTime(t, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let { write(shrink(it, height), paths[i]) }
            }
        }
        return true
    }

    private fun image(uri: Uri, height: Int): Bitmap {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        activity.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }
        o.inJustDecodeBounds = false
        o.inSampleSize = maxOf(1, Integer.highestOneBit(maxOf(1, minOf(o.outHeight, o.outWidth) / height)))
        val raw = activity.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }
            ?: throw IllegalArgumentException("the image cannot be read")
        val turn = rotation(uri)
        val upright = if (turn == 0) raw else
            Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, Matrix().apply { postRotate(turn.toFloat()) }, true)
        return shrink(upright, height)
    }

    private fun shrink(b: Bitmap, height: Int): Bitmap {
        val scale = minOf(height.toFloat() / b.height, 4096f / b.width)
        if (scale >= 1f) return b
        return Bitmap.createScaledBitmap(b, maxOf(1, (b.width * scale).toInt()), maxOf(1, (b.height * scale).toInt()), true)
    }

    private fun write(b: Bitmap, path: String) {
        val tmp = File("$path.${Thread.currentThread().id}.tmp")
        tmp.parentFile?.mkdirs()
        tmp.outputStream().use { b.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        tmp.renameTo(File(path))
    }

    // ---- what the video encoder of this phone can do ----

    private fun capabilities(): Map<String, Any> {
        var largest = 0
        for (info in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
            if (!info.isEncoder || info.supportedTypes.none { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) }) continue
            val video = info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).videoCapabilities ?: continue
            for ((w, h) in listOf(1280 to 720, 1334 to 750, 1920 to 1080)) {
                if (video.isSizeSupported(w, h) || video.isSizeSupported(w + w % 16, (h + 15) / 16 * 16)) largest = maxOf(largest, h)
            }
        }
        return mapOf("maxShortSide" to largest)
    }

    private companion object {
        const val REQUEST = 7101
    }
}
