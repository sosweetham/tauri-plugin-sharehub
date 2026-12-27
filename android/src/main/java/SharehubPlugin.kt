package app.tauri.sharehub

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.WebView
import androidx.activity.result.ActivityResult
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import app.tauri.Logger
import app.tauri.annotation.ActivityCallback
import app.tauri.annotation.Command
import app.tauri.annotation.InvokeArg
import app.tauri.annotation.TauriPlugin
import app.tauri.plugin.Invoke
import app.tauri.plugin.JSObject
import app.tauri.plugin.Plugin
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

@InvokeArg
class ShareTextOptions {
    lateinit var text: String
    var mimeType: String = "text/plain"
    var title: String? = null
}

@InvokeArg
class ShareFileOptions {
    lateinit var url: String
    var mimeType: String = "*/*"
    var title: String? = null
}

@InvokeArg
class ClearOptions {
    /** Everything when left out. */
    var ids: List<String>? = null
}

@TauriPlugin
class SharehubPlugin(private val activity: Activity): Plugin(activity) {

    /**
     * Copying happens here, off the UI thread, which would otherwise hang on a large video.
     * It is one thread so that getPendingShares waits for a share that is still being copied.
     */
    private val files = Executors.newSingleThreadExecutor()

    private val pickedAction = "${activity.packageName}.SHAREHUB_PICKED"

    // ----- Share OUT -----

    /** The call whose share sheet is open. Only used on the UI thread. */
    private var openShare: Invoke? = null

