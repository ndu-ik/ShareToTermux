package com.ndu.sharetotermux.test

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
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
 * Test app: writes a queue file into shared storage, then asks Termux to
 * process it right away.
 *
 * Each tap writes Download/ShareToTermux/queue/<name>.txt. Then it sends
 * Termux a command to run ~/queue-process.sh <name>.txt. If Termux refuses,
 * the file is still there and the watcher in Termux picks it up.
 *
 * Termux setup: termux-setup-storage once, and copy scripts/queue-process.sh
 * to ~/queue-process.sh. Set allow-external-apps = true (see README).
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
        val needed = mutableListOf<String>()
        // Android 9 and older need the storage permission. Android 10+ does not
        // for files this way (MediaStore).
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            needed += Manifest.permission.WRITE_EXTERNAL_STORAGE
        }
        if (checkSelfPermission(TERMUX_PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            needed += TERMUX_PERMISSION
        }
        if (needed.isEmpty()) {
            writeAndTrigger()
        } else {
            requestPermissions(needed.toTypedArray(), REQ_PERMISSIONS)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_PERMISSIONS) {
            // Storage is only needed on Android 9 and older. Termux is needed for the trigger.
            // Without Termux access the file is still written, for the watcher.
            writeAndTrigger()
        }
    }

    private fun writeAndTrigger() {
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
        val fileName = "test-$stamp.txt"
        val content = "Written by Termux Access Test at $stamp\n"
        try {
            val where = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                writeWithMediaStore(fileName, content)
            } else {
                writeLegacy(fileName, content)
            }
            val triggered = triggerTermux(fileName)
            report(
                if (triggered) "Wrote $where and asked Termux to process it."
                else "Wrote $where. Termux trigger failed; the watcher will pick it up."
            )
        } catch (e: Exception) {
            report("Write failed: ${e.message}")
        }
    }

    /** Asks Termux to run queue-process.sh on the new file. Returns false if Termux refused. */
    private fun triggerTermux(fileName: String): Boolean {
        val intent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, "$TERMUX_HOME/queue-process.sh")
            putExtra(EXTRA_ARGUMENTS, arrayOf(fileName))
            putExtra(EXTRA_WORKDIR, TERMUX_HOME)
            putExtra(EXTRA_BACKGROUND, true)
        }
        return try {
            startService(intent)
            true
        } catch (e: SecurityException) {
            false
        } catch (e: ActivityNotFoundException) {
            false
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
        private const val REQ_PERMISSIONS = 1
        private const val QUEUE_DIR = "ShareToTermux/queue"

        private const val TERMUX_PACKAGE = "com.termux"
        private const val TERMUX_RUN_COMMAND_SERVICE = "com.termux.app.RunCommandService"
        private const val ACTION_RUN_COMMAND = "com.termux.RUN_COMMAND"
        private const val EXTRA_PATH = "com.termux.RUN_COMMAND_PATH"
        private const val EXTRA_ARGUMENTS = "com.termux.RUN_COMMAND_ARGUMENTS"
        private const val EXTRA_WORKDIR = "com.termux.RUN_COMMAND_WORKDIR"
        private const val EXTRA_BACKGROUND = "com.termux.RUN_COMMAND_BACKGROUND"
        private const val TERMUX_PERMISSION = "com.termux.permission.RUN_COMMAND"
        private const val TERMUX_HOME = "/data/data/com.termux/files/home"
    }
}
