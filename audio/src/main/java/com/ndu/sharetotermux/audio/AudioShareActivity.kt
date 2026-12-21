package com.ndu.sharetotermux.audio

import com.ndu.sharetotermux.shared.BaseShareActivity

/** Share target that adds whole videos to the audio queue. */
class AudioShareActivity : BaseShareActivity() {
    override fun onLinkShared(url: String) = enqueue(arrayOf("audio", url))
}
