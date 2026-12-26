package app.tauri.sharehub

import android.app.Activity
import android.app.Application
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import java.util.WeakHashMap

/**
 * Keeps the intents an activity gets before the plugin is loaded, which is only once the web
 * view exists.
 *
 * Android often ends an app that is in the background and keeps its place in the recent apps.
 * When something is then shared to it, Android first creates the activity again with the intent
 * it started with long ago, and right after that calls onNewIntent with the share. Nobody
 * listens yet at that point, so the share would be lost and the old intent handled twice.
 */
internal object EarlyIntents : Application.ActivityLifecycleCallbacks {
    private val waiting = WeakHashMap<Activity, MutableList<Intent>>()

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
        val intents = mutableListOf<Intent>()
        // With saved state this is an activity from before, and its first intent is an old one.
        if (savedInstanceState == null) activity.intent?.let { intents.add(it) }
        waiting[activity] = intents
        (activity as? ComponentActivity)?.addOnNewIntentListener { waiting[activity]?.add(it) }
    }

    /** What came so far, once. After this the plugin's own onNewIntent takes over. */
    fun take(activity: Activity): List<Intent>? = waiting.remove(activity)

    override fun onActivityStarted(activity: Activity) {}
    override fun onActivityResumed(activity: Activity) {}
    override fun onActivityPaused(activity: Activity) {}
    override fun onActivityStopped(activity: Activity) {}
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
    override fun onActivityDestroyed(activity: Activity) {
        waiting.remove(activity)
    }
}

/** Android creates content providers before the first activity. This one holds no content. */
class SharehubStart : ContentProvider() {
    override fun onCreate(): Boolean {
        (context?.applicationContext as? Application)
            ?.registerActivityLifecycleCallbacks(EarlyIntents)
        return true
    }

    override fun query(
        uri: Uri, projection: Array<String>?, selection: String?,
        selectionArgs: Array<String>?, sortOrder: String?
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?): Int = 0
    override fun update(
        uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<String>?
    ): Int = 0
}
