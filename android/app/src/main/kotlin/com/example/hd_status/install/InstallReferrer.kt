package com.example.hd_status.install

import android.content.Context
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener

/**
 * Reads the Play Install Referrer string (Mobile API spec §2.1: a promoter
 * code arrives as utm_source=HDS-XXXX). Calls back exactly once with the
 * raw referrer, or null when Play can't provide one (sideloaded build,
 * old Play Store, service unavailable).
 */
object InstallReferrer {
    fun fetch(context: Context, callback: (String?) -> Unit) {
        val client = InstallReferrerClient.newBuilder(context).build()
        var done = false
        fun finish(value: String?) {
            if (done) return
            done = true
            runCatching { client.endConnection() }
            callback(value)
        }
        try {
            client.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(responseCode: Int) {
                    if (responseCode == InstallReferrerClient.InstallReferrerResponse.OK) {
                        finish(runCatching { client.installReferrer.installReferrer }.getOrNull())
                    } else {
                        finish(null)
                    }
                }

                override fun onInstallReferrerServiceDisconnected() = finish(null)
            })
        } catch (e: Exception) {
            finish(null)
        }
    }
}