    /** Somebody picked an app, or "copy", in the share sheet. */
    private val pickedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            closeShare { it.resolve() }
        }
    }

    private fun startShare(invoke: Invoke) {
        closeShare { it.reject("Share cancelled") }
        openShare = invoke
        // The application's context, so that nothing leaks when the activity goes away.
        ContextCompat.registerReceiver(
            activity.applicationContext,
            pickedReceiver,
            IntentFilter(pickedAction),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    private fun closeShare(answer: (Invoke) -> Unit) {
        val invoke = openShare ?: return
        openShare = null
        activity.applicationContext.unregisterReceiver(pickedReceiver)
        answer(invoke)
    }

    /** The share sheet, which tells [pickedReceiver] when something is picked. */
    private fun chooser(invoke: Invoke, sendIntent: Intent, title: String?): Intent {
        startShare(invoke)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP_MR1) {
            return Intent.createChooser(sendIntent, title)
        }
        val immutable =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val sender = PendingIntent.getBroadcast(
            activity,
            0,
            Intent(pickedAction).setPackage(activity.packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or immutable
        ).intentSender
        return Intent.createChooser(sendIntent, title, sender).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
                // Also reports the sheet's own actions, such as copying the text.
                putExtra(Intent.EXTRA_CHOOSER_RESULT_INTENT_SENDER, sender)
            }
        }
    }

    /**
     * The sheet is gone. The result code cannot tell a finished share from a closed sheet: apps
     * that receive a share have no result to give, so it is nearly always RESULT_CANCELED. It
     * was closed when nothing was picked, and word of that can come a moment later.
     */
    private fun finishShare(invoke: Invoke, result: ActivityResult) {
        if (openShare !== invoke) return
        // Android 5.0 cannot say what was picked, so there every closed sheet counts as shared.
        val unknown = Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP_MR1
        if (unknown || result.resultCode != Activity.RESULT_CANCELED) {
            closeShare { it.resolve() }
            return
        }
        Handler(Looper.getMainLooper()).postDelayed({
            if (openShare === invoke) closeShare { it.reject("Share cancelled") }
        }, 500)
    }

    /**
     * Open the native sharing interface to share some text
     */
    @Command
    fun shareText(invoke: Invoke) {
        val args = invoke.parseArgs(ShareTextOptions::class.java)

        val sendIntent = Intent().apply {
            this.action = Intent.ACTION_SEND
            this.type = args.mimeType
            this.putExtra(Intent.EXTRA_TEXT, args.text)
            this.putExtra(Intent.EXTRA_TITLE, args.title)
        }

        val shareIntent = chooser(invoke, sendIntent, null)
        startActivityForResult(invoke, shareIntent, "shareTextResult")
    }

    @ActivityCallback
    private fun shareTextResult(invoke: Invoke, result: ActivityResult) {
        finishShare(invoke, result)
    }

    /**
     * Open the native sharing interface to share a file
     */
    @Command
    fun shareFile(invoke: Invoke) {
        val args = invoke.parseArgs(ShareFileOptions::class.java)

        files.execute {
            try {
                val sendIntent = shareFileIntent(args)
                activity.runOnUiThread {
                    startActivityForResult(invoke, chooser(invoke, sendIntent, args.title), "shareFileResult")
                }
            } catch (e: Exception) {
                invoke.reject(e.message ?: e.toString())
            }
        }
    }

    private fun shareFileIntent(args: ShareFileOptions): Intent {
        // Get the source file from the URL
        val sourceFile = if (args.url.startsWith("file://", ignoreCase = true)) {
            File(Uri.parse(args.url).path!!)
        } else {
            File(args.url)
        }

        // Each share gets its own folder. Copying straight into the cache folder emptied the
        // caller's file when it already lived there, and mixed up files with the same name.
        val outbox = File(activity.cacheDir, OUTBOX)
        outbox.listFiles()
            ?.filter { it.lastModified() < System.currentTimeMillis() - DAY_MS }
            ?.forEach { it.deleteRecursively() }
        val tempDir = File(outbox, UUID.randomUUID().toString()).apply { mkdirs() }
        val tempFile = File(tempDir, sourceFile.name)

        // Copy the source file to the temporary file
        sourceFile.inputStream().use { input ->
            tempFile.outputStream().use { output ->
                input.copyTo(output)
            }
        }

        // Get the authority from the app's manifest
        val authority = "${activity.packageName}.fileprovider"

        // Create a content URI for the file
        val contentUri = FileProvider.getUriForFile(activity, authority, tempFile)

        val sendIntent = Intent().apply {
            this.action = Intent.ACTION_SEND
            this.type = args.mimeType
            this.putExtra(Intent.EXTRA_STREAM, contentUri)
            this.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            this.putExtra(Intent.EXTRA_TITLE, args.title)
        }

        // Android 10+ requires ClipData so the share sheet can show a preview thumbnail.
        sendIntent.clipData = ClipData.newUri(activity.contentResolver, args.title ?: "", contentUri)

        return sendIntent
    }

    @ActivityCallback
    private fun shareFileResult(invoke: Invoke, result: ActivityResult) {
        finishShare(invoke, result)
    }

    // ----- Share IN (receive / share-target) -----

    /** Launched from a share -> the SEND intent is the activity's launch intent. */
    override fun load(webView: WebView) {
        super.load(webView)
        val intents = EarlyIntents.take(activity) ?: listOfNotNull(activity.intent)
        intents.forEach { handleSendIntent(it) }
    }

    /** Shared into while already running. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleSendIntent(intent)
    }

    private fun handleSendIntent(intent: Intent?) {
        if (intent == null) return
        // Guard against double-processing the same Intent object (load + onNewIntent).
        if (intent.getBooleanExtra(CONSUMED_FLAG, false)) return
        // Opened from the recent apps list: Android hands us the intent that first started the
        // app once more, without the flag above. That share was taken in the first time.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return

        val extract = when (intent.action) {
            Intent.ACTION_SEND -> ::extractSend
            Intent.ACTION_SEND_MULTIPLE -> ::extractSendMultiple
            else -> return
        }
        intent.putExtra(CONSUMED_FLAG, true)
        files.execute {
            try {
                receive(extract(intent))
            } catch (e: Exception) {
                Logger.error(getLogTag(), "could not take in a share", e)
            }
        }
    }

    private fun receive(items: List<JSONObject>) {
        if (items.isEmpty()) return
        ShareInbox.append(activity, items)
        // onShare: the JavaScript side reads the queue when it hears this. The web view may be
        // gone by the time this runs. The share is in the queue then, for the next start.
        activity.runOnUiThread {
            try {
                trigger("received", JSObject())
            } catch (e: Exception) {
                Logger.warn(getLogTag(), "could not announce a share: $e")
            }
        }
    }

    private fun extractSend(intent: Intent): List<JSONObject> {
        val out = ArrayList<JSONObject>()
        val stream = streamExtra(intent)
        // Not getStringExtra: that returns null for text with styling.
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (stream != null) {
            tryCopyUri(stream)?.let { out.add(it) }
        }
        // A share can carry BOTH a stream and a caption (e.g. a photo with text, or a
        // link with a preview image), so keep the text too rather than dropping it. With
        // no stream the text IS the share (ACTION_SEND text/plain).
        if (!text.isNullOrEmpty()) {
            out.add(textItem(text))
        }
        return out
    }

    private fun extractSendMultiple(intent: Intent): List<JSONObject> {
        return streamExtras(intent).mapNotNull { tryCopyUri(it) } +
            textExtras(intent).filter { it.isNotEmpty() }.map { textItem(it) }
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri

    @Suppress("DEPRECATION")
    private fun streamExtras(intent: Intent): List<Uri> =
        intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList()

    /** Several shared items come with a list of texts, or with one caption for all of them. */
    @Suppress("DEPRECATION")
    private fun textExtras(intent: Intent): List<String> =
        when (val text = intent.extras?.get(Intent.EXTRA_TEXT)) {
            is CharSequence -> listOf(text.toString())
            is List<*> -> text.filterIsInstance<CharSequence>().map { it.toString() }
            else -> emptyList()
        }

    private fun textItem(text: String): JSONObject {
        val trimmed = text.trim()
        val isUrl =
            (trimmed.startsWith("http://") || trimmed.startsWith("https://")) &&
                trimmed.none { it.isWhitespace() }
        return JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("kind", if (isUrl) "url" else "text")
            put("text", text)
            if (isUrl) put("url", trimmed)
        }
    }

    /**
     * The stream comes from another app, which may have deleted it or not granted access to
     * it. Skip what cannot be read: an exception here takes the whole app down.
     */
    private fun tryCopyUri(uri: Uri): JSONObject? =
        try {
            copyUri(uri)
        } catch (e: Exception) {
            Logger.error(getLogTag(), "could not read a shared item", e)
            null
        }

    /** Copies a `content://` stream into app storage while the read grant is alive. */
    private fun copyUri(uri: Uri): JSONObject? {
        if (isPrivate(uri)) {
            Logger.warn(getLogTag(), "ignored a shared item that points at this app's own files")
            return null
        }
        val resolver = activity.contentResolver
        val mime = resolver.getType(uri) ?: "application/octet-stream"

        var name: String? = null
        var size: Long = -1
        resolver.query(uri, null, null, null, null)?.use { c ->
            val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
            if (c.moveToFirst()) {
                if (nameIdx >= 0) name = c.getString(nameIdx)
                if (sizeIdx >= 0 && !c.isNull(sizeIdx)) size = c.getLong(sizeIdx)
            }
        }

        val id = UUID.randomUUID().toString()
        val ext = name?.substringAfterLast('.', "")?.takeIf { it.matches(EXTENSION) } ?: mimeExt(mime)
        val fileName = if (ext != null) "$id.$ext" else id

        val dir = ShareInbox.dir(activity).apply { mkdirs() }
        val dest = File(dir, fileName)
        val copied =
            resolver.openInputStream(uri)?.use { input ->
                dest.outputStream().use { output -> input.copyTo(output) }
                true
            } ?: false
        if (!copied) return null

        val kind = if (mime.startsWith("image/")) "image" else "file"
        return JSONObject().apply {
            put("id", id)
            put("kind", kind)
            put("name", name ?: fileName)
            put("mimeType", mime)
            put("size", if (size >= 0) size else dest.length())
            put("file", fileName)
        }
    }

    /**
     * Any app can send an intent whose stream points at our own private files, and we are
     * allowed to read those. Without this check it could make the app take in, and perhaps
     * upload, its own databases. What this plugin itself put up for sharing is fine, so that
     * sharing from the app to itself works.
     */
    private fun isPrivate(uri: Uri): Boolean = when (uri.scheme) {
        ContentResolver.SCHEME_FILE -> {
            val path = File(uri.path ?: "").canonicalPath
            listOfNotNull(activity.dataDir(), activity.externalCacheDir?.parentFile)
                .any { path.startsWith(it.canonicalPath + File.separator) }
        }
        ContentResolver.SCHEME_CONTENT -> {
            val authority = uri.authority?.substringAfterLast('@') ?: ""
            val owner = activity.packageManager.resolveContentProvider(authority, 0)?.packageName
            val path = uri.path ?: ""
            owner == activity.packageName && !(path.contains("/$OUTBOX/") && ".." !in path.split('/'))
        }
        else -> false
    }

    private fun Activity.dataDir(): File = File(applicationInfo.dataDir)

    private fun mimeExt(mime: String): String? = when (mime) {
        "image/jpeg" -> "jpg"
        "image/png" -> "png"
        "image/gif" -> "gif"
        "image/webp" -> "webp"
        "image/heic" -> "heic"
        "application/pdf" -> "pdf"
        "text/plain" -> "txt"
        else -> null
    }

    @Command
    fun getPendingShares(invoke: Invoke) {
        reply(invoke) {
            invoke.resolve(JSObject().apply { put("items", ShareInbox.read(activity)) })
        }
    }

    @Command
    fun clearPendingShares(invoke: Invoke) {
        val args = invoke.parseArgs(ClearOptions::class.java)
        reply(invoke) {
            val ids = args.ids
            if (ids == null) ShareInbox.clear(activity) else ShareInbox.remove(activity, ids.toSet())
            invoke.resolve()
        }
    }

    /** Runs [work] after what is still being copied. An exception on that thread ends the app. */
    private fun reply(invoke: Invoke, work: () -> Unit) = files.execute {
        try {
            work()
        } catch (e: Exception) {
            invoke.reject(e.message ?: e.toString())
        }
    }

    companion object {
        private const val CONSUMED_FLAG = "__sharehub_consumed"

        /** What may follow the dot in a file name we make. The name comes from another app. */
        private val EXTENSION = Regex("[A-Za-z0-9]{1,16}")

        /** Copies of the files being shared, in the cache folder. Kept for a day. */
        private const val OUTBOX = "sharehub-out"
        private const val DAY_MS = 24L * 60 * 60 * 1000
    }
}

