package com.ndu.sharetotermux

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Toast

/**
 * Receives ACTION_SEND text from the share sheet, extracts the first
 * http(s) link, and asks Termux to run ~/bin/yt-share.sh with that link.
 *
 * Termux's RUN_COMMAND permission is a runtime permission, so the first
 * share asks for it; the command is sent once it is granted.
 */
class ShareActivity : Activity() {

    companion object {
        private const val TERMUX_PACKAGE = "com.termux"
        private const val TERMUX_RUN_COMMAND_SERVICE = "com.termux.app.RunCommandService"
        private const val ACTION_RUN_COMMAND = "com.termux.RUN_COMMAND"
        private const val EXTRA_PATH = "com.termux.RUN_COMMAND_PATH"
        private const val EXTRA_ARGUMENTS = "com.termux.RUN_COMMAND_ARGUMENTS"
        private const val EXTRA_WORKDIR = "com.termux.RUN_COMMAND_WORKDIR"
        private const val EXTRA_BACKGROUND = "com.termux.RUN_COMMAND_BACKGROUND"

        private const val TERMUX_PERMISSION = "com.termux.permission.RUN_COMMAND"
        private const val REQ_TERMUX_PERMISSION = 1

        // Termux's home is fixed; the script lives in ~/bin.
        private const val SCRIPT_PATH =
            "/data/data/com.termux/files/home/bin/yt-share.sh"
        private const val WORK_DIR = "/data/data/com.termux/files/home"

        private val URL_REGEX = Regex("""https?://[^\s]+""")
    }

    private var pendingUrl: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val sharedText = if (intent?.action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_TEXT)
        } else {
            null
        }

        val url = sharedText?.let { URL_REGEX.find(it)?.value }

        if (url == null) {
            toast(getString(R.string.no_url))
            finish()
            return
        }

        pendingUrl = url

        if (checkSelfPermission(TERMUX_PERMISSION) == PackageManager.PERMISSION_GRANTED) {
            launchTermux(url)
            finish()
        } else {
            requestPermissions(arrayOf(TERMUX_PERMISSION), REQ_TERMUX_PERMISSION)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)

        if (requestCode == REQ_TERMUX_PERMISSION) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            val url = pendingUrl
            if (granted && url != null) {
                launchTermux(url)
            } else {
                toast(getString(R.string.termux_permission_denied))
            }
        }
        finish()
    }

    private fun launchTermux(url: String) {
        // Termux runs yt-share.sh with the link as its argument. yt-share.sh
        // ends with "Press Enter to close", so the session stays open for the
        // user to see the download output (background = false).
        val runIntent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, SCRIPT_PATH)
            putExtra(EXTRA_ARGUMENTS, arrayOf(url))
            putExtra(EXTRA_WORKDIR, WORK_DIR)
            putExtra(EXTRA_BACKGROUND, false)
        }

        try {
            // Open Termux's main screen first (starts it if it is not running),
            // so the user sees the session the command runs in.
            packageManager.getLaunchIntentForPackage(TERMUX_PACKAGE)?.let {
                startActivity(it)
            }
            startService(runIntent)
            toast(getString(R.string.sent_to_termux))
        } catch (e: SecurityException) {
            // Usually allow-external-apps is off, or the permission was revoked.
            toast(getString(R.string.termux_failed))
        } catch (e: ActivityNotFoundException) {
            toast(getString(R.string.termux_failed))
        }
    }

    private fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }
}
