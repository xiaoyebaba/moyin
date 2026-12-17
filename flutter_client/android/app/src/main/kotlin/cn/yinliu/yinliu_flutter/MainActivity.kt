package cn.yinliu.yinliu_flutter

import android.app.DownloadManager
import android.content.Intent
import android.net.Uri
import android.os.Environment
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : AudioServiceActivity() {
    private var lyricResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moyin/android").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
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
        private const val releasesUrl = "https://github.com/xiaoyebaba/moyin/releases"
        private val updateUrl = Regex("${Regex.escape(releasesUrl)}/download/v[0-9]+\\.[0-9]+\\.[0-9]+/Moyin\\.apk")
    }
}
