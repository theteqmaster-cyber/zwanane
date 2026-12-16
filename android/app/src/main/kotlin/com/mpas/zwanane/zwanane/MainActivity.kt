package com.mpas.zwanane.zwanane

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.print.pdf.PrintedPdfDocument
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.concurrent.Executors
import kotlin.system.exitProcess

class MainActivity : FlutterActivity() {
    companion object {
        var instance: MainActivity? = null
            private set
        private const val CHANNEL = "com.mpas.zwanane/background_service"
        private const val PDF_CHANNEL = "com.mpas.zwanane/pdf_renderer"
        private const val REQUEST_CAPTURE_PHOTO = 41855
        private const val CAPTURE_PREFS = "zwanane_capture_prefs"
        private const val KEY_PENDING_PATH = "pending_capture_path"
        private const val KEY_PENDING_GROUP = "pending_capture_group"
        private const val KEY_RECOVERED_QUEUE = "pending_recovered_receipts"
    }

    private var multicastLock: WifiManager.MulticastLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wifiNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var methodChannel: MethodChannel? = null
    private val pdfExecutor = Executors.newSingleThreadExecutor()
    private val pendingSharedFiles = mutableListOf<String>()
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingCapturePath: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        instance = this

        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("zwanane_multicast_lock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
            val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi?.createWifiLock(lockMode, "zwanane_activity_wifi_lock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) {}

        // Ensure local Wi-Fi routing works on Samsung One UI / Android 14+ even when Wi-Fi has no internet
        ensureLocalWifiRouting()

        // Automatically ensure background service runs
        try {
            ZwananeBackgroundService.startService(this, "Mesh active", 0)
            TimioNotificationHelper.ensureChannels(this)
        } catch (_: Exception) {}

        // Request Android 13+ notification permission once so Timio lockscreen & nudge alerts show reliably
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 41856)
                }
            } catch (_: Exception) {}
        }

        // Handle any incoming Android Share Sheet intent on cold start
        handleIncomingShareIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingShareIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        ensureLocalWifiRouting()
    }

    private fun handleIncomingShareIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
            }
            if (uri != null) uris.add(uri)
        } else if (action == Intent.ACTION_SEND_MULTIPLE) {
            @Suppress("DEPRECATION")
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (list != null) uris.addAll(list)
        }

        if (uris.isEmpty()) return

        val importDir = File(cacheDir, "shared_imports")
        if (!importDir.exists()) importDir.mkdirs()

        var addedAny = false
        for (uri in uris) {
            try {
                val displayName = resolveDisplayName(uri) ?: "shared_${System.currentTimeMillis()}"
                val safeName = displayName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                val destFile = File(importDir, safeName)
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(destFile).use { output ->
                        input.copyTo(output)
                    }
                }
                if (destFile.exists() && destFile.length() > 0) {
                    synchronized(pendingSharedFiles) {
                        if (!pendingSharedFiles.contains(destFile.absolutePath)) {
                            pendingSharedFiles.add(destFile.absolutePath)
                            addedAny = true
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        // Clear action so rotation doesn't re-import the same intent
        intent.action = Intent.ACTION_MAIN

        if (addedAny) {
            try {
                methodChannel?.invokeMethod("onSharedFilesUpdated", null)
            } catch (_: Exception) {}
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        if (uri.scheme == "content") {
            try {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) {
                            val name = cursor.getString(idx)
                            if (!name.isNullOrBlank()) return name
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    /**
     * Saves a local file into the user's public Android Downloads folder using MediaStore.Downloads
     * on Android 10+ (API 29+) or public Download directory on Android 9 and below.
     */
    private fun saveFileToPublicDownloads(sourcePath: String, fileName: String, mimeType: String): String? {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) return null

        val safeName = fileName.replace(Regex("[\\\\/:*?\"<>|]"), "_").ifBlank { srcFile.name }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType.ifBlank { "application/octet-stream" })
                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = applicationContext.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    resolver.openOutputStream(uri)?.use { outStream ->
                        FileInputStream(srcFile).use { inStream ->
                            inStream.copyTo(outStream)
                        }
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                    return "Downloads/$safeName"
                }
            } catch (_: Exception) {}
        }

        // Fallback to direct /storage/emulated/0/Download
        try {
            @Suppress("DEPRECATION")
            val dlDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!dlDir.exists()) dlDir.mkdirs()
            var target = File(dlDir, safeName)
            if (target.exists()) {
                val dot = safeName.lastIndexOf('.')
                val base = if (dot > 0) safeName.substring(0, dot) else safeName
                val ext = if (dot > 0) safeName.substring(dot) else ""
                var i = 1
                while (target.exists()) {
                    target = File(dlDir, "$base ($i)$ext")
                    i++
                }
            }
            srcFile.copyTo(target, overwrite = true)
            return "Downloads/${target.name}"
        } catch (_: Exception) {}

        return null
    }

    /**
     * On Samsung One UI (Android 14/15/16, e.g. Galaxy A17), when connected to a local Wi-Fi or
     * mobile hotspot without internet while Mobile Data is enabled, Android routes outgoing TCP
     * connections over Cellular (rmnet) instead of Wi-Fi (wlan0).
     * Binding the process to the active Wi-Fi network when Wi-Fi is unvalidated ensures local
     * P2P / MShare transfers on 192.168.x.x / 10.x.x.x always reach peers over Wi-Fi.
     */
    private fun ensureLocalWifiRouting(): Boolean {
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false

            var candidateWifi: Network? = null
            @Suppress("DEPRECATION")
            for (net in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(net) ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                ) {
                    candidateWifi = net
                    break
                }
            }

            if (candidateWifi != null) {
                val activeNet = cm.activeNetwork
                val activeCaps = if (activeNet != null) cm.getNetworkCapabilities(activeNet) else null
                val activeIsWifi = activeCaps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                if (!activeIsWifi) {
                    cm.bindProcessToNetwork(candidateWifi)
                }
                registerWifiCleanupCallback(cm)
                return true
            } else {
                cm.bindProcessToNetwork(null)
            }
        } catch (_: Exception) {}
        return false
    }

    private fun registerWifiCleanupCallback(cm: ConnectivityManager) {
        if (wifiNetworkCallback != null) return
        try {
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .build()
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    ensureLocalWifiRouting()
                }

                override fun onLost(network: Network) {
                    try {
                        cm.bindProcessToNetwork(null)
                    } catch (_: Exception) {}
                }
            }
            wifiNetworkCallback = cb
            cm.registerNetworkCallback(req, cb)
        } catch (_: Exception) {}
    }

    private fun getLocalIpv4Addresses(): List<String> {
        val ips = linkedSetOf<String>()

        // 1. ConnectivityManager LinkProperties (Android 10-16+ official API)
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                @Suppress("DEPRECATION")
                for (net in cm.allNetworks) {
                    val caps = cm.getNetworkCapabilities(net)
                    val isCellularOnly = caps != null &&
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) &&
                        !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                        !caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                    if (isCellularOnly) continue

                    val props = cm.getLinkProperties(net) ?: continue
                    for (linkAddr in props.linkAddresses) {
                        val addr = linkAddr.address
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            val host = addr.hostAddress
                            if (!host.isNullOrEmpty() && isPrivateLanIp(host)) {
                                ips.add(host)
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        // 2. WifiManager ConnectionInfo fallback
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            val ipInt = wifi?.connectionInfo?.ipAddress ?: 0
            if (ipInt != 0) {
                val ipStr = String.format(
                    java.util.Locale.US,
                    "%d.%d.%d.%d",
                    ipInt and 0xff,
                    ipInt shr 8 and 0xff,
                    ipInt shr 16 and 0xff,
                    ipInt shr 24 and 0xff
                )
                if (ipStr != "0.0.0.0" && isPrivateLanIp(ipStr)) {
                    ips.add(ipStr)
                }
            }
        } catch (_: Exception) {}

        // 3. Java NetworkInterface enumeration (catches Hotspot interfaces like swlan0, ap0, wlan1)
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            while (interfaces != null && interfaces.hasMoreElements()) {
                val iface = interfaces.nextElement()
                val name = iface.name?.lowercase() ?: ""
                if (name.startsWith("rmnet") || name.startsWith("ccmni") || name.startsWith("dummy")) {
                    continue
                }
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val host = addr.hostAddress
                        if (!host.isNullOrEmpty() && isPrivateLanIp(host)) {
                            ips.add(host)
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        return ips.toList()
    }

    private fun isPrivateLanIp(ip: String): Boolean {
        if (ip.startsWith("192.168.") || ip.startsWith("10.")) return true
        if (ip.startsWith("172.")) {
            val parts = ip.split(".")
            val second = parts.getOrNull(1)?.toIntOrNull() ?: return false
            return second in 16..31
        }
        return false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val status = call.argument<String>("status") ?: "Mesh active"
                    val peerCount = call.argument<Int>("peerCount") ?: 0
                    ensureLocalWifiRouting()
                    ZwananeBackgroundService.startService(this, status, peerCount)
                    result.success(true)
                }
                "updateNotification" -> {
                    val status = call.argument<String>("status") ?: "Mesh online"
                    val peerCount = call.argument<Int>("peerCount") ?: 0
                    ZwananeBackgroundService.updateNotification(this, status, peerCount)
                    result.success(true)
                }
                "getLocalIps" -> {
                    ensureLocalWifiRouting()
                    result.success(getLocalIpv4Addresses())
                }
                "bindToLocalWifi" -> {
                    val bound = ensureLocalWifiRouting()
                    result.success(bound)
                }
                "consumeSharedFiles" -> {
                    val files: List<String>
                    synchronized(pendingSharedFiles) {
                        files = pendingSharedFiles.toList()
                        pendingSharedFiles.clear()
                    }
                    result.success(files)
                }
                "saveToDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val fileName = call.argument<String>("fileName") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val savedDest = saveFileToPublicDownloads(sourcePath, fileName, mimeType)
                    result.success(savedDest)
                }
                "captureCameraPhoto" -> {
                    val groupName = call.argument<String>("groupName") ?: "General"
                    launchReceiptCameraCapture(result, groupName)
                }
                "consumePendingCapturedReceipts" -> {
                    result.success(consumeRecoveredReceiptsFromPrefs())
                }
                "shareFile" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                    val subject = call.argument<String>("subject") ?: "Zwanane Receipt"
                    result.success(shareLocalFile(sourcePath, mimeType, subject))
                }
                "printFile" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val title = call.argument<String>("title") ?: "Zwanane Receipt"
                    val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                    result.success(printLocalFile(sourcePath, title, mimeType))
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    result.success(openExternalUrlIntent(url))
                }
                "syncTimioSchedule" -> {
                    val scheduleJson = call.argument<String>("scheduleJson") ?: "{}"
                    val anchorTitle = call.argument<String>("anchorTitle") ?: "⏳ Timio"
                    val anchorBody = call.argument<String>("anchorBody") ?: ""
                    val showAnchor = call.argument<Boolean>("showAnchor") ?: true
                    TimioNotificationHelper.syncScheduleAndUpdate(
                        applicationContext,
                        scheduleJson,
                        anchorTitle,
                        anchorBody,
                        showAnchor
                    )
                    result.success(true)
                }
                "showTimioAlert" -> {
                    val title = call.argument<String>("title") ?: "⏳ Timio"
                    val body = call.argument<String>("body") ?: ""
                    val id = call.argument<Int>("id") ?: TimioNotificationHelper.NOTIF_ID_NUDGE
                    TimioNotificationHelper.showHeadsUpAlert(applicationContext, title, body, id)
                    result.success(true)
                }
                "stopService" -> {
                    ZwananeBackgroundService.stopService(this)
                    result.success(true)
                }
                "exitApp" -> {
                    ZwananeBackgroundService.stopService(this)
                    result.success(true)
                    finishAffinity()
                    exitProcess(0)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PDF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPageCount" -> {
                        val path = call.argument<String>("path") ?: ""
                        pdfExecutor.execute {
                            var count = 0
                            try {
                                val file = File(path)
                                if (file.exists()) {
                                    ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                                        PdfRenderer(pfd).use { renderer ->
                                            count = renderer.pageCount
                                        }
                                    }
                                }
                            } catch (_: Exception) {
                                count = 0
                            }
                            runOnUiThread { result.success(count) }
                        }
                    }
                    "renderPage" -> {
                        val path = call.argument<String>("path") ?: ""
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val width = (call.argument<Int>("width") ?: 1080).coerceIn(240, 2400)
                        val outputPath = call.argument<String>("outputPath") ?: ""
                        pdfExecutor.execute {
                            var renderedPath: String? = null
                            try {
                                val file = File(path)
                                val outFile = File(outputPath)
                                outFile.parentFile?.mkdirs()
                                if (file.exists() && outputPath.isNotEmpty()) {
                                    ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                                        PdfRenderer(pfd).use { renderer ->
                                            if (pageIndex in 0 until renderer.pageCount) {
                                                renderer.openPage(pageIndex).use { page ->
                                                    val scale = width.toFloat() / page.width.coerceAtLeast(1).toFloat()
                                                    val targetHeight = (page.height * scale).toInt().coerceAtLeast(1)
                                                    val bmp = Bitmap.createBitmap(width, targetHeight, Bitmap.Config.ARGB_8888)
                                                    bmp.eraseColor(Color.WHITE)
                                                    page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                                    FileOutputStream(outFile).use { fos ->
                                                        bmp.compress(Bitmap.CompressFormat.PNG, 95, fos)
                                                    }
                                                    bmp.recycle()
                                                    renderedPath = outFile.absolutePath
                                                }
                                            }
                                        }
                                    }
                                }
                            } catch (_: Exception) {
                                renderedPath = null
                            }
                            runOnUiThread { result.success(renderedPath) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        if (instance == this) {
            instance = null
        }
        methodChannel = null
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            wifiNetworkCallback?.let { cm?.unregisterNetworkCallback(it) }
            wifiNetworkCallback = null
        } catch (_: Exception) {}
        try {
            multicastLock?.let {
                if (it.isHeld) {
                    it.release()
                }
            }
            wifiLock?.let {
                if (it.isHeld) {
                    it.release()
                }
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun launchReceiptCameraCapture(result: MethodChannel.Result, groupName: String) {
        try {
            pendingCameraResult?.success(null)
            pendingCameraResult = null
            pendingCapturePath = null

            val captureDir = File(cacheDir, "receipt_captures").apply {
                if (!exists()) mkdirs()
            }
            val photoFile = File(captureDir, "receipt_${System.currentTimeMillis()}.jpg")
            val authority = "${applicationContext.packageName}.fileprovider"
            val photoUri = FileProvider.getUriForFile(this, authority, photoFile)

            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, photoUri)
                clipData = ClipData.newRawUri("", photoUri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            if (intent.resolveActivity(packageManager) == null) {
                result.success(null)
                return
            }

            // Persist path & group durably BEFORE leaving process in case Android LMK kills Zwanane while camera is open
            val prefs = getSharedPreferences(CAPTURE_PREFS, Context.MODE_PRIVATE)
            prefs.edit()
                .putString(KEY_PENDING_PATH, photoFile.absolutePath)
                .putString(KEY_PENDING_GROUP, groupName.ifBlank { "General" })
                .apply()

            pendingCameraResult = result
            pendingCapturePath = photoFile.absolutePath
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CAPTURE_PHOTO)
        } catch (_: Exception) {
            pendingCameraResult = null
            pendingCapturePath = null
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CAPTURE_PHOTO) {
            val prefs = getSharedPreferences(CAPTURE_PREFS, Context.MODE_PRIVATE)
            val savedPath = prefs.getString(KEY_PENDING_PATH, null)
            val savedGroup = prefs.getString(KEY_PENDING_GROUP, "General") ?: "General"
            val path = pendingCapturePath ?: savedPath

            val cb = pendingCameraResult
            pendingCameraResult = null
            pendingCapturePath = null
            prefs.edit().remove(KEY_PENDING_PATH).remove(KEY_PENDING_GROUP).apply()

            val file = if (path != null) File(path) else null
            val hasPhoto = resultCode == Activity.RESULT_OK &&
                file != null &&
                file.exists() &&
                file.length() > 0

            if (hasPhoto && file != null) {
                compressCapturedImageSafely(file)
                if (cb != null) {
                    cb.success(file.absolutePath)
                } else {
                    // Process was killed & recreated while camera was open — queue durably for Flutter auto-recovery!
                    enqueueRecoveredReceipt(file.absolutePath, savedGroup)
                    try {
                        methodChannel?.invokeMethod("onPendingReceiptsUpdated", null)
                    } catch (_: Exception) {}
                }
            } else {
                try {
                    if (file != null && file.exists() && file.length() == 0L) file.delete()
                } catch (_: Exception) {}
                cb?.success(null)
            }
        }
    }

    private fun enqueueRecoveredReceipt(path: String, groupName: String) {
        try {
            val prefs = getSharedPreferences(CAPTURE_PREFS, Context.MODE_PRIVATE)
            val existing = prefs.getStringSet(KEY_RECOVERED_QUEUE, emptySet())?.toMutableSet() ?: mutableSetOf()
            existing.add("$path||$groupName")
            prefs.edit().putStringSet(KEY_RECOVERED_QUEUE, existing).apply()
        } catch (_: Exception) {}
    }

    private fun consumeRecoveredReceiptsFromPrefs(): List<Map<String, String>> {
        val prefs = getSharedPreferences(CAPTURE_PREFS, Context.MODE_PRIVATE)
        val out = mutableListOf<Map<String, String>>()
        val queued = prefs.getStringSet(KEY_RECOVERED_QUEUE, emptySet())?.toList() ?: emptyList()

        // Also check orphaned pending capture file if camera saved it right before crash without delivering onActivityResult
        val orphanPath = prefs.getString(KEY_PENDING_PATH, null)
        val orphanGroup = prefs.getString(KEY_PENDING_GROUP, "General") ?: "General"
        if (pendingCameraResult == null && !orphanPath.isNullOrBlank()) {
            val f = File(orphanPath)
            if (f.exists() && f.length() > 0) {
                compressCapturedImageSafely(f)
                out.add(mapOf("path" to f.absolutePath, "group" to orphanGroup))
            }
            prefs.edit().remove(KEY_PENDING_PATH).remove(KEY_PENDING_GROUP).apply()
        }

        if (queued.isNotEmpty()) {
            prefs.edit().remove(KEY_RECOVERED_QUEUE).apply()
            for (entry in queued) {
                val idx = entry.indexOf("||")
                val p = if (idx >= 0) entry.substring(0, idx) else entry
                val g = if (idx >= 0) entry.substring(idx + 2) else "General"
                val f = File(p)
                if (f.exists() && f.length() > 0) {
                    out.add(mapOf("path" to f.absolutePath, "group" to g.ifBlank { "General" }))
                }
            }
        }
        return out
    }

    /**
     * Downscales high-resolution camera captures (<= 1800px max edge, 82% JPEG) and corrects
     * EXIF orientation in place so receipts consume < 400KB and sync rapidly over LAN P2P.
     */
    private fun compressCapturedImageSafely(file: File) {
        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            val srcW = bounds.outWidth
            val srcH = bounds.outHeight
            if (srcW <= 0 || srcH <= 0) return

            val maxEdge = 1800
            var sampleSize = 1
            while ((srcW / sampleSize) > maxEdge * 2 || (srcH / sampleSize) > maxEdge * 2) {
                sampleSize *= 2
            }

            val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            var bmp = BitmapFactory.decodeFile(file.absolutePath, opts) ?: return

            // Apply EXIF rotation if present
            val rotationDegrees = try {
                val exif = ExifInterface(file.absolutePath)
                when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            } catch (_: Exception) {
                0f
            }

            val longest = maxOf(bmp.width, bmp.height)
            val scale = if (longest > maxEdge) maxEdge.toFloat() / longest.toFloat() else 1f
            if (rotationDegrees != 0f || scale < 1f) {
                val matrix = Matrix()
                if (scale < 1f) matrix.postScale(scale, scale)
                if (rotationDegrees != 0f) matrix.postRotate(rotationDegrees)
                val transformed = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
                if (transformed !== bmp) {
                    bmp.recycle()
                    bmp = transformed
                }
            }

            val tmpOut = File(file.parentFile, "${file.name}.tmp")
            FileOutputStream(tmpOut).use { out ->
                bmp.compress(Bitmap.CompressFormat.JPEG, 82, out)
            }
            bmp.recycle()
            if (tmpOut.exists() && tmpOut.length() > 0) {
                file.delete()
                tmpOut.renameTo(file)
            }
        } catch (_: Exception) {}
    }

    private fun prepareShareableCacheCopy(sourcePath: String, extFallback: String): File? {
        val src = File(sourcePath)
        if (!src.exists()) return null
        val shareDir = File(cacheDir, "receipt_captures").apply {
            if (!exists()) mkdirs()
        }
        val cleanName = src.name.ifBlank { "receipt_${System.currentTimeMillis()}.$extFallback" }
        val dst = File(shareDir, cleanName)
        if (src.absolutePath != dst.absolutePath) {
            src.copyTo(dst, overwrite = true)
        }
        return dst
    }

    private fun shareLocalFile(sourcePath: String, mimeType: String, subject: String): Boolean {
        return try {
            val file = prepareShareableCacheCopy(sourcePath, "jpg") ?: return false
            val authority = "${applicationContext.packageName}.fileprovider"
            val uri = FileProvider.getUriForFile(this, authority, file)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType.ifBlank { "image/jpeg" }
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, subject)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, subject).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun printLocalFile(sourcePath: String, title: String, mimeType: String): Boolean {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) return false
        val printManager = getSystemService(Context.PRINT_SERVICE) as? PrintManager ?: return false

        val isPdf = mimeType.contains("pdf", ignoreCase = true) || sourcePath.lowercase().endsWith(".pdf")
        val adapter = object : PrintDocumentAdapter() {
            private var printAttrs: PrintAttributes? = null

            override fun onLayout(
                oldAttributes: PrintAttributes?,
                newAttributes: PrintAttributes?,
                cancellationSignal: CancellationSignal?,
                callback: LayoutResultCallback,
                extras: Bundle?
            ) {
                if (cancellationSignal?.isCanceled == true) {
                    callback.onLayoutCancelled()
                    return
                }
                printAttrs = newAttributes
                val info = PrintDocumentInfo.Builder(title)
                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                    .setPageCount(PrintDocumentInfo.PAGE_COUNT_UNKNOWN)
                    .build()
                callback.onLayoutFinished(info, true)
            }

            override fun onWrite(
                pages: Array<out PageRange>?,
                destination: ParcelFileDescriptor?,
                cancellationSignal: CancellationSignal?,
                callback: WriteResultCallback
            ) {
                if (destination == null) {
                    callback.onWriteFailed("Missing destination")
                    return
                }
                try {
                    if (isPdf) {
                        FileInputStream(srcFile).use { input ->
                            FileOutputStream(destination.fileDescriptor).use { output ->
                                input.copyTo(output)
                            }
                        }
                        callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                        return
                    }

                    val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(srcFile.absolutePath, boundsOpts)
                    var sampleSize = 1
                    while ((boundsOpts.outWidth / sampleSize) > 2048 || (boundsOpts.outHeight / sampleSize) > 2048) {
                        sampleSize *= 2
                    }
                    val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
                    val bitmap = BitmapFactory.decodeFile(srcFile.absolutePath, decodeOpts)
                        ?: run {
                            callback.onWriteFailed("Failed to decode receipt image")
                            return
                        }

                    val attrs = printAttrs ?: PrintAttributes.Builder().build()
                    val pdfDoc = PrintedPdfDocument(this@MainActivity, attrs)
                    val page = pdfDoc.startPage(0)
                    val canvas = page.canvas
                    val contentWidth = canvas.width.toFloat() - 32f
                    val contentHeight = canvas.height.toFloat() - 32f
                    val scale = minOf(contentWidth / bitmap.width.toFloat(), contentHeight / bitmap.height.toFloat())
                    val drawW = bitmap.width * scale
                    val drawH = bitmap.height * scale
                    val left = (canvas.width - drawW) / 2f
                    val top = 16f
                    canvas.drawBitmap(bitmap, null, RectF(left, top, left + drawW, top + drawH), null)
                    pdfDoc.finishPage(page)
                    FileOutputStream(destination.fileDescriptor).use { out ->
                        pdfDoc.writeTo(out)
                    }
                    pdfDoc.close()
                    bitmap.recycle()
                    callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                } catch (e: Exception) {
                    callback.onWriteFailed(e.message ?: "Print error")
                }
            }
        }

        return try {
            printManager.print(title, adapter, PrintAttributes.Builder().build())
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openExternalUrlIntent(url: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }
}
