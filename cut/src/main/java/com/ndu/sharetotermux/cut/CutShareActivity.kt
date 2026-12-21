package com.ndu.sharetotermux.cut

import android.app.AlertDialog
import android.text.InputType
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import com.ndu.sharetotermux.shared.BaseShareActivity

/**
 * Share target for cutting part of a video. Shows a popup asking for audio or
 * video, the start time and the end time. The cut is then added to the queue.
 */
class CutShareActivity : BaseShareActivity() {

    override fun onLinkShared(url: String) {
        val pad = (16 * resources.displayMetrics.density).toInt()

        val audioButton = RadioButton(this).apply { text = "Audio (MP3)"; id = View.generateViewId() }
        val videoButton = RadioButton(this).apply { text = "Video"; id = View.generateViewId(); isChecked = true }
        val group = RadioGroup(this).apply {
            orientation = RadioGroup.HORIZONTAL
            addView(audioButton)
            addView(videoButton)
        }
        val startField = EditText(this).apply {
            hint = "Start, e.g. 1:30"
            inputType = InputType.TYPE_CLASS_TEXT
        }
        val endField = EditText(this).apply {
            hint = "End, e.g. 2:45 (empty = to the end)"
            inputType = InputType.TYPE_CLASS_TEXT
        }
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, 0)
            addView(group)
            addView(startField)
            addView(endField)
        }

        val dialog = AlertDialog.Builder(this)
            .setTitle("Cut to Termux")
            .setView(layout)
            .setPositiveButton("Go", null)   // set below, so a bad time keeps the popup open
            .setNegativeButton("Cancel", null)
            .setOnCancelListener { finish() }
            .create()

        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_NEGATIVE).setOnClickListener {
                dialog.dismiss()
                finish()
            }
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val start = startField.text.toString().trim()
                val end = endField.text.toString().trim()
                val mode = if (group.checkedRadioButtonId == audioButton.id) "cut-audio" else "cut-video"

                val startSeconds = seconds(start)
                if (startSeconds == null) {
                    toast("Start time: use 90, 1:30 or 1:02:30.")
                    return@setOnClickListener
                }
                if (end.isNotEmpty()) {
                    val endSeconds = seconds(end)
                    if (endSeconds == null) {
                        toast("End time: use 90, 2:45 or 1:02:30.")
                        return@setOnClickListener
                    }
                    if (endSeconds <= startSeconds) {
                        toast("End must be after the start.")
                        return@setOnClickListener
                    }
                }

                dialog.dismiss()
                enqueue(arrayOf(mode, url, start, end))
            }
        }
        dialog.show()
    }

    /** "90", "1:30" or "1:02:30" to seconds. Null if the format is wrong. */
    private fun seconds(text: String): Long? {
        if (!TIME.matches(text)) return null
        return text.split(":").fold(0L) { total, part -> total * 60 + part.toLong() }
    }

    companion object {
        private val TIME = Regex("""\d+(:\d{1,2}){0,2}""")
    }
}
