package com.navlinlabs.xpenzi

import android.app.Notification
import android.content.Context
import android.service.notification.StatusBarNotification
import notification.listener.service.NotificationListener
import org.json.JSONArray
import org.json.JSONObject

class XpenziNotificationListenerService : NotificationListener() {
    companion object {
        const val PREFS_NAME = "xpenzi_native_notif_queue"
        const val KEY_QUEUE = "queued_notifications"
        private const val MAX_QUEUE_SIZE = 150
        val LOCK = Any()

        fun drainQueue(context: Context): String {
            synchronized(LOCK) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                if (raw != "[]") {
                    prefs.edit().putString(KEY_QUEUE, "[]").commit()
                }
                return raw
            }
        }

        fun getQueueCount(context: Context): Int {
            synchronized(LOCK) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                return try {
                    JSONArray(raw).length()
                } catch (_: Exception) {
                    0
                }
            }
        }

        fun removeMatching(context: Context, packageName: String, title: String, content: String) {
            synchronized(LOCK) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                if (raw == "[]") return
                try {
                    val arr = JSONArray(raw)
                    val next = JSONArray()
                    var removed = false
                    for (i in 0 until arr.length()) {
                        val obj = arr.optJSONObject(i) ?: continue
                        if (!removed &&
                            obj.optString("packageName") == packageName &&
                            obj.optString("title") == title &&
                            obj.optString("content") == content
                        ) {
                            removed = true
                            continue
                        }
                        next.put(obj)
                    }
                    if (removed) {
                        prefs.edit().putString(KEY_QUEUE, next.toString()).commit()
                    }
                } catch (_: Exception) {
                }
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        // Keep plugin's live EventChannel stream working when app or foreground service is active
        try {
            super.onNotificationPosted(sbn)
        } catch (_: Exception) {
        }

        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == applicationContext.packageName) return

        val notification = sbn.notification ?: return
        val flags = notification.flags
        if ((flags and Notification.FLAG_ONGOING_EVENT) != 0 ||
            (flags and Notification.FLAG_GROUP_SUMMARY) != 0
        ) {
            return
        }

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val normalText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val content = if (bigText.length >= normalText.length) bigText else normalText

        val combined = "$title $content".trim()
        if (combined.isEmpty()) return

        // Lightweight pre-filter: only queue notifications that contain at least one digit
        if (!combined.any { it.isDigit() }) return

        val eventId = "${pkg}_${sbn.postTime}_${title.hashCode()}_${content.hashCode()}"

        synchronized(LOCK) {
            try {
                val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val existingRaw = prefs.getString(KEY_QUEUE, "[]") ?: "[]"
                val arr = try {
                    JSONArray(existingRaw)
                } catch (_: Exception) {
                    JSONArray()
                }

                // Avoid duplicate entry for the same eventId
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i)
                    if (obj != null && obj.optString("id") == eventId) {
                        return
                    }
                }

                val item = JSONObject().apply {
                    put("id", eventId)
                    put("packageName", pkg)
                    put("title", title)
                    put("content", content)
                    put("timestamp", sbn.postTime)
                }
                arr.put(item)

                // Trim oldest items if queue exceeds MAX_QUEUE_SIZE
                val trimmed = if (arr.length() > MAX_QUEUE_SIZE) {
                    val next = JSONArray()
                    for (i in (arr.length() - MAX_QUEUE_SIZE) until arr.length()) {
                        next.put(arr.get(i))
                    }
                    next
                } else {
                    arr
                }

                prefs.edit().putString(KEY_QUEUE, trimmed.toString()).commit()
            } catch (_: Exception) {
            }
        }
    }
}
