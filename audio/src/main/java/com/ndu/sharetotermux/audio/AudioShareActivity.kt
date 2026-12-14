package com.ndu.sharetotermux.audio

import com.ndu.sharetotermux.shared.BaseShareActivity

/** Share target that adds links to the audio queue. */
class AudioShareActivity : BaseShareActivity() {
    override val queueMode: String = "audio"
}
