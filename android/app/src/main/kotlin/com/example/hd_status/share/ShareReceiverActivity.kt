package com.example.hd_status.share

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.os.Bundle
import com.example.hd_status.MainActivity

/**
 * Receives "Share to HD Status" and forwards it to [MainActivity] in the
 * app's own task, then closes. Without this hop Android would start a second
 * MainActivity (and Flutter engine) inside the sharing app's task. The
 * running app gets the share in `onNewIntent`; a cold one in `onCreate`.
 * Read access to the shared URIs is passed along with the forwarded intent.
 */
class ShareReceiverActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val incoming = intent
        if (IncomingShare.isShare(incoming)) {
            val forward = Intent(this, MainActivity::class.java).apply {
                action = incoming.action
                type = incoming.type
                incoming.extras?.let { putExtras(it) }
                clipData = clipFor(incoming)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
            startActivity(forward)
        }
        finish()
    }

    /** Every shared URI in the ClipData, so the read grant covers all of them. */
    private fun clipFor(incoming: Intent): ClipData? {
        incoming.clipData?.let { return it }
        val uris = IncomingShare.uris(this, incoming)
        if (uris.isEmpty()) return null
        return ClipData.newRawUri(null, uris.first()).apply {
            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
        }
    }
}
