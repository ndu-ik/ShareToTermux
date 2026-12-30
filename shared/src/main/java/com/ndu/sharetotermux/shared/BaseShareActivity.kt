package com.ndu.sharetotermux.shared

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Shared logic for the share targets. A subclass gets the shared link in
 * onLinkShared() and calls enqueue() with the arguments for ytq-add.sh.
 *
 * enqueue() writes a job file to Download/ShareToTermux/queue/, then asks
 * Termux to process it right away. If Termux refuses, the file stays in the
 * queue and the watcher in Termux picks it up. Nothing opens a Termux window.
 *
 * Job file format: first line "ytq-add", then one argument per line.
 */
abstract class BaseShareActivity : Activity() {

    private var pendingArgs: Array<String>? = null

    /** Called with the first YouTube-style link found in the shared text. */
    protected abstract fun onLinkShared(url: String)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val text = if (intent?.action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_TEXT)
        } else {
            null
        }
        val url = text?.let { URL_REGEX.find(it)?.value }

        if (url == null) {
            toast("No link found in the shared text.")
            finish()
            return
        }
        onLinkShared(url)
    }

    /** Writes the job to the queue folder, then asks Termux to run it, asking for permissions first if needed. */
    protected fun enqueue(args: Array<String>) {
        val needed = mutableListOf<String>()
        // Android 9 and older need the storage permission. Android 10+ uses MediaStore.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            needed += Manifest.permission.WRITE_EXTERNAL_STORAGE
        }
        if (checkSelfPermission(TERMUX_PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            needed += TERMUX_PERMISSION
        }
        if (needed.isEmpty()) {
            submit(args)
            finish()
        } else {
            pendingArgs = args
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
            // Without Termux access the job is still written, for the watcher.
            pendingArgs?.let { submit(it) }
        }
        finish()
    }

    /** Writes the job file, then asks Termux to process it. */
    private fun submit(args: Array<String>) {
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss-SSS", Locale.US).format(Date())
        val fileName = "job-$stamp.txt"
        val content = buildString {
            append(JOB_HEADER).append('\n')
            args.forEach { append(it).append('\n') }
        }
        try {
            writeQueueFile(fileName, content)
        } catch (e: Exception) {
            toast("Could not write to the queue folder: ${e.message}")
            return
        }
        if (triggerTermux(fileName)) {
            toast("Added to the queue.")
        } else {
            toast("Saved. Termux is not reachable, so the watcher will add it.")
        }
    }

    /** Asks Termux to run queue-process.sh on the job file. Returns false if Termux refused. */
    private fun triggerTermux(fileName: String): Boolean {
        val intent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, "$TERMUX_HOME/Download/queue-process.sh")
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

    /** Android 10+: MediaStore, no storage permission needed. Android 9 and older: direct file. */
    private fun writeQueueFile(fileName: String, content: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, "text/plain")
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$QUEUE_DIR")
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
        } else {
            @Suppress("DEPRECATION")
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), QUEUE_DIR)
            if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("could not create folder")
            File(dir, fileName).writeText(content)
        }
    }

    protected fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    companion object {
        private const val TERMUX_PACKAGE = "com.termux"
        private const val TERMUX_RUN_COMMAND_SERVICE = "com.termux.app.RunCommandService"
        private const val ACTION_RUN_COMMAND = "com.termux.RUN_COMMAND"
        private const val EXTRA_PATH = "com.termux.RUN_COMMAND_PATH"
        private const val EXTRA_ARGUMENTS = "com.termux.RUN_COMMAND_ARGUMENTS"
        private const val EXTRA_WORKDIR = "com.termux.RUN_COMMAND_WORKDIR"
        private const val EXTRA_BACKGROUND = "com.termux.RUN_COMMAND_BACKGROUND"

        private const val TERMUX_PERMISSION = "com.termux.permission.RUN_COMMAND"
        private const val REQ_PERMISSIONS = 1

        private const val TERMUX_HOME = "/data/data/com.termux/files/home"
        private const val QUEUE_DIR = "ShareToTermux/queue"
        const val JOB_HEADER = "ytq-add"

        private val URL_REGEX = Regex("""https?://[^\s]+""")
    }
}
