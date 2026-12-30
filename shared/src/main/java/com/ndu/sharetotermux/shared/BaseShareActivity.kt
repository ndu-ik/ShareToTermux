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
import android.util.Log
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
 * enqueue() does two things:
 *  1. Asks Termux to run ytq-add.sh with the arguments right away.
 *  2. After a delay, writes the same job to Download/ShareToTermux/queue/.
 *     The watcher in Termux adds it. If step 1 worked, ytq-add.sh already
 *     has the job, so the watcher ignores the file.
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
            dispatch(args)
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
            pendingArgs?.let { dispatch(it) }
        }
        finish()
    }

    /**
     * Sends the command, then writes the queue file after a delay. If the
     * command could not be sent, the queue file is written at once.
     */
    private fun dispatch(args: Array<String>) {
        val sent = sendCommand(args)
        toast(
            if (sent) "Sent to Termux."
            else "Could not reach Termux. The watcher will add it."
        )
        val delayMs = if (sent) QUEUE_DELAY_MS else 0L
        Thread {
            try {
                Thread.sleep(delayMs)
                writeJob(args)
            } catch (e: Exception) {
                Log.e(TAG, "Could not write the queue file", e)
            }
        }.start()
    }

    /** Asks Termux to run ytq-add.sh with the arguments. Returns false if Termux refused. */
    private fun sendCommand(args: Array<String>): Boolean {
        if (checkSelfPermission(TERMUX_PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            return false
        }
        val intent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, ADD_SCRIPT)
            putExtra(EXTRA_ARGUMENTS, args)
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

    /** Writes the job to the queue folder. */
    private fun writeJob(args: Array<String>) {
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss-SSS", Locale.US).format(Date())
        val content = buildString {
            append(JOB_HEADER).append('\n')
            args.forEach { append(it).append('\n') }
        }
        writeQueueFile("job-$stamp.txt", content)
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
        private const val ADD_SCRIPT = "$TERMUX_HOME/Download/ytq-add.sh"
        private const val QUEUE_DIR = "ShareToTermux/queue"
        const val JOB_HEADER = "ytq-add"

        // Time to let the command run before the queue file appears.
        private const val QUEUE_DELAY_MS = 20_000L
        private const val TAG = "ShareToTermux"

        private val URL_REGEX = Regex("""https?://[^\s]+""")
    }
}
