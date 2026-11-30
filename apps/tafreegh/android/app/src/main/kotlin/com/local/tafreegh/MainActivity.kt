package com.local.tafreegh

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.Executors

/**
 * قناة MediaStore لتنزيل الصوت: الحفظ في Music/Tafreegh بلا صلاحيات تخزين
 * (أندرويد 10+)، والتشغيل والمشاركة والحذف عبر URI. لا تقرأ ولا تكتب إلا
 * مدخلات هذا التطبيق.
 */
class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val streams = HashMap<String, OutputStream>()
    private val relativePath = "Music/Tafreegh"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.local.tafreegh/media")
            .setMethodCallHandler { call, result ->
                io.execute {
                    try {
                        val out = handle(call)
                        runOnUiThread { result.success(out) }
                    } catch (e: IOException) {
                        val noSpace = (e.message ?: "").contains("ENOSPC") ||
                            (e.message ?: "").contains("No space left")
                        runOnUiThread { result.error(if (noSpace) "NO_SPACE" else "IO", e.message, null) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("FAILED", e.message, null) }
                    }
                }
            }
    }

    private fun handle(call: MethodCall): Any? {
        return when (call.method) {
            "freeBytes" -> StatFs(Environment.getExternalStorageDirectory().path).availableBytes
            "begin" -> begin(call.argument<String>("name")!!, call.argument<String>("mime")!!)
            "write" -> {
                val uri = call.argument<String>("uri")!!
                val bytes = call.argument<ByteArray>("bytes")!!
                (streams[uri] ?: throw IllegalStateException("no stream")).write(bytes)
                null
            }
            "finish" -> finish(call.argument<String>("uri")!!)
            "abort" -> { abort(call.argument<String>("uri")!!); null }
            "cleanupPending" -> { cleanupPending(); null }
            "exists" -> exists(Uri.parse(call.argument<String>("uri")!!))
            "delete" -> delete(Uri.parse(call.argument<String>("uri")!!))
            "open" -> open(Uri.parse(call.argument<String>("uri")!!), call.argument<String>("mime")!!)
            "share" -> share(Uri.parse(call.argument<String>("uri")!!), call.argument<String>("mime")!!)
            else -> throw IllegalArgumentException("unknown method")
        }
    }

    private fun begin(name: String, mime: String): String {
        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, name)
            put(MediaStore.Audio.Media.MIME_TYPE, mime)
            put(MediaStore.Audio.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("insert failed")
        val out = contentResolver.openOutputStream(uri, "w")
        if (out == null) {
            contentResolver.delete(uri, null, null)
            throw IOException("open failed")
        }
        streams[uri.toString()] = out
        return uri.toString()
    }

    private fun finish(uriStr: String): Long {
        streams.remove(uriStr)?.apply { flush(); close() }
        val uri = Uri.parse(uriStr)
        val values = ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }
        contentResolver.update(uri, values, null, null)
        contentResolver.query(uri, arrayOf(MediaStore.Audio.Media.SIZE), null, null, null)?.use {
            if (it.moveToFirst()) return it.getLong(0)
        }
        return 0L
    }

    private fun abort(uriStr: String) {
        try { streams.remove(uriStr)?.close() } catch (_: Exception) {}
        try { contentResolver.delete(Uri.parse(uriStr), null, null) } catch (_: Exception) {}
    }

    @Suppress("DEPRECATION")
    private fun cleanupPending() {
        val base = MediaStore.setIncludePending(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)
        val ids = ArrayList<Long>()
        contentResolver.query(
            base,
            arrayOf(MediaStore.Audio.Media._ID),
            "${MediaStore.Audio.Media.IS_PENDING}=1 AND ${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ?",
            arrayOf("$relativePath%"),
            null,
        )?.use { while (it.moveToNext()) ids.add(it.getLong(0)) }
        for (id in ids) {
            try {
                contentResolver.delete(
                    android.content.ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id),
                    null, null,
                )
            } catch (_: Exception) {}
        }
    }

    private fun exists(uri: Uri): Boolean = try {
        contentResolver.query(uri, arrayOf(MediaStore.Audio.Media._ID), null, null, null)
            ?.use { it.moveToFirst() } ?: false
    } catch (_: Exception) { false }

    private fun delete(uri: Uri): Boolean = try {
        contentResolver.delete(uri, null, null) > 0
    } catch (_: SecurityException) { false }

    private fun open(uri: Uri, mime: String): String {
        if (!exists(uri)) return "missing"
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try { startActivity(intent); "ok" } catch (_: ActivityNotFoundException) { "noApp" }
    }

    private fun share(uri: Uri, mime: String): String {
        if (!exists(uri)) return "missing"
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "ok"
        } catch (_: ActivityNotFoundException) { "noApp" }
    }
}