/**
 * Durable inbound-share queue under `filesDir/sharehub/`. The manifest stores a
 * relative `file` per blob; reads rewrite that to an absolute `path` for the Rust
 * bridge, which then streams the bytes itself.
 */
private object ShareInbox {
    private const val DIR = "sharehub"
    private const val MANIFEST = "manifest.json"

    fun dir(activity: Activity): File = File(activity.filesDir, DIR)

    private fun manifestFile(activity: Activity): File = File(dir(activity), MANIFEST)

    @Synchronized
    fun append(activity: Activity, items: List<JSONObject>) {
        val arr = readRaw(activity)
        items.forEach { arr.put(it) }
        write(activity, arr)
    }

    @Synchronized
    fun read(activity: Activity): JSONArray {
        val raw = readRaw(activity)
        val base = dir(activity)
        val out = JSONArray()
        for (i in 0 until raw.length()) {
            val item = JSONObject(raw.getJSONObject(i).toString())
            val file = item.optString("file", "")
            if (file.isNotEmpty()) {
                item.put("path", File(base, file).absolutePath)
                item.remove("file")
            }
            out.put(item)
        }
        return out
    }

    @Synchronized
    fun clear(activity: Activity) {
        dir(activity).deleteRecursively()
    }

    @Synchronized
    fun remove(activity: Activity, ids: Set<String>) {
        val raw = readRaw(activity)
        val kept = JSONArray()
        for (i in 0 until raw.length()) {
            val item = raw.getJSONObject(i)
            if (item.optString("id") !in ids) {
                kept.put(item)
            } else if (item.has("file")) {
                File(dir(activity), item.getString("file")).delete()
            }
        }
        write(activity, kept)
    }

    private fun readRaw(activity: Activity): JSONArray {
        val f = manifestFile(activity)
        if (!f.exists()) return JSONArray()
        return try {
            JSONObject(f.readText()).optJSONArray("items") ?: JSONArray()
        } catch (_: Throwable) {
            JSONArray()
        }
    }

    private fun write(activity: Activity, items: JSONArray) {
        dir(activity).mkdirs()
        manifestFile(activity).writeText(JSONObject().put("items", items).toString())
    }
}
