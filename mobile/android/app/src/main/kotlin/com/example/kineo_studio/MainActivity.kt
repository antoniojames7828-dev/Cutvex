package com.example.kineo_studio

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var library: MediaLibrary? = null
    private var preview: PreviewPlayer? = null
    private var exporter: Exporter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The automatic test uses this to check that a refused effect never hides the video.
        intent?.getStringExtra("refuseShaders")?.let { Program.refuse = it.split(',').toSet() }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        library = MediaLibrary(this, messenger)
        preview = PreviewPlayer(this, messenger, flutterEngine.renderer)
        exporter = Exporter(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        library?.dispose()
        preview?.dispose()
        exporter?.dispose()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        preview?.refresh()
    }

    override fun onPause() {
        preview?.pause()
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        library?.onPermission(requestCode)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (library?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }
}
