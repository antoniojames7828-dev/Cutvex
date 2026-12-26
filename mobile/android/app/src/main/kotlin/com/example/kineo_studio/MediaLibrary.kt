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
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors

/** Gallery picker, media information, thumbnails and device capabilities. */
class MediaLibrary(var activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "cutvex/media")
    private val main = mainThread()
    private val workers = Executors.newFixedThreadPool(2)
    private var pending: MethodChannel.Result? = null
    private var saving: Pair<File, MethodChannel.Result>? = null
    private var opening: MethodChannel.Result? = null
    private var asking: (() -> Unit)? = null
    private var recorder: Recorder? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(result)
                "galleryAccess" -> access(call.argument<Boolean>("ask") == true, result)
                "gallery" -> background(result) { gallery(call) }
                "galleryThumb" -> looks.execute {
                    val b = try { galleryThumb(call) } catch (e: Exception) { null }
                    main.post { result.success(b) }
                }
                "appSettings" -> { activity.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))); result.success(null) }
                "openLink" -> try {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")))); result.success(null)
                } catch (e: Exception) { result.error("LINK", "no browser was found", null) }
                "lookPreviews" -> background(result) { lookPreviews(call) }
                "captions" -> captions(call, result)
                "stopCaptions" -> { hearing?.stopped = true; result.success(null) }
                "transitionPreviews" -> background(result) { transitionPreviews(call) }
                "probe" -> background(result) { probe(Uri.parse(call.argument<String>("uri")!!)) }
                "thumbnails" -> background(result) { thumbnails(call) }
                "peaks" -> background(result) { listen(call) { Listen.peaks(it, call.argument<Int>("perSecond")!!) } }
                "beats" -> background(result) { listen(call) { Listen.beats(it) } }
                "faces" -> study(call, result) { it.faces(long(call, "fromUs"), long(call, "toUs")) }
                "body" -> study(call, result) { it.body(long(call, "fromUs"), long(call, "toUs")) }
                "track" -> study(call, result) { it.track(long(call, "fromUs"), long(call, "toUs"), call.argument<Double>("x")!!, call.argument<Double>("y")!!, call.argument<Double>("size")!!) }
                "steady" -> study(call, result) { it.steady(long(call, "fromUs"), long(call, "toUs")) }
                "brightness" -> study(call, result) { it.brightness(long(call, "fromUs"), long(call, "toUs")) }
                "colors" -> study(call, result) { a -> a.colors(call.argument<List<Number>>("timesUs")!!.map { it.toLong() }) }
                "clean" -> background(result) { listen(call) { Clean.run(it, File(call.argument<String>("path")!!), call.argument<String>("mode")!!) } }
                "speak" -> speak(call, result)
                "translate" -> translate(call, result)
                "publish" -> background(result) { publish(File(call.argument<String>("path")!!), call.argument<String>("mime")!!) }
                "share" -> { share(call); result.success(null) }
                "filmstrip" -> background(result) { filmstrip(call) }
                "still" -> background(result) { still(call) }
                "openDocument" -> open(call, result)
                "saveDocument" -> save(call, result)
                "record" -> record(call, result)
                "stopRecording" -> { recorder?.stop(result) ?: result.success(null); recorder = null }
                "capabilities" -> background(result) { capabilities() }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        workers.shutdown(); looks.shutdown(); hearing?.stopped = true; listener.shutdown()
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        workers.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                android.util.Log.e("Cutvex", "media", e)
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

    // ---- Cutvex's own gallery: every video and photo on the phone, newest first ----

    private val looks = Executors.newFixedThreadPool(3)

    private fun allowed(p: String) = activity.checkSelfPermission(p) == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun accessNow(): String = when {
        Build.VERSION.SDK_INT >= 33 && allowed(android.Manifest.permission.READ_MEDIA_VIDEO) && allowed(android.Manifest.permission.READ_MEDIA_IMAGES) -> "full"
        Build.VERSION.SDK_INT < 33 && allowed(android.Manifest.permission.READ_EXTERNAL_STORAGE) -> "full"
        // Access to single files ends when the user changes the choice, so projects could lose their clips.
        Build.VERSION.SDK_INT >= 34 && allowed("android.permission.READ_MEDIA_VISUAL_USER_SELECTED") -> "partial"
        else -> "none"
    }

    private fun access(ask: Boolean, result: MethodChannel.Result) {
        val now = accessNow()
        if (now == "full" || !ask) { result.success(now); return }
        asking?.invoke()
        asking = { result.success(accessNow()) }
        activity.requestPermissions(when {
            Build.VERSION.SDK_INT >= 34 -> arrayOf(android.Manifest.permission.READ_MEDIA_VIDEO, android.Manifest.permission.READ_MEDIA_IMAGES, "android.permission.READ_MEDIA_VISUAL_USER_SELECTED")
            Build.VERSION.SDK_INT >= 33 -> arrayOf(android.Manifest.permission.READ_MEDIA_VIDEO, android.Manifest.permission.READ_MEDIA_IMAGES)
            Build.VERSION.SDK_INT >= 29 -> arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE)
            else -> arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE, android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
        }, REQUEST)
    }

    private fun gallery(call: MethodCall): List<Map<String, Any>> {
        val video = call.argument<String>("kind") == "video"
        val table = if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME) + if (video) arrayOf(MediaStore.Video.VideoColumns.DURATION) else emptyArray<String>()
        val from = call.argument<Int>("offset")!!; val limit = call.argument<Int>("limit")!!
        val out = ArrayList<Map<String, Any>>()
        activity.contentResolver.query(table, columns, null, null, "${MediaStore.MediaColumns.DATE_ADDED} DESC, ${MediaStore.MediaColumns._ID} DESC")?.use { c ->
            if (!c.moveToPosition(from)) return out
            do {
                out.add(mapOf("uri" to android.content.ContentUris.withAppendedId(table, c.getLong(0)).toString(),
                    "name" to (c.getString(1) ?: ""), "durationMs" to if (video) c.getLong(2) else 0L))
            } while (out.size < limit && c.moveToNext())
        }
        return out
    }

    private fun galleryThumb(call: MethodCall): ByteArray? {
        val uri = Uri.parse(call.argument<String>("uri")!!); val side = call.argument<Int>("side")!!
        val b = if (Build.VERSION.SDK_INT >= 29) activity.contentResolver.loadThumbnail(uri, android.util.Size(side, side), null) else {
            val id = android.content.ContentUris.parseId(uri)
            @Suppress("DEPRECATION")
            if ("/video/" in uri.toString()) MediaStore.Video.Thumbnails.getThumbnail(activity.contentResolver, id, MediaStore.Video.Thumbnails.MINI_KIND, null)
            else image(uri, side)
        } ?: return null
        return java.io.ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.JPEG, 82, it) }.toByteArray()
    }

    // ---- moving pictures of every transition, made from the two clips themselves ----

    /** One wide picture for every style: [frames] steps from the first clip to the second, side by side. */
    private fun transitionPreviews(call: MethodCall): Boolean {
        val types = call.argument<List<String>>("types")!!; val paths = call.argument<List<String>>("paths")!!
        val n = call.argument<Int>("frames")!!; val side = call.argument<Int>("side")!!
        val egl = Egl()
        try {
            val a = square(call.argument<String>("a")!!, side); val b = square(call.argument<String>("b")!!, side); val strip = Tex(side * n, side)
            val px = java.nio.ByteBuffer.allocateDirect(side * n * side * 4)
            for ((k, type) in types.withIndex()) {
                val program = Compositor.style(activity, Compositor.TRANSITIONS.indexOf(type).coerceAtLeast(0))
                if (program.broken) continue   // no preview for a style this phone cannot draw
                strip.target()
                android.opengl.GLES30.glDisable(android.opengl.GLES30.GL_BLEND)
                for (f in 0 until n) {
                    val m = FloatArray(16)
                    android.opengl.Matrix.setIdentityM(m, 0)
                    m[0] = 2f / n; m[5] = 2f; m[12] = -1f + (2f * f + 1f) / n
                    program.use().bind("a", 0, a.id).bind("b", 1, b.id).set("p", f / (n - 1f)).set("aspect", 1f).set("power", 1f).draw(m)
                }
                keep(strip, px, paths[k])
            }
            a.release(); b.release(); strip.release()
        } finally { egl.release() }
        return true
    }

    private fun square(path: String, side: Int): Tex {
        val b = BitmapFactory.decodeFile(path) ?: throw IllegalArgumentException("no picture")
        val s = minOf(b.width, b.height)
        return Tex.of(Bitmap.createScaledBitmap(Bitmap.createBitmap(b, (b.width - s) / 2, (b.height - s) / 2, s, s), side, side, true))
    }

    /** Reads the picture that was just drawn into [t] and writes it to a file. */
    private fun keep(t: Tex, px: java.nio.ByteBuffer, path: String) {
        t.target(clear = false)
        px.position(0)
        android.opengl.GLES30.glPixelStorei(android.opengl.GLES30.GL_PACK_ALIGNMENT, 1)
        android.opengl.GLES30.glReadPixels(0, 0, t.width, t.height, android.opengl.GLES30.GL_RGBA, android.opengl.GLES30.GL_UNSIGNED_BYTE, px)
        val image = Bitmap.createBitmap(t.width, t.height, Bitmap.Config.ARGB_8888).also { it.copyPixelsFromBuffer(px) }
        write(Bitmap.createBitmap(image, 0, 0, t.width, t.height, Matrix().apply { postScale(1f, -1f) }, false), path)
    }

    /** Moving previews of filters or effects on one picture of the clip: [frames] steps side by side in each file. */
    private fun lookPreviews(call: MethodCall): Boolean {
        val ids = call.argument<List<String>>("ids")!!; val paths = call.argument<List<String>>("paths")!!
        val n = call.argument<Int>("frames")!!; val side = call.argument<Int>("side")!!; val filters = call.argument<String>("kind") == "filter"
        val egl = Egl(); val pool = TexPool()
        try {
            val a = square(call.argument<String>("picture")!!, side); val strip = Tex(side * n, side)
            val px = java.nio.ByteBuffer.allocateDirect(side * n * side * 4)
            val looks = if (filters) Looks(activity, pool) else null; val copy = Program(activity, "copy.frag")
            for ((k, id) in ids.withIndex()) {
                val number = Compositor.EFFECTS.indexOf(id)
                if (!filters && number < 0) continue
                val program = if (filters) copy else Compositor.effectStyle(activity, number)
                if (program.broken) continue
                val t = looks?.apply(a, JSONObject().put("filter", JSONObject().put("id", id).put("intensity", 1.0)), 0) ?: a
                strip.target()
                android.opengl.GLES30.glDisable(android.opengl.GLES30.GL_BLEND)
                for (f in 0 until n) {
                    val m = FloatArray(16)
                    android.opengl.Matrix.setIdentityM(m, 0)
                    m[0] = 2f / n; m[5] = 2f; m[12] = -1f + (2f * f + 1f) / n
                    program.use().bind("image", 0, t.id)
                    if (filters) {
                        // The picture drifts to and fro.
                        val swing = kotlin.math.sin(2 * Math.PI * f / n).toFloat(); val view = FloatArray(16)
                        android.opengl.Matrix.setIdentityM(view, 0)
                        android.opengl.Matrix.translateM(view, 0, .07f + .07f * swing, .05f, 0f)
                        android.opengl.Matrix.scaleM(view, 0, .86f, .86f, 1f)
                        program.set("opacity", 1f).draw(m, view)
                    } else program.set("texel", 1f / side, 1f / side).set("aspect", 1f).set("secs", .35f + 1.9f * f / n).set("power", 1f).draw(m)
                }
                keep(strip, px, paths[k])
                if (t !== a) pool.give(t)
                if (!filters) program.release()
            }
            a.release(); strip.release(); looks?.release()
        } finally { pool.release(); egl.release() }
        return true
    }

    // ---- automatic captions, made on the phone ----

    private var hearing: SpeechText? = null
    private val listener = Executors.newSingleThreadExecutor()

    private fun captions(call: MethodCall, result: MethodChannel.Result) {
        hearing?.stopped = true
        val s = SpeechText(activity.applicationContext) { p -> main.post { channel.invokeMethod("captionProgress", p) } }
        hearing = s
        listener.execute {
            try {
                val words = s.run(call.argument<String>("json")!!, call.argument<String>("language")!!)
                main.post { if (s.stopped) result.success(null) else result.success(words) }
            } catch (e: Throwable) {
                android.util.Log.e("Cutvex", "captions", e)
                main.post { result.error("SPEECH", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun long(call: MethodCall, name: String) = call.argument<Number>(name)!!.toLong()
    private val studies = Executors.newSingleThreadExecutor()   // one video at a time, with its own graphics context

    private fun study(call: MethodCall, result: MethodChannel.Result, work: (Analysis) -> Any?) {
        studies.execute {
            try {
                val a = Analysis(activity, call.argument<String>("uri")!!, call.argument<Boolean>("image") == true)
                val v = try { work(a) } finally { a.release() }
                main.post { result.success(v) }
            } catch (e: Exception) {
                android.util.Log.e("Cutvex", call.method, e)
                main.post { result.error("ANALYSIS", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ---- the phone's own voice; also reports when every word is spoken ----

    private var voice: android.speech.tts.TextToSpeech? = null

    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")!!; val file = File(call.argument<String>("path")!!)
        val words = ArrayList<Long>()
        lateinit var tts: android.speech.tts.TextToSpeech
        var answered = false                    // on the main thread only; some voices report twice, or never
        fun answer(give: () -> Unit) = main.post { if (!answered) { answered = true; give(); tts.shutdown() } }
        fun fail(m: String) { answer { result.error("VOICE", m, null) } }
        main.postDelayed({ fail("the voice of this phone does not answer") }, 30000L + text.length * 60L)
        tts = android.speech.tts.TextToSpeech(activity) { status ->
            if (status != android.speech.tts.TextToSpeech.SUCCESS) { fail("this phone has no voice installed"); return@TextToSpeech }
            val locale = java.util.Locale.forLanguageTag(call.argument<String>("language")!!)
            if (tts.setLanguage(locale) < 0) { fail("this phone has no ${locale.displayLanguage} voice installed"); return@TextToSpeech }
            tts.setPitch(call.argument<Double>("pitch")!!.toFloat()); tts.setSpeechRate(call.argument<Double>("rate")!!.toFloat())
            var rate = 24000
            tts.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onBeginSynthesis(id: String?, r: Int, format: Int, channels: Int) { rate = r }
                override fun onRangeStart(id: String?, start: Int, end: Int, frame: Int) { words.add(start.toLong()); words.add(end.toLong()); words.add(frame * 1000000L / rate) }
                override fun onDone(id: String?) { answer { result.success(words.toLongArray()) } }
                @Deprecated("Deprecated in Java") override fun onError(id: String?) { fail("the voice could not be created") }
                override fun onError(id: String?, code: Int) { fail("the voice could not be created") }
            })
            file.parentFile?.mkdirs()
            if (tts.synthesizeToFile(text, android.os.Bundle(), file, "cutvex") != android.speech.tts.TextToSpeech.SUCCESS) fail("the voice could not be created")
        }
        voice = tts
    }

    /** Translates on the phone. The language pack is downloaded once, about 30 MB. */
    private fun translate(call: MethodCall, result: MethodChannel.Result) = background(result) {
        val options = com.google.mlkit.nl.translate.TranslatorOptions.Builder()
            .setSourceLanguage(call.argument<String>("from")!!).setTargetLanguage(call.argument<String>("to")!!).build()
        val t = com.google.mlkit.nl.translate.Translation.getClient(options)
        try {
            try { com.google.android.gms.tasks.Tasks.await(t.downloadModelIfNeeded(), 180, java.util.concurrent.TimeUnit.SECONDS) }
            catch (e: Exception) { throw IllegalStateException("the language pack could not be downloaded") }
            call.argument<List<String>>("texts")!!.map { com.google.android.gms.tasks.Tasks.await(t.translate(it), 60, java.util.concurrent.TimeUnit.SECONDS) }
        } finally { t.close() }
    }

    private fun <T> listen(call: MethodCall, work: (PcmFile) -> T): T {
        val pcm = Listen.open(activity, call.argument<String>("uri")!!)
        try { return work(pcm) } finally { pcm.release() }
    }

    // ---- finished work: gallery and sharing ----

    /** Puts a finished file into the phone's gallery or music and returns its address. */
    private fun publish(file: File, mime: String): String {
        val kind = mime.substringBefore('/')
        val folder = when (kind) { "audio" -> android.os.Environment.DIRECTORY_MUSIC; "image" -> android.os.Environment.DIRECTORY_PICTURES; else -> android.os.Environment.DIRECTORY_MOVIES }
        val r = activity.contentResolver
        if (Build.VERSION.SDK_INT >= 29) {
            val table = when (kind) { "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI; "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI; else -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI }
            val v = android.content.ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, file.name); put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/Cutvex"); put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = r.insert(table, v) ?: throw IllegalStateException("the gallery did not accept the file")
            try { r.openOutputStream(uri)!!.use { o -> file.inputStream().use { it.copyTo(o) } } }
            catch (e: Exception) { r.delete(uri, null, null); throw IllegalStateException("there is not enough free space") }
            r.update(uri, android.content.ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            return uri.toString()
        }
        @Suppress("DEPRECATION")
        val to = File(android.os.Environment.getExternalStoragePublicDirectory(folder), "Cutvex/${file.name}")
        to.parentFile?.mkdirs()
        file.copyTo(to, true)
        val done = java.util.concurrent.CountDownLatch(1); var uri: Uri? = null
        android.media.MediaScannerConnection.scanFile(activity, arrayOf(to.path), arrayOf(mime)) { _, u -> uri = u; done.countDown() }
        done.await(10, java.util.concurrent.TimeUnit.SECONDS)
        return uri?.toString() ?: throw IllegalStateException("the gallery did not accept the file")
    }

    private fun share(call: MethodCall) {
        val send = Intent(Intent.ACTION_SEND).setType(call.argument<String>("mime"))
            .putExtra(Intent.EXTRA_STREAM, Uri.parse(call.argument<String>("uri"))).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = android.content.ClipData.newRawUri("", Uri.parse(call.argument<String>("uri")))
        activity.startActivity(Intent.createChooser(send, null))
    }

    /** One finished picture of the project, for covers. */
    /** Several moments of a project side by side in one small file: the moving preview of a template. */
    private fun filmstrip(call: MethodCall): Boolean {
        val w = call.argument<Int>("width")!!; val h = call.argument<Int>("height")!!; val times = call.argument<List<Number>>("timesUs")!!.map { it.toLong() }
        val egl = Egl(); val t = NativeTimeline(call.argument<String>("json")!!); val c = Compositor(activity); val canvas = Tex(w, h)
        val all = Bitmap.createBitmap(w * times.size, h, Bitmap.Config.ARGB_8888); val sheet = android.graphics.Canvas(all)
        try {
            val px = java.nio.ByteBuffer.allocateDirect(w * h * 4); val one = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            for ((i, us) in times.withIndex()) {
                c.draw(t, us, w, h, canvas); canvas.target(clear = false)
                px.position(0)
                android.opengl.GLES30.glReadPixels(0, 0, w, h, android.opengl.GLES30.GL_RGBA, android.opengl.GLES30.GL_UNSIGNED_BYTE, px)
                px.position(0); one.copyPixelsFromBuffer(px)
                sheet.drawBitmap(one, Matrix().apply { postScale(1f, -1f); postTranslate(i * w.toFloat(), h.toFloat()) }, null)
            }
            write(all, call.argument<String>("path")!!)
        } finally { canvas.release(); c.release(); t.release(); egl.release() }
        return true
    }

    private fun still(call: MethodCall): Boolean {
        val w = call.argument<Int>("width")!!; val h = call.argument<Int>("height")!!
        val egl = Egl(); val t = NativeTimeline(call.argument<String>("json")!!); val c = Compositor(activity); val canvas = Tex(w, h)
        try {
            c.draw(t, long(call, "posUs"), w, h, canvas)
            val px = java.nio.ByteBuffer.allocateDirect(w * h * 4)
            android.opengl.GLES30.glReadPixels(0, 0, w, h, android.opengl.GLES30.GL_RGBA, android.opengl.GLES30.GL_UNSIGNED_BYTE, px)
            val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { it.copyPixelsFromBuffer(px) }
            write(Bitmap.createBitmap(b, 0, 0, w, h, Matrix().apply { postScale(1f, -1f) }, false), call.argument<String>("path")!!)
        } finally { canvas.release(); c.release(); t.release(); egl.release() }
        return true
    }

    // ---- files: subtitles, fonts and sounds go through Android's own file chooser ----

    @Suppress("DEPRECATION")
    private fun open(call: MethodCall, result: MethodChannel.Result) {
        opening?.success(null)
        opening = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, call.argument<List<String>>("mimes")!!.toTypedArray())
        try { activity.startActivityForResult(intent, OPEN) } catch (e: Exception) { opening = null; result.error("NO_PICKER", "this phone has no file chooser", null) }
    }

    @Suppress("DEPRECATION")
    private fun save(call: MethodCall, result: MethodChannel.Result) {
        saving = File(call.argument<String>("path")!!) to result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType(call.argument<String>("mime")).putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        try { activity.startActivityForResult(intent, SAVE) } catch (e: Exception) { saving = null; result.error("NO_PICKER", "this phone has no file chooser", null) }
    }

    private fun opened(uri: Uri?) {
        val result = opening ?: return
        opening = null
        if (uri == null) { result.success(null); return }
        background(result) {
            val name = name(uri)
            val copy = File(activity.cacheDir, "opened/${System.nanoTime()}_${name.replace(Regex("[^A-Za-z0-9._-]"), "_")}")
            copy.parentFile?.mkdirs()
            activity.contentResolver.openInputStream(uri)!!.use { i -> copy.outputStream().use { i.copyTo(it) } }
            mapOf("name" to name, "path" to copy.path)
        }
    }

    private fun saved(uri: Uri?) {
        val (file, result) = saving ?: return
        saving = null
        if (uri == null) { result.success(false); return }
        background(result) { activity.contentResolver.openOutputStream(uri)!!.use { o -> file.inputStream().use { it.copyTo(o) } }; true }
    }

    // ---- voice recording ----

    private fun record(call: MethodCall, result: MethodChannel.Result) {
        val begin = {
            try {
                recorder = Recorder(File(call.argument<String>("path")!!)) { level -> main.post { channel.invokeMethod("level", level) } }
                result.success(true)
            } catch (e: Exception) { result.error("MICROPHONE", "the microphone could not be opened", null) }
        }
        if (activity.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED) begin()
        else {
            asking = {
                if (activity.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED) begin()
                else result.success(false)
            }
            activity.requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), REQUEST)
        }
    }

    fun onPermission(code: Int) { if (code == REQUEST) { asking?.invoke(); asking = null } }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (requestCode == OPEN) { opened(uri); return true }
        if (requestCode == SAVE) { saved(uri); return true }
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
        if (mime.startsWith("audio/") || mime == "application/ogg") return retriever(uri) { r ->
            val ms = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            require(ms > 0) { "the sound cannot be read" }
            mapOf("type" to "audio", "mime" to mime, "name" to name(uri), "durationUs" to ms * 1000, "hasAudio" to true, "width" to 0, "height" to 0)
        }
        require(mime.startsWith("video/")) { "not a photo, video or sound" }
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
                small(r, t, height)?.let { write(shrink(it, height), paths[i]) }
            }
        }
        return true
    }

    /** Asks for a small picture right away: a full 4K one takes 33 MB each time, which makes a cheap phone stutter. */
    private fun small(r: MediaMetadataRetriever, us: Long, height: Int): Bitmap? {
        if (Build.VERSION.SDK_INT >= 27) try {
            val turn = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            var w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            var h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            if (turn % 180 != 0) { val x = w; w = h; h = x }
            if (h > height * 2 && w > 0) r.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, maxOf(2, w * height / h), height)?.let { return it }
        } catch (_: Exception) {}
        return r.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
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
            for ((w, h) in listOf(1280 to 720, 1334 to 750, 1920 to 1080, 2560 to 1440, 3840 to 2160)) {
                if (video.isSizeSupported(w, h) || video.isSizeSupported(w + w % 16, (h + 15) / 16 * 16)) largest = maxOf(largest, h)
            }
        }
        val hevc = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { i -> i.isEncoder && i.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true) } }
        // Compiles every shader once now, so the first edit does not stutter.
        try { val e = Egl(); try { Compositor(activity).release() } finally { e.release() } } catch (x: Exception) { android.util.Log.e("Cutvex", "warm-up", x) }
        return mapOf("maxShortSide" to largest, "hevc" to hevc)
    }

    private companion object {
        const val REQUEST = 7101
        const val OPEN = 7102
        const val SAVE = 7103
    }
}

