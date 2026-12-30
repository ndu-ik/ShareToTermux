package com.ndu.sharetotermux.test

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.app.Activity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Test app: writes a queue file into normal shared storage (Downloads).
 *
 * Each tap writes one file to Download/ShareToTermux/queue/.
 * In Termux, run termux-setup-storage once, then the file appears at
 * ~/storage/downloads/ShareToTermux/queue/.
 */
class MainActivity : Activity() {

    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        status = TextView(this).apply { setPadding(32, 32, 32, 32) }
        val button = Button(this).apply {
            text = "Write queue file"
            setOnClickListener { onWriteClicked() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(48, 48, 48, 48)
            addView(button)
            addView(status)
        })
    }

    private fun onWriteClicked() {
        // Android 9 and older need the storage permission. Android 10+ does not
        // for files this way (MediaStore).
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), REQ_STORAGE)
        } else {
            writeQueueFile()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_STORAGE) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                writeQueueFile()
            } else {
                report("Storage permission denied.")
            }
        }
    }

    private fun writeQueueFile() {
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
        val fileName = "test-$stamp.txt"
        val content = "Written by Termux Access Test at $stamp\n"
        try {
            val where = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                writeWithMediaStore(fileName, content)
            } else {
                writeLegacy(fileName, content)
            }
            report("Wrote $where")
        } catch (e: Exception) {
            report("Write failed: ${e.message}")
        }
    }

    /** Android 10+: write into Downloads through MediaStore, no storage permission needed. */
    private fun writeWithMediaStore(fileName: String, content: String): String {
        val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/$QUEUE_DIR"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "text/plain")
            put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("MediaStore insert returned null")
        resolver.openOutputStream(uri)?.use { it.write(content.toByteArray()) }
            ?: throw IllegalStateException("could not open output stream")
        values.clear()
        values.put(MediaStore.Downloads.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        return "Download/$QUEUE_DIR/$fileName"
    }

    /** Android 9 and older: write directly to the public Downloads folder. */
    @Suppress("DEPRECATION")
    private fun writeLegacy(fileName: String, content: String): String {
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), QUEUE_DIR)
        if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("could not create folder")
        File(dir, fileName).writeText(content)
        return "Download/$QUEUE_DIR/$fileName"
    }

    private fun report(message: String) {
        status.text = message
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    companion object {
        private const val REQ_STORAGE = 1
        private const val QUEUE_DIR = "ShareToTermux/queue"
    }
}
