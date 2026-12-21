package com.ndu.sharetotermux.video

import com.ndu.sharetotermux.shared.BaseShareActivity

/** Share target that adds whole videos to the video queue. */
class VideoShareActivity : BaseShareActivity() {
    override fun onLinkShared(url: String) = enqueue(arrayOf("video", url))
}
