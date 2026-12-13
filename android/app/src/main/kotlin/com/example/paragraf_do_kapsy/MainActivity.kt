package com.example.paragraf_do_kapsy

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader

class MainActivity : FlutterActivity() {
    private val CHANNEL = "paragraf/native"
    private val PICK_FILE_REQUEST_CODE = 4281
    private val NOTIF_PERMISSION_REQUEST_CODE = 4282
    private var methodChannel: MethodChannel? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingNotifResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Ensure notification channels exist on app startup
        NotificationHelper.ensureNotificationChannel(this)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "areNotificationsEnabled" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    val enabled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED && nm.areNotificationsEnabled()
                    } else {
                        nm.areNotificationsEnabled()
                    }
                    result.success(enabled)
                }
                "requestNotificationPermission" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            pendingNotifResult?.success(false)
                            pendingNotifResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIF_PERMISSION_REQUEST_CODE)
                            return@setMethodCallHandler
                        }
                    }
                    result.success(nm.areNotificationsEnabled())
                }
                "openNotificationSettings" -> {
                    try {
                        val intent = Intent().apply {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            } else {
                                action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = Uri.fromParts("package", packageName, null)
                            }
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", e.message, null)
                    }
                }
                "ensureUpdatesChannel" -> {
                    NotificationHelper.ensureNotificationChannel(this)
                    result.success(true)
                }
                "getInitialNotificationTap" -> {
                    val actionType = intent?.getStringExtra("actionType")
                    val ticketId = intent?.getStringExtra("ticketId")
                    if (actionType != null) {
                        intent?.removeExtra("actionType")
                        intent?.removeExtra("ticketId")
                        result.success(mapOf("actionType" to actionType, "ticketId" to ticketId))
                    } else {
                        result.success(null)
                    }
                }
                "showNotification" -> {
                    val title = call.argument<String>("title") ?: "Paragraf v kapse"
                    val body = call.argument<String>("body") ?: ""
                    val channelId = call.argument<String>("channelId") ?: NotificationHelper.CHANNEL_ID
                    val actionType = call.argument<String>("actionType")
                    val ticketId = call.argument<String>("ticketId")
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                pendingNotifResult = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIF_PERMISSION_REQUEST_CODE)
                                return@setMethodCallHandler
                            }
                        }
                        val notifId = (System.currentTimeMillis() % 100000).toInt()
                        NotificationHelper.showNotification(
                            context = this,
                            notificationId = notifId,
                            title = title,
                            body = body,
                            channelId = channelId,
                            actionType = actionType,
                            ticketId = ticketId
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("NOTIFICATION_ERROR", e.message, null)
                    }
                }
                "scheduleAlarm" -> {
                    val id = call.argument<Int>("id") ?: (System.currentTimeMillis() % 100000).toInt()
                    val triggerTimeMillis = (call.argument<Number>("triggerTimeMillis"))?.toLong() ?: 0L
                    val title = call.argument<String>("title") ?: "Paragraf v kapse"
                    val body = call.argument<String>("body") ?: ""
                    val contractId = call.argument<String>("contractId")

                    try {
                        NotificationHelper.scheduleAlarm(this, id, triggerTimeMillis, title, body, contractId)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SCHEDULE_ERROR", e.message, null)
                    }
                }
                "cancelAlarm" -> {
                    val id = call.argument<Int>("id")
                    if (id == null) {
                        result.error("ARG_ERROR", "id parameter is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        NotificationHelper.cancelAlarm(this, id)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("CANCEL_ERROR", e.message, null)
                    }
                }
                "cancelAllAlarms" -> {
                    try {
                        NotificationHelper.cancelAllAlarms(this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("CANCEL_ALL_ERROR", e.message, null)
                    }
                }
                "getScheduledAlarms" -> {
                    try {
                        val alarms = NotificationHelper.getAllSavedAlarms(this)
                        val list = alarms.map {
                            mapOf(
                                "id" to it.id,
                                "triggerTimeMillis" to it.triggerTimeMillis,
                                "title" to it.title,
                                "body" to it.body,
                                "contractId" to it.contractId
                            )
                        }
                        result.success(list)
                    } catch (e: Exception) {
                        result.error("GET_ALARMS_ERROR", e.message, null)
                    }
                }
                "getDeviceAndAppInfo" -> {
                    try {
                        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageInfo(
                                packageName,
                                PackageManager.PackageInfoFlags.of(0)
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(packageName, 0)
                        }
                        val versionName = pkgInfo.versionName ?: "1.0.0"
                        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pkgInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pkgInfo.versionCode.toLong()
                        }
                        val rawManufacturer = (Build.MANUFACTURER ?: "").trim()
                        val rawModel = (Build.MODEL ?: "").trim()
                        val manufacturer = if (rawManufacturer.isNotEmpty()) {
                            rawManufacturer.replaceFirstChar { it.uppercase() }
                        } else ""
                        val deviceModel = when {
                            manufacturer.isEmpty() -> rawModel.ifEmpty { "Android" }
                            rawModel.lowercase().startsWith(manufacturer.lowercase()) -> rawModel
                            rawModel.isEmpty() -> manufacturer
                            else -> "$manufacturer $rawModel"
                        }
                        result.success(
                            mapOf(
                                "appVersion" to "$versionName+$versionCode",
                                "platform" to "Android",
                                "osVersion" to "Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})",
                                "deviceModel" to deviceModel
                            )
                        )
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "isOnline" -> {
                    try {
                        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        val isConnected = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val network = cm.activeNetwork
                            val caps = cm.getNetworkCapabilities(network)
                            caps != null && (caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET))
                        } else {
                            @Suppress("DEPRECATION")
                            cm.activeNetworkInfo?.isConnectedOrConnecting == true
                        }
                        result.success(isConnected)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "saveBackupToDownloads" -> {
                    val fileName = call.argument<String>("fileName") ?: "paragraf_zaloha.paragraf"
                    val content = call.argument<String>("content") ?: ""
                    try {
                        val savedPath = saveBackupToDownloads(fileName, content)
                        result.success(savedPath)
                    } catch (e: Exception) {
                        result.error("SAVE_BACKUP_ERROR", e.message, null)
                    }
                }
                "findBackupFilesInDownloads" -> {
                    try {
                        val files = findBackupFilesInDownloads()
                        result.success(files)
                    } catch (e: Exception) {
                        result.success(emptyList<Map<String, Any>>())
                    }
                }
                "readBackupUri" -> {
                    val uriStr = call.argument<String>("uri")
                    if (uriStr.isNullOrEmpty()) {
                        result.error("ARG_ERROR", "uri is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val text = readTextFromUriOrPath(uriStr)
                        result.success(text)
                    } catch (e: Exception) {
                        result.error("READ_ERROR", "Chyba při čtení souboru: ${e.message}", null)
                    }
                }
                "pickBackupFile" -> {
                    pendingFileResult?.success(null)
                    pendingFileResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    try {
                        startActivityForResult(intent, PICK_FILE_REQUEST_CODE)
                    } catch (e: Exception) {
                        try {
                            val fallbackIntent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "*/*"
                            }
                            startActivityForResult(fallbackIntent, PICK_FILE_REQUEST_CODE)
                        } catch (e2: Exception) {
                            pendingFileResult = null
                            result.error("PICK_FAILED", e2.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val actionType = intent.getStringExtra("actionType")
        val ticketId = intent.getStringExtra("ticketId")
        if (actionType != null) {
            methodChannel?.invokeMethod(
                "onNotificationTap",
                mapOf("actionType" to actionType, "ticketId" to ticketId)
            )
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIF_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                NotificationHelper.showNotification(
                    this,
                    999,
                    "Paragraf v kapse",
                    "Upozornění byla úspěšně povolena pro váš telefon."
                )
            }
            pendingNotifResult?.success(granted)
            pendingNotifResult = null
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_FILE_REQUEST_CODE) {
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                try {
                    val uri = data.data!!
                    val content = readTextFromUri(uri)
                    val displayName = resolveDisplayName(uri) ?: "Vybraný soubor"
                    pendingFileResult?.success(
                        mapOf(
                            "name" to displayName,
                            "content" to content
                        )
                    )
                } catch (e: Exception) {
                    pendingFileResult?.error("READ_ERROR", "Chyba při čtení souboru: ${e.message}", null)
                }
            } else {
                pendingFileResult?.success(null)
            }
            pendingFileResult = null
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun readTextFromUri(uri: Uri): String {
        contentResolver.openInputStream(uri)?.use { inputStream ->
            BufferedReader(InputStreamReader(inputStream, Charsets.UTF_8)).use { reader ->
                return reader.readText()
            }
        }
        throw IllegalStateException("Nepodařilo se otevřít vybraný soubor.")
    }

    private fun readTextFromUriOrPath(uriOrPath: String): String {
        return if (uriOrPath.startsWith("content://") || uriOrPath.startsWith("file://")) {
            readTextFromUri(Uri.parse(uriOrPath))
        } else {
            File(uriOrPath).readText(Charsets.UTF_8)
        }
    }

    private fun saveBackupToDownloads(fileName: String, content: String): String {
        val safeName = fileName.replace(' ', '_').replace('/', '_').replace('\\', '_')
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Nepodařilo se vytvořit soubor ve Stažených souborech.")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(content.toByteArray(Charsets.UTF_8))
                out.flush()
            } ?: throw IllegalStateException("Nepodařilo se zapsat data do souboru.")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Download/$safeName"
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val outFile = File(downloadsDir, safeName)
            outFile.writeText(content, Charsets.UTF_8)
            return outFile.absolutePath
        }
    }

    private fun findBackupFilesInDownloads(): List<Map<String, Any>> {
        val results = mutableListOf<Map<String, Any>>()
        val seenKeys = mutableSetOf<String>()

        // 1. MediaStore.Downloads (works on Android 10+ with Scoped Storage)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val projection = arrayOf(
                    MediaStore.Downloads._ID,
                    MediaStore.Downloads.DISPLAY_NAME,
                    MediaStore.Downloads.SIZE,
                    MediaStore.Downloads.DATE_MODIFIED
                )
                val selection = "${MediaStore.Downloads.DISPLAY_NAME} LIKE ?"
                val selectionArgs = arrayOf("%.paragraf")
                val sortOrder = "${MediaStore.Downloads.DATE_MODIFIED} DESC"

                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    selectionArgs,
                    sortOrder
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(MediaStore.Downloads._ID)
                    val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Downloads.DISPLAY_NAME)
                    val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Downloads.SIZE)
                    val modCol = cursor.getColumnIndexOrThrow(MediaStore.Downloads.DATE_MODIFIED)

                    while (cursor.moveToNext()) {
                        val id = cursor.getLong(idCol)
                        val name = cursor.getString(nameCol) ?: continue
                        val size = cursor.getLong(sizeCol)
                        val modSeconds = cursor.getLong(modCol)
                        val contentUri = ContentUris.withAppendedId(
                            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                            id
                        ).toString()
                        val key = "${name.lowercase()}_$size"
                        if (seenKeys.add(key)) {
                            results.add(
                                mapOf(
                                    "uri" to contentUri,
                                    "name" to name,
                                    "sizeBytes" to size,
                                    "modifiedAtMillis" to (modSeconds * 1000L)
                                )
                            )
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        // 2. Direct filesystem scan fallback (Downloads & app-specific downloads)
        val candidateDirs = mutableListOf<File>()
        try {
            @Suppress("DEPRECATION")
            candidateDirs.add(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS))
        } catch (_: Exception) {}
        getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.let { candidateDirs.add(it) }

        for (dir in candidateDirs) {
            try {
                if (dir.exists() && dir.isDirectory) {
                    dir.listFiles()?.forEach { file ->
                        if (file.isFile && file.name.lowercase().endsWith(".paragraf")) {
                            val key = "${file.name.lowercase()}_${file.length()}"
                            if (seenKeys.add(key)) {
                                results.add(
                                    mapOf(
                                        "uri" to file.absolutePath,
                                        "name" to file.name,
                                        "sizeBytes" to file.length(),
                                        "modifiedAtMillis" to file.lastModified()
                                    )
                                )
                            }
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        results.sortByDescending { (it["modifiedAtMillis"] as? Long) ?: 0L }
        return results
    }
}
