package com.ndu.sharetotermux.video

import com.ndu.sharetotermux.shared.BaseShareActivity

/** Share target that adds links to the video queue. */
class VideoShareActivity : BaseShareActivity() {
    override val queueMode: String = "video"
}