/** Records the microphone to a WAV file and reports the level for the live waveform. */
@android.annotation.SuppressLint("MissingPermission")
class Recorder(private val file: File, private val onLevel: (Double) -> Unit) {
    @Volatile private var running = true
    private val size = android.media.AudioRecord.getMinBufferSize(RATE, android.media.AudioFormat.CHANNEL_IN_MONO, android.media.AudioFormat.ENCODING_PCM_16BIT)
    private val mic = android.media.AudioRecord(android.media.MediaRecorder.AudioSource.MIC, RATE,
        android.media.AudioFormat.CHANNEL_IN_MONO, android.media.AudioFormat.ENCODING_PCM_16BIT, maxOf(size, 9600))
    private val thread: Thread

    init {
        check(mic.state == android.media.AudioRecord.STATE_INITIALIZED) { mic.release(); "microphone" }
        file.parentFile?.mkdirs()
        mic.startRecording()
        thread = Thread {
            java.io.RandomAccessFile(file, "rw").use { f ->
                f.setLength(0); f.write(ByteArray(44))
                val b = ShortArray(960); val bytes = java.nio.ByteBuffer.allocate(1920).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                var total = 0; var peak = 0; var blocks = 0
                while (running) {
                    val n = mic.read(b, 0, b.size)
                    if (n <= 0) break
                    bytes.clear()
                    for (i in 0 until n) { bytes.putShort(b[i]); peak = maxOf(peak, kotlin.math.abs(b[i].toInt())) }
                    f.write(bytes.array(), 0, n * 2); total += n * 2
                    if (++blocks % 2 == 0) { onLevel(peak / 32768.0); peak = 0 }
                }
                val h = java.nio.ByteBuffer.allocate(44).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                h.put("RIFF".toByteArray()).putInt(36 + total).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
                    .putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16).put("data".toByteArray()).putInt(total)
                f.seek(0); f.write(h.array())
            }
        }.also { it.start() }
    }

    fun stop(result: MethodChannel.Result) {
        running = false
        Thread { thread.join(1000); try { mic.stop() } catch (_: Exception) {}; mic.release(); Handler(Looper.getMainLooper()).post { result.success(file.path) } }.start()
    }
}
