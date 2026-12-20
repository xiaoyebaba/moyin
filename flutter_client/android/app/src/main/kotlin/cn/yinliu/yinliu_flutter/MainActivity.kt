package cn.yinliu.yinliu_flutter

import android.Manifest
import android.app.AlertDialog
import android.app.DownloadManager
import android.content.ContentUris
import android.content.pm.PackageManager
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.provider.MediaStore
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : AudioServiceActivity() {
    private var lyricResult: MethodChannel.Result? = null
    private var notificationPermissionResult: MethodChannel.Result? = null
    private var localAudioPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = true
            isAppearanceLightNavigationBars = true
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moyin/android").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    "openNotificationSettings" -> {
                        val settings = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                .setData(Uri.parse("package:$packageName"))
                        }
                        startActivity(settings)
                        result.success(null)
                    }
                    "openApplicationSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                .setData(Uri.parse("package:$packageName")),
                        )
                        result.success(null)
                    }
                    "requestLocalAudioPermission" -> requestLocalAudioPermission(result)
                    "listLocalSongs" -> listLocalSongs(result)
                    "localAudioArtwork" -> loadLocalAudioArtwork(call.argument<String>("albumId"), result)
                    "openReleases" -> {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(releasesUrl)))
                        result.success(null)
                    }
                    "downloadUpdate" -> {
                        val address = call.argument<String>("url").orEmpty()
                        require(updateUrl.matches(address))
                        val uri = Uri.parse(address)
                        val version = uri.pathSegments[4]
                        val request = DownloadManager.Request(uri)
                            .setTitle("墨音 $version")
                            .setMimeType("application/vnd.android.package-archive")
                            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "Moyin-$version.apk")
                        getSystemService(DownloadManager::class.java).enqueue(request)
                        result.success(null)
                    }
                    "pickLyrics" -> {
                        if (lyricResult != null) {
                            result.error("busy", null, null)
                            return@setMethodCallHandler
                        }
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }, lyricPicker)
                        lyricResult = result
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("android_operation_failed", null, null)
            }
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (notificationPermissionResult != null) {
            result.success(false)
            return
        }
        val preferences = getSharedPreferences("moyin_notifications", MODE_PRIVATE)
        if (preferences.getBoolean("permission_requested", false)) {
            result.success(false)
            return
        }
        notificationPermissionResult = result
        preferences.edit().putBoolean("permission_requested", true).apply()
        AlertDialog.Builder(this)
            .setTitle("显示系统播放控件")
            .setMessage("允许通知后，墨音可以在通知栏、锁屏和系统媒体面板显示歌曲信息与播放控制。")
            .setNegativeButton("暂不") { _, _ -> finishNotificationPermission(false) }
            .setPositiveButton("继续") { _, _ ->
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationPermissionRequest)
            }
            .setOnCancelListener { finishNotificationPermission(false) }
            .show()
    }

    private fun finishNotificationPermission(granted: Boolean) {
        notificationPermissionResult?.success(granted)
        notificationPermissionResult = null
    }

    private fun localAudioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun requestLocalAudioPermission(result: MethodChannel.Result) {
        val permission = localAudioPermission()
        if (ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        if (localAudioPermissionResult != null) {
            result.success(false)
            return
        }
        localAudioPermissionResult = result
        AlertDialog.Builder(this)
            .setTitle("扫描本机音乐")
            .setMessage("允许墨音读取本机音频后，可以浏览歌曲标签并直接播放手机中的音乐。")
            .setNegativeButton("暂不") { _, _ -> finishLocalAudioPermission(false) }
            .setPositiveButton("继续") { _, _ ->
                requestPermissions(arrayOf(permission), localAudioPermissionRequest)
            }
            .setOnCancelListener { finishLocalAudioPermission(false) }
            .show()
    }

    private fun finishLocalAudioPermission(granted: Boolean) {
        localAudioPermissionResult?.success(granted)
        localAudioPermissionResult = null
    }

    private fun listLocalSongs(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, localAudioPermission()) != PackageManager.PERMISSION_GRANTED) {
            result.error("local_audio_permission_required", null, null)
            return
        }
        Thread {
            try {
                val songs = ArrayList<Map<String, Any?>>()
                val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                val projection = arrayOf(
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.DISPLAY_NAME,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.ALBUM_ID,
                    MediaStore.Audio.Media.DURATION,
                )
                contentResolver.query(
                    collection,
                    projection,
                    "${MediaStore.Audio.Media.DURATION} > ?",
                    arrayOf("10000"),
                    "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
                )?.use { cursor ->
                    val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                    val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                    val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                    val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                    val albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                    val albumIdColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
                    val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                    while (cursor.moveToNext()) {
                        val id = cursor.getLong(idColumn)
                        val rawTitle = cursor.getString(titleColumn).orEmpty()
                        val title = rawTitle.ifBlank {
                            cursor.getString(nameColumn).orEmpty().substringBeforeLast('.')
                        }
                        if (title.isBlank()) continue
                        val duration = cursor.getLong(durationColumn)
                        val albumId = cursor.getLong(albumIdColumn)
                        songs.add(
                            mapOf(
                                "id" to "local:$id",
                                "title" to title,
                                "artist" to (cursor.getString(artistColumn).orEmpty().takeUnless {
                                    it.isBlank() || it == "<unknown>"
                                } ?: "未知歌手"),
                                "album" to (cursor.getString(albumColumn).orEmpty().takeUnless {
                                    it.isBlank() || it == "<unknown>"
                                } ?: "未知专辑"),
                                "duration" to (duration / 1000L).toString(),
                                "source" to "device",
                                "localUri" to ContentUris.withAppendedId(collection, id).toString(),
                                "localAlbumId" to albumId.toString(),
                            ),
                        )
                    }
                }
                runOnUiThread { result.success(songs) }
            } catch (error: Exception) {
                runOnUiThread { result.error("local_audio_query_failed", error.message, null) }
            }
        }.start()
    }

    private fun loadLocalAudioArtwork(albumId: String?, result: MethodChannel.Result) {
        val id = albumId?.toLongOrNull()
        if (id == null || id <= 0L ||
            ContextCompat.checkSelfPermission(this, localAudioPermission()) != PackageManager.PERMISSION_GRANTED
        ) {
            result.success(null)
            return
        }
        Thread {
            try {
                val artworkUri = Uri.parse("content://media/external/audio/albumart/$id")
                val artwork = contentResolver.openInputStream(artworkUri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var count = input.read(buffer)
                    while (count != -1 && output.size() <= 4 * 1024 * 1024) {
                        output.write(buffer, 0, count)
                        count = input.read(buffer)
                    }
                    output.toByteArray().takeIf { output.size() <= 4 * 1024 * 1024 }
                }
                runOnUiThread { result.success(artwork) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }.start()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            notificationPermissionRequest -> finishNotificationPermission(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
            )
            localAudioPermissionRequest -> finishLocalAudioPermission(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
            )
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != lyricPicker) return
        val result = lyricResult ?: return
        lyricResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var count = input.read(buffer)
                    while (count != -1) {
                        require(output.size() + count <= 262144)
                        output.write(buffer, 0, count)
                        count = input.read(buffer)
                    }
                    output.toByteArray()
                }
                require(bytes != null)
                runOnUiThread { result.success(bytes) }
            } catch (_: Exception) {
                runOnUiThread { result.error("invalid_lyric_file", null, null) }
            }
        }.start()
    }

    companion object {
        private const val lyricPicker = 4136
        private const val notificationPermissionRequest = 4137
        private const val localAudioPermissionRequest = 4138
        private const val releasesUrl = "https://github.com/xiaoyebaba/moyin/releases"
        private val updateUrl = Regex("${Regex.escape(releasesUrl)}/download/v[0-9]+\\.[0-9]+\\.[0-9]+/Moyin\\.apk")
    }
}
