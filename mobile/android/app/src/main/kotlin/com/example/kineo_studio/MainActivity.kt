package com.example.kineo_studio

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Android may rebuild this screen at any time, for example when the phone's theme changes. Everything the user
 * is working on belongs to [Studio], which lives on until the app is really closed.
 */
class MainActivity : FlutterActivity() {
    private class Studio(activity: Activity) {
        val engine = FlutterEngine(activity.applicationContext)
        val library = MediaLibrary(activity, engine.dartExecutor.binaryMessenger)
        val preview = PreviewPlayer(activity, engine.dartExecutor.binaryMessenger, engine.renderer)
        val exporter = Exporter(activity, engine.dartExecutor.binaryMessenger)

        fun close() {
            library.dispose(); preview.dispose(); exporter.dispose()
            engine.destroy()
        }
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        // The automatic test uses this to check that a refused effect never hides the video.
        intent?.getStringExtra("refuseShaders")?.let { Program.refuse = it.split(',').toSet() }
        if (intent?.hasExtra("checkStyles") == true) Thread {
            val egl = Egl()
            try { android.util.Log.i("Cutvex", "styles: " + Effects(applicationContext, TexPool(), Program(this, "copy.frag"), Program(this, "blur.frag")).checkAll()) }
            catch (e: Exception) { android.util.Log.e("Cutvex", "styles", e) } finally { egl.release() }
        }.start()
        val s = studio ?: Studio(this).also { studio = it }
        s.library.activity = this; s.preview.activity = this; s.exporter.activity = this
        return s.engine
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        keep(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        keep(intent)
        super.onNewIntent(intent)
    }

    private fun keep(intent: Intent?) {
        val d = intent?.data ?: return
        if (d.scheme == "cutvex") Sending.link = d.toString()
    }

    override fun onDestroy() {
        val closing = isFinishing && studio?.library?.activity === this
        super.onDestroy()
        if (closing) { studio?.close(); studio = null }
    }

    override fun onResume() {
        super.onResume()
        studio?.preview?.refresh()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        @Suppress("DEPRECATION")
        if (level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW || level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL || level >= android.content.ComponentCallbacks2.TRIM_MEMORY_BACKGROUND) studio?.preview?.trim()
    }

    override fun onPause() {
        studio?.preview?.pause()
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        studio?.library?.onPermission(requestCode)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (studio?.library?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private companion object { var studio: Studio? = null }
}
