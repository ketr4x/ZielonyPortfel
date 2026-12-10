package dev.ketr4x.zielony_portfel

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.view.WindowManager
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "dev.ketr4x.zielony_portfel/native"
        private const val REQ_PICK_BACKUP_FOLDER = 9101
        private const val REQ_PICK_JSON_FILE = 9102
    }

    private var pendingFolderResult: MethodChannel.Result? = null
    private var pendingJsonFileResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register crash-proof Hybrid Composition Android WebView PlatformView.
        flutterEngine.platformViewsController.registry.registerViewFactory(
            SafeWebViewPlatformView.VIEW_TYPE,
            SafeWebViewFactory(flutterEngine.dartExecutor.binaryMessenger)
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickBackupFolder" -> {
                        if (pendingFolderResult != null) {
                            result.error("BUSY", "Folder picker already active", null)
                            return@setMethodCallHandler
                        }
                        pendingFolderResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_PICK_BACKUP_FOLDER)
                    }

                    "writeBackupToFolder" -> {
                        val treeUriStr = call.argument<String>("treeUri")
                        val fileName =
                            call.argument<String>("fileName") ?: "zielony_portfel_backup.json"
                        val content = call.argument<String>("content") ?: ""
                        if (treeUriStr.isNullOrEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }

                        Thread {
                            val ok = writeBackupSaf(treeUriStr, fileName, content)
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }

                    "pickJsonFile" -> {
                        if (pendingJsonFileResult != null) {
                            result.error("BUSY", "File picker already active", null)
                            return@setMethodCallHandler
                        }
                        pendingJsonFileResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf("application/json", "text/plain", "*/*")
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_PICK_JSON_FILE)
                    }

                    "setCheckoutScreenMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val maxBrightness = call.argument<Boolean>("maxBrightness") ?: true
                        runOnUiThread {
                            applyCheckoutScreenMode(enabled, maxBrightness)
                            result.success(null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_BACKUP_FOLDER) {
            val callback = pendingFolderResult
            pendingFolderResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val treeUri = data.data!!
                val flags = data.flags and
                    (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                try {
                    contentResolver.takePersistableUriPermission(
                        treeUri,
                        if (flags != 0) flags else (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    )
                } catch (_: SecurityException) {
                    // Best-effort permission persistence
                }
                val folderName =
                    DocumentFile.fromTreeUri(this, treeUri)?.name ?: treeUri.lastPathSegment ?: treeUri.toString()
                callback?.success(
                    mapOf(
                        "uri" to treeUri.toString(),
                        "name" to folderName
                    )
                )
            } else {
                callback?.success(null)
            }
            return
        }
        if (requestCode == REQ_PICK_JSON_FILE) {
            val callback = pendingJsonFileResult
            pendingJsonFileResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val uri = data.data!!
                Thread {
                    val text = try {
                        contentResolver.openInputStream(uri)?.use { input ->
                            input.bufferedReader(StandardCharsets.UTF_8).readText()
                        }
                    } catch (_: Exception) {
                        null
                    }
                    runOnUiThread { callback?.success(text) }
                }.start()
            } else {
                callback?.success(null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun writeBackupSaf(treeUriStr: String, fileName: String, content: String): Boolean {
        return try {
            val treeUri = Uri.parse(treeUriStr)
            val root = DocumentFile.fromTreeUri(this, treeUri) ?: return false
            if (!root.canWrite()) return false

            var target = root.findFile(fileName)
            if (target == null) {
                target = root.createFile("application/json", fileName)
            }
            if (target == null) return false

            contentResolver.openOutputStream(target.uri, "wt")?.use { out ->
                out.write(content.toByteArray(StandardCharsets.UTF_8))
                out.flush()
            } ?: return false
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun applyCheckoutScreenMode(enabled: Boolean, maxBrightness: Boolean) {
        val params = window.attributes
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            params.screenBrightness = if (maxBrightness) {
                1.0f
            } else {
                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            }
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            params.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        }
        window.attributes = params
    }
}
