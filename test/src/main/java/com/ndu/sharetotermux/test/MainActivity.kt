package com.ndu.sharetotermux.test

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Test app: asks Termux to write a small file into its home directory.
 *
 * Termux setup (inside Termux):
 *   mkdir -p ~/.termux
 *   echo "allow-external-apps = true" >> ~/.termux/termux.properties
 *   termux-reload-settings
 *
 * Then tap the button and check ~/external_access_test.txt in Termux.
 */
class MainActivity : Activity() {

    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        status = TextView(this).apply { setPadding(32, 32, 32, 32) }
        val button = Button(this).apply {
            text = "Write test file in Termux"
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
        if (checkSelfPermission(TERMUX_PERMISSION) == PackageManager.PERMISSION_GRANTED) {
            sendToTermux()
        } else {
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
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                sendToTermux()
            } else {
                report("Permission denied. Grant the Termux RUN_COMMAND permission and try again.")
            }
        }
    }

    private fun sendToTermux() {
        val timestamp = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
        val line = "Written by Termux Access Test at $timestamp"
        // Single quotes keep the shell from expanding anything in the text.
        val script = "printf '%s\\n' '$line' > $TERMUX_HOME/$TEST_FILE"

        val intent = Intent(ACTION_RUN_COMMAND).apply {
            setClassName(TERMUX_PACKAGE, TERMUX_RUN_COMMAND_SERVICE)
            putExtra(EXTRA_PATH, TERMUX_SH)
            putExtra(EXTRA_ARGUMENTS, arrayOf("-c", script))
            putExtra(EXTRA_WORKDIR, TERMUX_HOME)
            putExtra(EXTRA_BACKGROUND, true)
        }
        try {
            startService(intent)
            report("Command sent. Check ~/$TEST_FILE in Termux.")
        } catch (e: SecurityException) {
            report("Blocked. Set allow-external-apps = true in Termux and run termux-reload-settings.")
        } catch (e: ActivityNotFoundException) {
            report("Termux not found. Install Termux and try again.")
        }
    }

    private fun report(message: String) {
        status.text = message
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

        private const val TERMUX_HOME = "/data/data/com.termux/files/home"
        private const val TERMUX_SH = "/data/data/com.termux/files/usr/bin/sh"
        private const val TEST_FILE = "external_access_test.txt"
    }
}
