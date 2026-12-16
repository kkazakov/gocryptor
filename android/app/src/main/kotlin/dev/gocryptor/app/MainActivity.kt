package dev.gocryptor.app

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.provider.MediaStore
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.view.WindowManager
import dev.gocryptor.app.video.GocryptfsNative
import dev.gocryptor.app.video.VideoHost
import dev.gocryptor.app.video.VideoViewFactory
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var videoHost: VideoHost? = null

    companion object {
        private const val REQ_PERMISSION_SETTINGS = 1001
        private const val REQ_PERMISSION_LEGACY = 1002
        private const val REQ_PICK_FOLDER = 1003
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Load the Go core once for the whole process, before Dart FFI or JNI touches it.
        System.loadLibrary("gocryptfs")
        super.onCreate(savedInstanceState)
        window.decorView.defaultFocusHighlightEnabled = false
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            REQ_PERMISSION_SETTINGS -> {
                val r = pendingPermissionResult
                pendingPermissionResult = null
                r?.success(hasStoragePermission())
            }
            REQ_PICK_FOLDER -> {
                val r = pendingPickResult
                pendingPickResult = null
                if (r == null) return
                if (resultCode != Activity.RESULT_OK || data?.data == null) {
                    r.success(null)
                    return
                }
                val path = try {
                    treeUriToPath(data.data!!)
                } catch (e: Exception) {
                    null
                }
                if (path == null) {
                    r.error("not_local", "Choose a folder on this device's internal storage or SD card.", null)
                } else {
                    r.success(path)
                }
            }
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == REQ_PERMISSION_LEGACY) {
            val r = pendingPermissionResult
            pendingPermissionResult = null
            r?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
        } else {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val host = VideoHost(messenger)
        videoHost = host
        flutterEngine.platformViewsController.registry.registerViewFactory(
            VideoHost.VIEW_TYPE,
            VideoViewFactory(host)
        )

        MethodChannel(messenger, "dev.gocryptor.app/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasStoragePermission" -> result.success(hasStoragePermission())
                "requestStoragePermission" -> requestStoragePermission(result)
                "pickFolder" -> pickFolder(result)
                "setSecureFlag" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    setSecureFlag(enabled)
                    result.success(null)
                }
                "listDeviceMedia" -> listDeviceMedia(result)
                "importMedia" -> {
                    val sessionId = call.argument<Number>("sessionId")?.toInt() ?: -1
                    val dirPath = call.argument<String>("dirPath") ?: "/"
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    val uris = call.argument<List<String>>("uris") ?: emptyList()
                    val move = call.argument<Boolean>("move") ?: false
                    importMedia(sessionId, dirPath, paths, uris, move, result)
                }
                "scanPaths" -> {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    try {
                        if (paths.isNotEmpty()) {
                            MediaScannerConnection.scanFile(this, paths.toTypedArray(), null, null)
                        }
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("scan_failed", e.message ?: "Could not refresh media index.", null)
                    }
                }
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrEmpty()) {
                        result.error("bad_url", "Missing URL", null)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("open_url_failed", e.message ?: "No app can open this link", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasStoragePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestStoragePermission(result: MethodChannel.Result) {
        if (hasStoragePermission()) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.error("busy", "A permission request is already open.", null)
            return
        }
        pendingPermissionResult = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val intent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:$packageName")
            )
            try {
                startActivityForResult(intent, REQ_PERMISSION_SETTINGS)
            } catch (e: Exception) {
                try {
                    startActivityForResult(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), REQ_PERMISSION_SETTINGS)
                } catch (e2: Exception) {
                    pendingPermissionResult = null
                    result.success(false)
                }
            }
        } else {
            requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE), REQ_PERMISSION_LEGACY)
        }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("busy", "The folder picker is already open.", null)
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, REQ_PICK_FOLDER)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("picker", e.message ?: "Could not open the folder picker.", null)
        }
    }

    private fun setSecureFlag(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    // ---------------- in-app device media picker + import ----------------

    private fun listDeviceMedia(result: MethodChannel.Result) {
        Thread {
            try {
                val items = ArrayList<Map<String, Any?>>()
                val collections = listOf(
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI to false,
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI to true,
                )
                for ((collection, isVideo) in collections) {
                    val projection = arrayOf(
                        MediaStore.MediaColumns._ID,
                        MediaStore.MediaColumns.DATA,
                        MediaStore.MediaColumns.DISPLAY_NAME,
                        MediaStore.MediaColumns.SIZE,
                        MediaStore.MediaColumns.DATE_MODIFIED,
                    )
                    try {
                        contentResolver.query(
                            collection,
                            projection,
                            null,
                            null,
                            "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
                        )?.use { cursor ->
                            val idCol = cursor.getColumnIndex(MediaStore.MediaColumns._ID)
                            val dataCol = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                            val nameCol = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                            val sizeCol = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
                            val dateCol = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                            while (cursor.moveToNext()) {
                                val path = if (dataCol >= 0) cursor.getString(dataCol) else null
                                if (path.isNullOrEmpty()) continue
                                val file = java.io.File(path)
                                if (!file.isFile || !file.canRead()) continue
                                val name = (if (nameCol >= 0) cursor.getString(nameCol) else null) ?: file.name
                                val size = if (sizeCol >= 0) cursor.getLong(sizeCol) else file.length()
                                val mtimeSec = if (dateCol >= 0) cursor.getLong(dateCol) else file.lastModified() / 1000
                                val rowId = if (idCol >= 0) cursor.getLong(idCol) else -1L
                                val uriStr = if (rowId >= 0) ContentUris.withAppendedId(collection, rowId).toString() else null
                                items.add(
                                    mapOf(
                                        "path" to path,
                                        "uri" to uriStr,
                                        "name" to name,
                                        "size" to size,
                                        "mtime" to mtimeSec * 1000,
                                        "isVideo" to isVideo,
                                    )
                                )
                            }
                        }
                    } catch (_: Exception) {
                        // Collection unavailable or not permitted; try the other one.
                    }
                }
                items.sortByDescending { (it["mtime"] as? Long) ?: 0L }
                runOnUiThread { result.success(items) }
            } catch (e: Exception) {
                runOnUiThread { result.error("media_query_failed", e.message ?: "Could not read device media.", null) }
            }
        }.start()
    }

    private fun importMedia(
        sessionId: Int,
        dirPath: String,
        paths: List<String>,
        uris: List<String>,
        move: Boolean,
        result: MethodChannel.Result,
    ) {
        if (sessionId < 0) {
            result.error("import_failed", "The vault is locked.", null)
            return
        }
        Thread {
            val created = ArrayList<String>()
            try {
                for ((index, raw) in paths.withIndex()) {
                    val src = java.io.File(raw)
                    if (!src.isFile) throw java.io.IOException("A selected file is no longer available.")
                    val cleanName = sanitizeName(src.name)
                    val name = uniqueVaultName(sessionId, dirPath, cleanName)
                    val target = vaultJoin(dirPath, name)
                    val handle = GocryptfsNative.createFile(sessionId, target.toByteArray(Charsets.UTF_8), 420)
                    if (handle < 0) throw java.io.IOException("Could not create “$name” in the vault.")
                    var ok = false
                    try {
                        var offset = 0L
                        src.inputStream().use { input ->
                            val buf = ByteArray(64 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n < 0) break
                                if (n == 0) continue
                                val w = GocryptfsNative.write(sessionId, handle, offset, buf, n)
                                if (w != n) throw java.io.IOException("Could not write “$name”. Is the vault still unlocked?")
                                offset += w.toLong()
                            }
                        }
                        ok = true
                    } finally {
                        GocryptfsNative.closeFile(sessionId, handle)
                        if (!ok) GocryptfsNative.unlink(sessionId, target.toByteArray(Charsets.UTF_8))
                    }
                    if (move) {
                        var deleted = false
                        val uriStr = uris.getOrNull(index)
                        if (!uriStr.isNullOrEmpty()) {
                            try {
                                deleted = contentResolver.delete(Uri.parse(uriStr), null, null) > 0
                            } catch (_: Exception) {
                            }
                        }
                        if (!deleted) {
                            deleted = try {
                                src.delete()
                            } catch (_: Exception) {
                                false
                            }
                        }
                        if (!deleted) {
                            GocryptfsNative.unlink(sessionId, target.toByteArray(Charsets.UTF_8))
                            throw java.io.IOException("Could not remove the original “${src.name}” from this device.")
                        }
                    }
                    created.add(name)
                }
                runOnUiThread { result.success(created) }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error(
                        "import_failed",
                        e.message ?: "Import failed.",
                        mapOf("created" to created)
                    )
                }
            }
        }.start()
    }

    private fun sanitizeName(name: String): String {
        var n = name.replace('/', '_').replace('\u0000', '_').trim()
        if (n.isEmpty() || n == "." || n == "..") n = "imported"
        return n
    }

    private fun vaultJoin(dir: String, name: String): String {
        val d = if (dir.isEmpty()) "/" else dir
        return if (d == "/") "/$name" else "${d.trimEnd('/')}/$name"
    }

    private fun uniqueVaultName(sessionId: Int, dirPath: String, desired: String): String {
        var candidate = desired
        var i = 1
        while (GocryptfsNative.exists(sessionId, vaultJoin(dirPath, candidate).toByteArray(Charsets.UTF_8))) {
            val dot = desired.lastIndexOf('.')
            candidate = if (dot > 0) {
                "${desired.substring(0, dot)} ($i)${desired.substring(dot)}"
            } else {
                "$desired ($i)"
            }
            i++
        }
        return candidate
    }

    /** Maps an external-storage SAF tree URI to a POSIX path usable by libgocryptfs. */
    private fun treeUriToPath(uri: Uri): String? {
        if (uri.authority != "com.android.externalstorage.documents") return null
        val docId = DocumentsContract.getTreeDocumentId(uri)
        if (docId.startsWith("raw:")) return docId.removePrefix("raw:")
        val sep = docId.indexOf(':')
        val volume = if (sep >= 0) docId.substring(0, sep) else docId
        val rel = if (sep >= 0) docId.substring(sep + 1) else ""
        if (volume.isEmpty()) return null
        val base: String? = if (volume.equals("primary", ignoreCase = true)) {
            Environment.getExternalStorageDirectory().absolutePath
        } else {
            val sm = getSystemService(StorageManager::class.java)
            val volumes = sm.storageVolumes
            val sv = volumes.firstOrNull { storageVolume ->
                val uuid = storageVolume.uuid
                uuid != null && uuid.equals(volume, ignoreCase = true)
            } ?: volumes.firstOrNull { storageVolume ->
                val uuid = storageVolume.uuid
                uuid != null && uuid.replace("-", "").equals(volume.replace("-", ""), ignoreCase = true)
            }
            sv?.directory?.absolutePath ?: ("/storage/$volume").takeIf { java.io.File(it).isDirectory }
        }
        if (base == null) return null
        return if (rel.isEmpty()) base else "$base/$rel"
    }
}
