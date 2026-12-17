package icu.wxxydouge.wxxy_pocket

import android.app.Activity
import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** 只导出已下载的资源，不暴露文件路径或要求全盘存储权限。 */
class ResourceExports(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "wxxy/resource_exports")
    private val resolver = activity.contentResolver
    private val requestCode = 41852
    private var pending: Pair<File, MethodChannel.Result>? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "openDownloads" -> {
                        activity.startActivity(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS))
                        reply.success(true)
                    }
                    "export" -> {
                        val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        val root = File(activity.getDir("flutter", Context.MODE_PRIVATE), "resource_center").canonicalFile
                        require(file.path.startsWith(root.path + File.separator) && file.isFile &&
                            !file.name.startsWith(".") && !file.name.endsWith(".part") && file.length() > 0)
                        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
                            ?: "application/octet-stream"
                        if (Build.VERSION.SDK_INT >= 29 && call.argument<Boolean>("choose") != true) {
                            stream(file, mime, null, reply)
                        } else {
                            check(pending == null)
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = mime
                                putExtra(Intent.EXTRA_TITLE, file.name)
                            }
                            activity.startActivityForResult(intent, requestCode)
                            pending = file to reply
                        }
                    }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) {
                reply.error("unavailable", "无法打开下载目录或所选文件", null)
            }
        }
    }

    fun handle(code: Int, result: Int, intent: Intent?): Boolean {
        if (code != requestCode) return false
        val (file, reply) = pending ?: return false
        pending = null
        val uri = intent?.data
        if (result != Activity.RESULT_OK || uri == null) reply.success(null)
        else stream(file, null, uri, reply)
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending?.second?.success(null)
        pending = null
    }

    private fun stream(file: File, mime: String?, chosen: Uri?, reply: MethodChannel.Result) {
        Thread {
            var created: Uri? = null
            try {
                val dest = if (chosen != null) chosen else {
                    check(Build.VERSION.SDK_INT >= 29)
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                        put(MediaStore.MediaColumns.MIME_TYPE, mime)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/掌上锡院")
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    requireNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)).also { created = it }
                }
                file.inputStream().use { source ->
                    val size = source.channel.size()
                    requireNotNull(resolver.openOutputStream(dest, "w")).use { out ->
                        check(source.copyTo(out) == size && size > 0)
                    }
                }
                if (Build.VERSION.SDK_INT >= 29 && chosen == null) {
                    val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                    check(resolver.update(dest, done, null, null) > 0)
                }
                val name = runCatching {
                    resolver.query(dest, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) it.getString(0) else null
                    }
                }.getOrNull() ?: file.name
                val label = if (chosen != null) "已另存为 $name" else "已保存到 下载/掌上锡院/$name"
                activity.runOnUiThread { reply.success(label) }
            } catch (_: Exception) {
                created?.let { runCatching { resolver.delete(it, null, null) } }
                activity.runOnUiThread { reply.error("write", "无法写入下载目录", null) }
            }
        }.start()
    }
}
