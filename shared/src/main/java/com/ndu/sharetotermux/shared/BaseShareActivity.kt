package com.ndu.sharetotermux.shared

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Toast

/**
 * Shared logic for the Video and Audio share targets. Each subclass only says
 * which queue its links go to.
 *
 * The link is passed to ytq-add.sh in Termux, which adds it to the queue and
 * starts the background worker if needed. Nothing opens a Termux window.
 */
abstract class BaseShareActivity : Activity() {

    /** "video" or "audio". */
    abstract val queueMode: String

    private var pendingUrl: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val text = if (intent?.action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_TEXT)
        } else {
            null
        }
        val url = text?.let { URL_REGEX.find(it)?.value }

        if (url == null) {
            toast("No YouTube link found in the shared text.")
            finish()
            return
        }

        pendingUrl = url
        if (checkSelfPermission(TERMUX_PERMISSION) == PackageManager.PERMISSION_GRANTED) {
            sendToTermux(url)
            finish()
        } else {
            // Termux's RUN_COMMAND permission is a runtime permission: ask once.
            requestPermissions(arrayOf(TERMUX_PERMISSION), REQ_PERMISSION)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_PERMISSION) {
            val url = pendingUrl
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED && url != null) {
                sendToTermux(url)
            } else {
                toast("Termux permission was denied, so the link was not sent.")
            }
        }
        finish()
    }

    private fun sendToTermux(url: String) {
        val intent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, ADD_SCRIPT)
            putExtra(EXTRA_ARGUMENTS, arrayOf(queueMode, url))
            putExtra(EXTRA_WORKDIR, TERMUX_HOME)
            putExtra(EXTRA_BACKGROUND, true)
        }
        try {
            startService(intent)
            toast("Added to the queue.")
        } catch (e: SecurityException) {
            // Usually allow-external-apps is off, or the permission was revoked.
            toast("Could not reach Termux. Check the setup steps in the README.")
        } catch (e: ActivityNotFoundException) {
            toast("Could not reach Termux. Check the setup steps in the README.")
        }
    }

    private fun toast(message: String) {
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
        private const val REQ_PERMISSION = 1

        // Termux paths. Scripts live in ~/Download (see README).
        private const val TERMUX_HOME = "/data/data/com.termux/files/home"
        private const val ADD_SCRIPT = "$TERMUX_HOME/Download/ytq-add.sh"

        private val URL_REGEX = Regex("""https?://[^\s]+""")
    }
}
