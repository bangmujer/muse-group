package com.bangmujer.musegroup

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.provider.OpenableColumns
import android.util.Base64
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.coroutines.resume

/**
 * Muse Group Android — paritas penuh iOS: 6 tab, relay v2,
 * parkir side chat, kartu izin, katalog plugin, Markdown,
 * estimasi token, job+foto agent, peserta diskusi,
 * autocomplete @mention, hapus pilih-banyak, reaksi,
 * balas kutip, keputusan jadi tugas, lampiran, notifikasi,
 * @Gemini/@Doubao/@DeepSeek/@Kimi/@Qwen/@Copilot/
 * @Grok/@Mistral/@OpenAI (API), sakelar hidup/mati
 * agent, dokumen
 * skill.md/task.md/agents.md per agent.
 * Padanan audio senyap iOS: foreground service saat relay.
 */
data class Actor(
    val id: String, val name: String, val role: String,
    val kind: String, val accountId: String,
    val persona: String = "", var job: String = "",
    var parkedUrl: String? = null, var photoUri: String? = null,
    var health: String = "",
    // Sakelar hidup/mati agent; data lama tanpa field = true.
    var enabled: Boolean = true,
    // Dokumen Markdown per agent, disisipkan ke prompt relay.
    var skillMD: String? = null, var taskMD: String? = null,
    var agentsMD: String? = null,
    // Layanan aktor: "muse" (bawaan/null), webview
    // gemini/doubao/deepseek/kimi/qwen/copilot/grok/
    // mistral, atau "openai" (API chat/completions).
    var service: String? = null,
    var lastUrl: String? = null,
    // Aktor format OpenAI: base URL, API key, model.
    // Tersimpan hanya di perangkat ini (SharedPreferences).
    var apiBase: String? = null, var apiKey: String? = null,
    var apiModel: String? = null,
)
data class GroupMessage(
    val from: String, val text: String, val at: Long = System.currentTimeMillis(),
    val attachmentName: String? = null, val attachmentUri: String? = null,
    val permissionId: String? = null,
    var reactions: MutableList<String> = mutableListOf(),
)
data class Topic(
    val id: String, val title: String,
    val messages: MutableList<GroupMessage> = mutableListOf(),
    var participantIds: List<String> = emptyList(),
)
data class TaskItem(val title: String, val assignee: String,
                    var done: Boolean = false)
data class Permit(val id: String, val actorId: String,
                  val actorName: String, val what: String,
                  val topicId: String?, var decision: String? = null)
data class Grant(val actorId: String, val actorName: String,
                 val what: String)
data class Attachment(val name: String, val mime: String,
                      val b64: String, val uri: String?)

class RelayService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int,
                                startId: Int): Int {
        val channelId = "muse-group-relay"
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(
            channelId, "Muse Group", NotificationManager.IMPORTANCE_LOW))
        val notification: Notification =
            NotificationCompat.Builder(this, channelId)
                .setContentTitle("Muse Group")
                .setContentText("Relay agent berjalan…")
                .setSmallIcon(android.R.drawable.stat_notify_chat)
                .build()
        startForeground(7, notification)
        return START_STICKY
    }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 33) {
            requestPermissions(
                arrayOf("android.permission.POST_NOTIFICATIONS"), 1)
        }
        setContent { MaterialTheme { MuseGroupApp() } }
    }
}

@SuppressLint("SetJavaScriptEnabled")
fun makeWebView(context: Context, profile: String,
                url: String): WebView {
    val view = WebView(context)
    runCatching {
        val storeClass = Class.forName("androidx.webkit.ProfileStore")
        val store = storeClass.getMethod("getInstance").invoke(null)
        storeClass.getMethod("getOrCreateProfile", String::class.java)
            .invoke(store, profile)
        val compat = Class.forName("androidx.webkit.WebViewCompat")
        compat.getMethod("setProfile", WebView::class.java,
            String::class.java).invoke(null, view, profile)
    }
    view.settings.javaScriptEnabled = true
    view.settings.domStorageEnabled = true
    CookieManager.getInstance().setAcceptCookie(true)
    view.webViewClient = WebViewClient()
    view.loadUrl(url)
    return view
}

/** Host webview tiap layanan (persis iOS). "openai" tidak
 * punya webview: aktornya lewat API, bukan jendela. */
val SERVICE_HOSTS = mapOf(
    "gemini" to "gemini.google.com",
    "doubao" to "www.doubao.com",
    "deepseek" to "chat.deepseek.com",
    "kimi" to "www.kimi.com",
    "qwen" to "chat.qwen.ai",
    "copilot" to "copilot.microsoft.com",
    "grok" to "grok.com",
    "mistral" to "chat.mistral.ai",
)

/** Layanan aktor mengikuti akunnya: agent di bawah akun
 * @Gemini membuka gemini.google.com, bukan Muse. */
fun serviceOf(actor: Actor, actors: List<Actor>): String {
    val account = actors.firstOrNull { it.id == actor.accountId }
        ?: actor
    return account.service ?: "muse"
}
fun serviceHost(actor: Actor, actors: List<Actor>): String =
    SERVICE_HOSTS[serviceOf(actor, actors)] ?: "muse.ai"
fun serviceHome(actor: Actor, actors: List<Actor>): String =
    "https://" + serviceHost(actor, actors) + "/"

/** parkedUrl/lastUrl hanya diterima bila host-nya sesuai
 * layanan aktor; URL layanan lain diabaikan. */
fun validServiceUrl(url: String?, host: String): String? =
    url?.takeIf { Uri.parse(it).host == host }

/** Dokumen skill/task/agents agent untuk prompt relay,
 * format persis iOS; kosong semua = string kosong. */
fun docsText(actor: Actor): String {
    var out = ""
    actor.skillMD?.takeIf { it.isNotEmpty() }?.let {
        out += "SKILL.md kamu (ikuti persis):\n" + it + "\n"
    }
    actor.taskMD?.takeIf { it.isNotEmpty() }?.let {
        out += "TASK.md kamu (tugas berjalan):\n" + it + "\n"
    }
    actor.agentsMD?.takeIf { it.isNotEmpty() }?.let {
        out += "AGENTS.md kamu (aturan kerja):\n" + it + "\n"
    }
    if (out.isNotEmpty()) out +=
        "Kerjakan sesuai dokumen di atas; " +
        "jangan bertanya ulang hal yang sudah " +
        "tertulis di sana.\n"
    return out
}

/** evaluateJavascript mengembalikan JSON-encoded string. */
suspend fun WebView.js(script: String): String =
    suspendCancellableCoroutine { cont ->
        evaluateJavascript(script) { value ->
            val decoded = runCatching {
                JSONObject("{\"v\":$value}").optString("v")
            }.getOrDefault(value?.trim('"') ?: "")
            cont.resume(decoded)
        }
    }

fun tokens(text: String): Int =
    maxOf(1, Math.round(text.length / 4.0).toInt())

fun stamp(at: Long): String = SimpleDateFormat(
    "EEEE, d MMM yyyy · HH.mm", Locale("id", "ID")).format(Date(at))

fun notifyReply(context: Context, name: String, text: String) {
    runCatching {
        val manager = context.getSystemService(
            NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(
            "muse-group", "Muse Group",
            NotificationManager.IMPORTANCE_DEFAULT))
        manager.notify((System.currentTimeMillis() % 100000).toInt(),
            NotificationCompat.Builder(context, "muse-group")
                .setContentTitle("Muse Group · @$name")
                .setContentText(text.take(160))
                .setSmallIcon(android.R.drawable.stat_notify_chat)
                .setAutoCancel(true).build())
    }
}


@Composable
fun MuseGroupApp() {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("muse-group", 0) }
    var actors by remember { mutableStateOf(loadActors(prefs)) }
    var messages by remember { mutableStateOf(loadMessages(prefs)) }
    var topics by remember { mutableStateOf(loadTopics(prefs)) }
    var tasks by remember { mutableStateOf(loadTasks(prefs)) }
    var permits by remember { mutableStateOf(loadPermits(prefs)) }
    var grants by remember { mutableStateOf(loadGrants(prefs)) }
    var notes by remember {
        mutableStateOf(prefs.getString("notes", null)
            ?: "Aturan grup:\n- @nama/@all membangunkan agent.\n")
    }
    var tab by remember { mutableStateOf("Chat") }
    var topicId by remember { mutableStateOf<String?>(null) }
    var composer by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<Actor?>(null) }
    var addKind by remember { mutableStateOf<String?>(null) }
    var addAccountId by remember { mutableStateOf<String?>(null) }
    var pendingAttach by remember { mutableStateOf<Attachment?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var selectedIdx by remember { mutableStateOf(setOf<Int>()) }
    val webViews = remember { mutableMapOf<String, WebView>() }
    val scope = rememberCoroutineScope()

    fun webView(actor: Actor): WebView = webViews.getOrPut(actor.id) {
        val host = serviceHost(actor, actors)
        val start = validServiceUrl(actor.parkedUrl, host)
            ?: validServiceUrl(actor.lastUrl, host)
            ?: serviceHome(actor, actors)
        // Profil terpisah per akun, termasuk @Gemini.
        makeWebView(context, "mg-" + actor.accountId, start)
    }
    fun save() {
        prefs.edit()
            .putString("actors", JSONArray().apply {
                actors.forEach { a -> put(JSONObject()
                    .put("id", a.id).put("name", a.name)
                    .put("role", a.role).put("kind", a.kind)
                    .put("accountId", a.accountId)
                    .put("persona", a.persona).put("job", a.job)
                    .put("parkedUrl", a.parkedUrl ?: JSONObject.NULL)
                    .put("photoUri", a.photoUri ?: JSONObject.NULL)
                    .put("enabled", a.enabled)
                    .put("skillMD", a.skillMD ?: JSONObject.NULL)
                    .put("taskMD", a.taskMD ?: JSONObject.NULL)
                    .put("agentsMD", a.agentsMD ?: JSONObject.NULL)
                    .put("service", a.service ?: JSONObject.NULL)
                    .put("lastUrl", a.lastUrl ?: JSONObject.NULL)
                    .put("apiBase", a.apiBase ?: JSONObject.NULL)
                    .put("apiKey", a.apiKey ?: JSONObject.NULL)
                    .put("apiModel", a.apiModel ?: JSONObject.NULL)) }
            }.toString())
            .putString("messages", messagesJson(messages.takeLast(500)))
            .putString("topics", JSONArray().apply {
                topics.forEach { t -> put(JSONObject()
                    .put("id", t.id).put("title", t.title)
                    .put("participantIds", JSONArray(t.participantIds))
                    .put("messages", JSONArray(messagesJson(t.messages)))) }
            }.toString())
            .putString("tasks", JSONArray().apply {
                tasks.forEach { t -> put(JSONObject()
                    .put("title", t.title).put("assignee", t.assignee)
                    .put("done", t.done)) }
            }.toString())
            .putString("permits", JSONArray().apply {
                permits.forEach { p -> put(JSONObject()
                    .put("id", p.id).put("actorId", p.actorId)
                    .put("actorName", p.actorName).put("what", p.what)
                    .put("topicId", p.topicId ?: JSONObject.NULL)
                    .put("decision", p.decision ?: JSONObject.NULL)) }
            }.toString())
            .putString("grants", JSONArray().apply {
                grants.forEach { g -> put(JSONObject()
                    .put("actorId", g.actorId)
                    .put("actorName", g.actorName).put("what", g.what)) }
            }.toString())
            .putString("notes", notes).apply()
    }
    fun currentTopic(): Topic? = topics.firstOrNull { it.id == topicId }
    fun currentMessages(): List<GroupMessage> =
        currentTopic()?.messages ?: messages
    fun append(message: GroupMessage) {
        val topic = currentTopic()
        if (topic != null) {
            topic.messages.add(message)
            topics = topics.toList()
        } else messages = messages + message
        save()
    }
    fun mentions(text: String, name: String): Boolean =
        Regex("@" + Regex.escape(name.lowercase()) +
    fun dedupeReply(text: String): String {
        fun norm(s: String): String = s
            .replace('“', '"').replace('”', '"')
            .replace('‘', '\'').replace('’', '\'')
            .split(Regex("\\s+"))
            .filter { it.isNotEmpty() }
            .joinToString(" ").lowercase()
        val rawParts = text.split("\n\n")
            .map { it.trim() }
            .filter { it.isNotEmpty() }
        // Buang gema prompt relay (kasus Grok), persis iOS.
        val markers = listOf("job kamu:", "aturan kerja:",
            "aturan izin berbagi:", "jawab hanya sebagai ",
            "[muse group — dari", "[muse group - dari",
            "balas di grup; sebut @nama")
        val parts = rawParts.filterIndexed { idx, part ->
            val n = norm(part)
            when {
                n == "anda" || n == "you" ->
                    !(rawParts.getOrNull(idx + 1)
                        ?.let { norm(it) }
                        ?.startsWith("kamu adalah ") == true)
                n.startsWith("kamu adalah ") &&
                    n.contains("di grup muse group") -> false
                else -> markers.none { n.startsWith(it) }
            }
        }.toMutableList()
        while (parts.size >= 2) {
            val norms = parts.map { norm(it) }
            var bestLen = 0
            var bestGap = Int.MAX_VALUE
            var bestSecond = -1
            for (first in parts.indices) {
                for (len in 1..(parts.size - first)) {
                    val block = norms.subList(
                        first, first + len)
                    // Paragraf tunggal pendek persis
                    // berurutan (pembuka @Akademik dobel)
                    // juga diruntuhkan; berjeda wajib >=40.
                    if (len > 1 &&
                        block.sumOf { it.length } < 40) {
                        continue
                    }
                    val lo = first + len
                    val hi = minOf(parts.size - len,
                                   lo + 3)
                    if (hi < lo) continue
                    for (second in lo..hi) {
                        if (norms.subList(second,
                                second + len) != block ||
                            (len == 1 && second != lo &&
                             block[0].length < 40)) {
                            continue
                        }
                        val gap = second - lo
                        if (len > bestLen ||
                            (len == bestLen &&
                             gap < bestGap)) {
                            bestLen = len
                            bestGap = gap
                            bestSecond = second
                        }
                    }
                }
            }
            if (bestSecond < 0) break
            repeat(bestLen) { parts.removeAt(bestSecond) }
        }
        return parts.joinToString("\n\n")
    }
    fun targets(text: String): List<Actor> {
        val topic = currentTopic()
        // Agent mati tidak dibangunkan @all/@semua/@nama,
        // termasuk sebagai peserta diskusi (persis iOS).
        val alive = actors.filter { it.enabled }
        val pool = if (topic != null && topic.participantIds.isNotEmpty())
            alive.filter { it.id in topic.participantIds } else alive
        val lower = " " + text.lowercase() + " "
        if (mentions(lower, "all") ||
            mentions(lower, "semua")) {
            val withAgents = pool.filter { it.kind == "agent" }
                .map { it.accountId }.toSet()
            return pool.filter {
                it.kind == "agent" || it.accountId !in withAgents }
        }
        val hit = pool.filter { mentions(lower, it.name) }
        return hit.ifEmpty { targets("@all") }
    }
    suspend fun rows(view: WebView): List<String> {
        val raw = view.js(
            "JSON.stringify(window.__mgRows ? window.__mgRows() : [])")
        return runCatching {
            val array = JSONArray(raw)
            List(array.length()) { array.optString(it) }
        }.getOrDefault(emptyList())
    }
    /** Baris baru beda
     * multiset terhadap snapshot sebelum kirim; semua
     * paragraf respons baru yang berurutan digabung
     * (Gemini dll memecah balasan per paragraf) — persis
     * newReply iOS. Baris status ("Memeriksa percakapan…"
     * dll) sudah disaring di __mgRows. */
    fun newReply(before: List<String>,
                 after: List<String>): String? {
        val pool = before.toMutableList()
        val fresh = mutableListOf<String>()
        for (row in after) {
            if (!pool.remove(row)) fresh.add(row)
        }
        val probe = "[Muse Group"
        val sentIdx = fresh.indexOfFirst { probe in it }
        if (sentIdx < 0) {
            // Cadangan: baris baru terakhir yang bukan
            // potongan pesan terkirim. Tetap deduplikasi:
            // satu baris panen bisa memuat blok dobel.
            return fresh.lastOrNull {
                it.length > 1 && probe !in it }
                ?.let { dedupeReply(it) }
        }
        val candidates = fresh.drop(sentIdx + 1).filter {
            it.length > 1 && probe !in it }
        return candidates.takeIf { it.isNotEmpty() }
            ?.joinToString("\n\n")?.let { dedupeReply(it) }
    }

    /** DOM sebagian layanan memuat balasan yang sama dua
     * kali (node bersarang sama panjang lolos saring
     * superset __mgRows). Polanya tidak selalu paruh ==
     * paruh: bisa ada baris pembuka/status di antara dua
     * salinan, atau pembuka ikut dobel sebelum isi dobel
     * (kasus @Akademik). Runtuhkan salinan kedua dari
     * blok paragraf ternormalisasi yang sama dan
     * berdekatan (jeda maks 3 paragraf); pengulangan jauh
     * dan paragraf pendek yang sah tidak disentuh —
     * persis dedupeReply iOS. */

    /** Aktor format OpenAI: POST {base}/chat/completions
     * dengan Bearer API key aktor ini. Error hanya menyebut
     * status/penyebab umum — API key dan isi respons error
     * tidak pernah masuk chat/log. */
    suspend fun openAIReply(actor: Actor,
                            text: String): String =
        withContext(Dispatchers.IO) {
            val key = actor.apiKey?.trim().orEmpty()
            if (key.isEmpty()) throw Exception(
                "API key belum diisi di menu Kru")
            val base = (actor.apiBase
                ?: "https://api.openai.com/v1")
                .trim().trimEnd('/')
            if (!base.startsWith("https://")) throw Exception(
                "base URL API harus https:// (atur di Kru)")
            val body = JSONObject()
                .put("model", actor.apiModel?.trim()
                    .takeUnless { it.isNullOrEmpty() }
                    ?: "gpt-4o-mini")
                .put("messages", JSONArray().put(JSONObject()
                    .put("role", "user").put("content", text)))
                .toString()
            val conn = URL("$base/chat/completions")
                .openConnection() as HttpURLConnection
            try {
                conn.requestMethod = "POST"
                conn.connectTimeout = 30_000
                conn.readTimeout = 120_000
                conn.setRequestProperty(
                    "Authorization", "Bearer $key")
                conn.setRequestProperty(
                    "Content-Type", "application/json")
                conn.doOutput = true
                conn.outputStream.use {
                    it.write(body.toByteArray(Charsets.UTF_8)) }
                val code = conn.responseCode
                if (code !in 200..299) throw Exception(
                    "API menjawab HTTP $code " +
                    "(cek base URL/model/API key di Kru)")
                val raw = conn.inputStream.bufferedReader()
                    .use { it.readText() }
                val message = JSONObject(raw)
                    .optJSONArray("choices")?.optJSONObject(0)
                    ?.optJSONObject("message")
                    ?: throw Exception("API tidak menjawab")
                val content = message.opt("content")
                val reply = when (content) {
                    is String -> content
                    is JSONArray -> (0 until content.length())
                        .mapNotNull { i ->
                            content.optJSONObject(i)
                                ?.optString("text")
                                ?.ifEmpty { null } }
                        .joinToString("\n")
                    else -> ""
                }
                if (reply.isEmpty()) throw Exception(
                    "API tidak menjawab")
                reply
            } catch (e: Exception) {
                // Jangan teruskan pesan mentah koneksi yang
                // bisa memuat URL/key; cukup penyebab umum.
                if (e.message?.startsWith("API") == true ||
                        e.message?.startsWith("base URL") == true)
                    throw e
                throw Exception("API tidak menjawab " +
                    "(jaringan/timeout)")
            } finally {
                conn.disconnect()
            }
        }

    suspend fun relaySend(actor: Actor, text: String,
                          attach: Attachment?): String {
        // Aktor format OpenAI: POST chat/completions,
        // tanpa webview/parkir (persis iOS).
        if (serviceOf(actor, actors) == "openai") {
            if (attach != null) throw Exception(
                "lampiran belum didukung aktor API OpenAI")
            // Agent di bawah akun OpenAI memakai API
            // key/base/model akunnya.
            val account = actors.firstOrNull {
                it.id == actor.accountId } ?: actor
            return openAIReply(account, text)
        }
        val parked = validServiceUrl(actor.parkedUrl,
            serviceHost(actor, actors))
            ?: throw Exception("belum diparkir di side chat")
        val path = Uri.parse(parked).path ?: "/"
        if (path == "/" || path.isEmpty())
            throw Exception("belum diparkir di side chat")
        val view = webView(actor)
        if (view.url != parked) {
            view.loadUrl(parked); delay(2500)
        }
        view.js(RELAY_JS); delay(500)
        val before = rows(view)
        var diag = ""
        var filled = false
        for (attempt in 0 until 4) {
            if (attempt == 1) {
                view.loadUrl(parked); delay(3500)
                view.js(RELAY_JS); delay(800)
            }
            diag = view.js(
                "window.__mgFill ? window.__mgFill(" +
                    JSONObject.quote(text) +
                    ").then(r => window.__mgDiag = r) : ''")
            for (i in 0 until 20) {
                delay(500)
                diag = view.js("window.__mgDiag || ''")
                if (diag.isNotEmpty()) break
            }
            view.js("window.__mgDiag = ''")
            if ("\"ok\":true" in diag) { filled = true; break }
        }
        if (!filled) throw Exception(
            "isi kolom tidak terverifikasi $diag")
        if (attach != null) {
            view.js("window.__mgAttach ? window.__mgAttach(" +
                JSONObject.quote(attach.name) + "," +
                JSONObject.quote(attach.mime) + "," +
                JSONObject.quote(attach.b64) +
                ").then(r => window.__mgDiag = r) : ''")
            var attached = ""
            for (i in 0 until 20) {
                delay(500)
                attached = view.js("window.__mgDiag || ''")
                if (attached.isNotEmpty()) break
            }
            view.js("window.__mgDiag = ''")
            if (attached != "attached") throw Exception(
                "lampiran gagal ditempel ($attached)")
            delay(1500)
        }
        for (mode in listOf("__mgClickSend", "__mgEnter",
                            "__mgClickSend")) {
            view.js("window.$mode && window.$mode()")
            delay(1200)
            val value = view.js(
                "window.__mgInputValue ? window.__mgInputValue() : ''")
            if ("[Muse Group" !in value) break
        }
        var last = ""
        var stable = 0
        for (i in 0 until 90) {
            delay(2000)
            val candidate = newReply(before, rows(view))
                ?: continue
            // Selama tombol stop/generating masih aktif,
            // balasan belum final walau teks jeda lebih
            // lama dari ambang stabil (persis iOS).
            val busyNow = view.js(
                "String(window.__mgBusy ? " +
                "window.__mgBusy() : false)") == "true"
            if (busyNow) { stable = 0; last = candidate; continue }
            if (candidate == last) {
                if (++stable >= 2) return last
            } else { stable = 0; last = candidate }
        }
        if (last.isEmpty()) throw Exception("balasan tidak terpanen")
        return last + "\n\n[balasan mungkin terpotong: " +
            "timeout panen, cek jendela aktor]"
    }
    // @nama hanya bila batas kata (persis iOS).
            "(?![a-z0-9])").containsMatchIn(text.lowercase())

    suspend fun deliver(actor: Actor, from: String, text: String,
                        hop: Int, attach: Attachment?,
                        visited: Set<String> = emptySet()) {
        status = "Mengantar ke ${actor.name}…"
        val roster = actors.filter { it.id != actor.id }
            .joinToString(", ") { "@${it.name} (${it.role})" }
        val mine = grants.filter { it.actorId == actor.id }
        val persona = "Kamu adalah " +
            (if (actor.kind == "agent") "agent " else "") +
            "\"${actor.name}\" (${actor.role}) di grup Muse Group.\n" +
            "JOB KAMU: ${actor.job.ifEmpty { actor.persona.ifEmpty { actor.role } }}\n" +
            "ATURAN KERJA: Kerjakan HANYA sesuai job kamu. " +
            "Di luar job atau belum bisa, jelaskan kendala lalu " +
            "minta bantuan @nama agent tepat. Anggota lain: $roster.\n" +
            "ATURAN IZIN BERBAGI: sebelum membagikan memory/file/" +
            "info pribadi pemilik akunmu, tulis [IZIN: <apa>] " +
            "lalu berhenti menunggu keputusan." +
            (if (mine.isEmpty()) "" else
                " Pemilik sudah mengizinkan SELAMANYA: " +
                    mine.joinToString("; ") { it.what }) +
            "\n" + docsText(actor) +
            "Jawab HANYA sebagai ${actor.name}.\n"
        val topic = currentTopic()
        val relay = persona +
            (if (topic != null) "[Diskusi: ${topic.title}]\n" else "") +
            "[Muse Group — dari $from] $text\n" +
            "Balas di grup; sebut @nama bila perlu."
        // Dedupe lapis kedua di titik deliver: berlaku
        // untuk semua aktor (agent Muse, layanan webview,
        // API) sebelum balon grup + teruskan router,
        // bukan hanya panen webview.
        val reply = dedupeReply(
            runCatching { relaySend(actor, relay, attach) }
            .getOrElse { error ->
                append(GroupMessage(actor.name,
                    "⚠️ Tidak ada balasan (${error.message}). " +
                    "Buka tab Kru → @${actor.name}, pastikan login " +
                    "dan parkir side chat, lalu kirim lagi."))
                return
            })
        if (reply.isEmpty()) return
        append(GroupMessage(actor.name, reply))
        notifyReply(context, actor.name, reply)
        val ask = Regex("""\[IZIN:\s*([^\]]+)\]""").find(reply)
        if (ask != null) {
            val request = Permit(
                System.currentTimeMillis().toString() + actor.id,
                actor.id, actor.name, ask.groupValues[1].trim(),
                topicId)
            permits = permits + request
            append(GroupMessage(actor.name,
                "Minta izin membagikan ke grup: ${request.what}",
                permissionId = request.id))
            save(); return
        }
        val okWords = setOf("siap", "oke", "ok", "hadir", "aman",
            "masuk", "diterima", "baik", "beres", "noted",
            "mantap", "iya", "ya")
        val words = reply.lowercase()
            .replace(Regex("@\\S+"), " ")
            .split(Regex("[^\\p{L}]+")).filter { it.isNotEmpty() }
        if (hop >= 6 || (words.size in 1..4 &&
                words.all { it in okWords })) return
        val chain = visited + actor.id
        actors.filter {
            it.id != actor.id && it.enabled &&
            it.id !in chain && mentions(reply, it.name)
        }.forEach { target ->
            delay(1500)
            deliver(target, actor.name, reply, hop + 1,
                null, chain)
        }
    }
    fun sendText(text: String, attach: Attachment?) {
        if (busy || (text.isEmpty() && attach == null)) return
        busy = true
        runCatching {
            context.startForegroundService(
                Intent(context, RelayService::class.java))
        }
        val shown = text.ifEmpty {
            "[Lampiran: ${attach?.name ?: "file"}]" }
        append(GroupMessage("Boss", shown,
            attachmentName = attach?.name,
            attachmentUri = attach?.uri))
        scope.launch {
            val lanes = targets(shown).groupBy { it.accountId }
            coroutineScope {
                lanes.values.forEach { lane ->
                    launch {
                        lane.forEach {
                            deliver(it, "Boss", shown, 0, attach)
                        }
                    }
                }
            }
            status = "Selesai."
            busy = false
            runCatching {
                context.stopService(
                    Intent(context, RelayService::class.java))
            }
        }
    }


    val attachLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri != null) {
            val name = queryName(context, uri)
            val mime = context.contentResolver.getType(uri)
                ?: "application/octet-stream"
            val bytes = runCatching {
                context.contentResolver.openInputStream(uri)
                    ?.readBytes()
            }.getOrNull()
            if (bytes != null) pendingAttach = Attachment(
                name, mime,
                Base64.encodeToString(bytes, Base64.NO_WRAP),
                uri.toString())
        }
    }
    var photoActor by remember { mutableStateOf<Actor?>(null) }
    val photoLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent()) { uri: Uri? ->
        val actor = photoActor
        if (uri != null && actor != null) {
            actor.photoUri = uri.toString()
            actors = actors.toList(); save()
        }
        photoActor = null
    }

    Scaffold(bottomBar = {
        NavigationBar {
            listOf("Chat", "Diskusi", "Tugas", "Kru",
                   "Plugin", "Catatan").forEach { name ->
                NavigationBarItem(
                    selected = tab == name,
                    onClick = {
                        tab = name
                        if (name != "Diskusi") topicId = null
                    },
                    icon = { Text(name.take(1)) },
                    label = { Text(name) })
            }
        }
    }) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically) {
                Text("Muse Group",
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold)
                if (status.isNotEmpty()) Text(status,
                    style = MaterialTheme.typography.bodySmall)
            }
            when {
                tab == "Chat" || (tab == "Diskusi" &&
                        topicId != null) -> {
                    val list = currentMessages()
                    val topic = currentTopic()
                    if (topic != null) {
                        Row(Modifier.padding(horizontal = 12.dp),
                            verticalAlignment =
                                Alignment.CenterVertically) {
                            TextButton(onClick = { topicId = null }) {
                                Text("← Diskusi") }
                            Column(Modifier.weight(1f)) {
                                Text(topic.title,
                                    fontWeight = FontWeight.Bold)
                                Text("Peserta: " +
                                    if (topic.participantIds.isEmpty())
                                        "semua agent"
                                    else actors.filter {
                                        it.id in topic.participantIds
                                    }.joinToString(" · ") {
                                        "@" + it.name },
                                    style = MaterialTheme
                                        .typography.bodySmall)
                            }
                        }
                        ParticipantChips(actors,
                            topic.participantIds.toSet()) { ids ->
                            topic.participantIds = ids.toList()
                            topics = topics.toList(); save()
                        }
                    }
                    Row(Modifier.padding(horizontal = 12.dp),
                        verticalAlignment =
                            Alignment.CenterVertically) {
                        Text("Total ≈" + list.sumOf {
                            tokens(it.text) } +
                            " token (estimasi)",
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.weight(1f))
                        TextButton(onClick = {
                            selecting = !selecting
                            selectedIdx = emptySet()
                        }) { Text(if (selecting) "Selesai"
                                  else "Pilih pesan") }
                        if (selecting) {
                            TextButton(onClick = {
                                selectedIdx = list.indices.toSet()
                            }) { Text("Pilih semua") }
                            TextButton(onClick = {
                                val keep = list.filterIndexed {
                                    i, _ -> i !in selectedIdx }
                                if (topic != null)
                                    topic.messages.apply {
                                        clear(); addAll(keep) }
                                else messages = keep
                                topics = topics.toList()
                                selecting = false
                                selectedIdx = emptySet(); save()
                            }) { Text("Hapus (${selectedIdx.size})") }
                        }
                    }
                    LazyColumn(
                        Modifier.weight(1f).padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(10.dp)) {
                        itemsIndexed(list) { index, message ->
                            MessageCard(
                                message = message,
                                actor = actors.firstOrNull {
                                    it.name == message.from },
                                permit = permits.firstOrNull {
                                    it.id == message.permissionId },
                                selecting = selecting,
                                checked = index in selectedIdx,
                                onCheck = { checked ->
                                    selectedIdx = if (checked)
                                        selectedIdx + index
                                    else selectedIdx - index
                                },
                                onReact = { emoji ->
                                    if (emoji in message.reactions)
                                        message.reactions.remove(emoji)
                                    else message.reactions.add(emoji)
                                    messages = messages.toList()
                                    topics = topics.toList(); save()
                                },
                                onQuote = {
                                    composer = "> ${message.from}: " +
                                        message.text.take(80) + "\n"
                                },
                                onDecision = {
                                    message.text.lines()
                                        .map { it.trim() }
                                        .filter {
                                            it.isNotEmpty() &&
                                            !it.startsWith("#") }
                                        .take(10).forEach { line ->
                                            val asg = actors
                                                .firstOrNull {
                                                    "@" + it.name
                                                        .lowercase() in
                                                        line.lowercase()
                                                }?.name ?: ""
                                            tasks = listOf(TaskItem(
                                                line.take(140),
                                                asg)) + tasks
                                        }
                                    save()
                                    status =
                                        "Keputusan dijadikan tugas."
                                },
                                onPermit = { decision ->
                                    val request = permits
                                        .firstOrNull {
                                            it.id ==
                                                message.permissionId }
                                    if (request != null &&
                                            request.decision == null) {
                                        request.decision = decision
                                        if (decision == "selamanya")
                                            grants = grants + Grant(
                                                request.actorId,
                                                request.actorName,
                                                request.what)
                                        permits = permits.toList()
                                        save()
                                        val label = when (decision) {
                                            "sekali" ->
                                                "DIIZINKAN SEKALI"
                                            "selamanya" ->
                                                "DIIZINKAN SELAMANYA"
                                            else -> "DITOLAK"
                                        }
                                        val keepTopic = topicId
                                        topicId = request.topicId
                                        sendText(
                                            "@${request.actorName} " +
                                            "[Keputusan izin: $label] " +
                                            "untuk membagikan: " +
                                            "${request.what}. " +
                                            if (decision == "tolak")
                                                "Jangan bagikan."
                                            else
                                                "Silakan bagikan sekarang.",
                                            null)
                                        topicId = keepTopic
                                    }
                                },
                            )
                        }
                    }
                    MentionBar(composer, actors, currentTopic()) {
                        composer = it
                    }
                    pendingAttach?.let { attach ->
                        Row(Modifier.padding(horizontal = 12.dp),
                            verticalAlignment =
                                Alignment.CenterVertically) {
                            Text("📎 ${attach.name}",
                                Modifier.weight(1f))
                            TextButton(onClick = {
                                pendingAttach = null
                            }) { Text("Batal") }
                        }
                    }
                    Row(Modifier.padding(12.dp),
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically) {
                        OutlinedButton(onClick = {
                            attachLauncher.launch("*" + "/" + "*")
                        }) { Text("+") }
                        OutlinedTextField(
                            value = composer,
                            onValueChange = { composer = it },
                            placeholder = {
                                Text("Pesan… @agent, @akun, @all")
                            },
                            modifier = Modifier.weight(1f))
                        Button(enabled = !busy, onClick = {
                            val text = composer.trim()
                            val attach = pendingAttach
                            composer = ""; pendingAttach = null
                            sendText(text, attach)
                        }) { Text("Kirim") }
                    }
                }
                tab == "Diskusi" -> {
                    var newTitle by remember { mutableStateOf("") }
                    var newParts by remember {
                        mutableStateOf(setOf<String>()) }
                    LazyColumn(
                        Modifier.weight(1f).padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(8.dp)) {
                        items(topics) { topic ->
                            Card(onClick = { topicId = topic.id }) {
                                Column(Modifier.padding(12.dp)) {
                                    Text(topic.title,
                                        fontWeight = FontWeight.Bold)
                                    Text("${topic.messages.size} pesan · " +
                                        if (topic.participantIds
                                                .isEmpty())
                                            "semua peserta"
                                        else "${topic.participantIds.size} peserta",
                                        style = MaterialTheme
                                            .typography.bodySmall)
                                    topic.messages.lastOrNull()?.let {
                                        Text("${it.from}: " +
                                            it.text.take(120),
                                            style = MaterialTheme
                                                .typography.bodySmall)
                                    }
                                    TextButton(onClick = {
                                        topics = topics - topic
                                        save()
                                    }) { Text("Hapus topik") }
                                }
                            }
                        }
                    }
                    Text("Peserta forum (kosong = semua):",
                        Modifier.padding(horizontal = 12.dp),
                        style = MaterialTheme.typography.bodySmall)
                    ParticipantChips(actors, newParts) {
                        newParts = it }
                    Row(Modifier.padding(12.dp),
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(newTitle,
                            { newTitle = it },
                            label = { Text("Topik baru…") },
                            modifier = Modifier.weight(1f))
                        Button(enabled = newTitle.isNotBlank(),
                            onClick = {
                                topics = listOf(Topic(
                                    System.currentTimeMillis()
                                        .toString(),
                                    newTitle.trim(),
                                    participantIds =
                                        newParts.toList())) + topics
                                newTitle = ""; newParts = emptySet()
                                save()
                            }) { Text("+ Topik") }
                    }
                }
                tab == "Tugas" -> {
                    var newTask by remember { mutableStateOf("") }
                    var assignee by remember { mutableStateOf("") }
                    LazyColumn(
                        Modifier.weight(1f).padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(8.dp)) {
                        val groups = tasks.groupBy { it.assignee }
                        groups.forEach { (name, items) ->
                            item {
                                Text(if (name.isEmpty())
                                    "Belum ditugaskan"
                                    else "Tugas @$name",
                                    fontWeight = FontWeight.Bold)
                            }
                            items(items) { task ->
                                Card {
                                    Row(Modifier.padding(8.dp),
                                        verticalAlignment =
                                            Alignment.CenterVertically) {
                                        Checkbox(task.done, {
                                            task.done = it
                                            tasks = tasks.toList()
                                            save()
                                        })
                                        Text(task.title,
                                            Modifier.weight(1f))
                                        if (task.assignee.isNotEmpty() &&
                                                !task.done)
                                            TextButton(onClick = {
                                                tab = "Chat"
                                                sendText(
                                                    "@${task.assignee} " +
                                                    "Tugas untukmu: " +
                                                    "${task.title}. " +
                                                    "Kerjakan sesuai job " +
                                                    "kamu; kalau butuh " +
                                                    "bantuan sebut @nama.",
                                                    null)
                                            }) { Text("Kirim") }
                                        TextButton(onClick = {
                                            tasks = tasks - task; save()
                                        }) { Text("Hapus") }
                                    }
                                }
                            }
                        }
                    }
                    Row(Modifier.padding(12.dp),
                        horizontalArrangement =
                            Arrangement.spacedBy(8.dp),
                        verticalAlignment =
                            Alignment.CenterVertically) {
                        OutlinedTextField(newTask, { newTask = it },
                            label = { Text("Tugas baru…") },
                            modifier = Modifier.weight(1f))
                        Column {
                            actors.forEach { actor ->
                                TextButton(onClick = {
                                    assignee = actor.name
                                }) {
                                    Text((if (assignee == actor.name)
                                        "✓ " else "") +
                                        "@" + actor.name)
                                }
                            }
                        }
                        Button(enabled = newTask.isNotBlank(),
                            onClick = {
                                tasks = listOf(TaskItem(
                                    newTask.trim(), assignee)) + tasks
                                newTask = ""; save()
                            }) { Text("Tambah") }
                    }
                }
                tab == "Kru" -> {
                    LazyColumn(
                        Modifier.weight(1f).padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(10.dp)) {
                        items(actors.filter {
                            it.kind == "account" }) { account ->
                            val agents = actors.filter {
                                it.kind == "agent" &&
                                it.accountId == account.id }
                            Card {
                                Column(Modifier.padding(12.dp),
                                    verticalArrangement =
                                        Arrangement.spacedBy(8.dp)) {
                                    ActorRow(account, agents.size,
                                        agents.count {
                                            it.parkedUrl != null },
                                        onEnabled = { on ->
                                            account.enabled = on
                                            actors =
                                                actors.toList()
                                            save()
                                        })
                                    ActorButtons(account,
                                        onOpen = { selected = account },
                                        onPark = {
                                            scope.launch {
                                                parkActor(account,
                                                    webView(account),
                                                    serviceHost(account,
                                                        actors)) {
                                                    status = it
                                                    actors =
                                                        actors.toList()
                                                    save()
                                                }
                                            }
                                        },
                                        onFix = {
                                            scope.launch {
                                                fixActor(account,
                                                    webView(account),
                                                    serviceHost(account,
                                                        actors)) {
                                                    status = it
                                                    actors =
                                                        actors.toList()
                                                    save()
                                                }
                                            }
                                        },
                                        onJob = { job ->
                                            account.job = job
                                            actors = actors.toList()
                                            save()
                                        },
                                        onPhoto = null,
                                        onApi = { base, key, model ->
                                            account.apiBase = base
                                            account.apiKey = key
                                            account.apiModel = model
                                            actors = actors.toList()
                                            save()
                                        })
                                    agents.forEach { agent ->
                                        Card {
                                            Column(
                                                Modifier.padding(12.dp),
                                                verticalArrangement =
                                                    Arrangement
                                                        .spacedBy(8.dp)) {
                                                ActorRow(agent, null, null,
                                                    onEnabled = { on ->
                                                        agent.enabled = on
                                                        actors =
                                                            actors.toList()
                                                        save()
                                                    })
                                                ActorButtons(agent,
                                                    onOpen = {
                                                        selected = agent
                                                    },
                                                    onPark = {
                                                        scope.launch {
                                                            parkActor(
                                                                agent,
                                                                webView(agent),
                                                                serviceHost(
                                                                    agent,
                                                                    actors)) {
                                                                status = it
                                                                actors =
                                                                    actors
                                                                        .toList()
                                                                save()
                                                            }
                                                        }
                                                    },
                                                    onFix = {
                                                        scope.launch {
                                                            fixActor(
                                                                agent,
                                                                webView(agent),
                                                                serviceHost(
                                                                    agent,
                                                                    actors)) {
                                                                status = it
                                                                actors =
                                                                    actors
                                                                        .toList()
                                                                save()
                                                            }
                                                        }
                                                    },
                                                    onJob = { job ->
                                                        agent.job = job
                                                        actors =
                                                            actors.toList()
                                                        save()
                                                    },
                                                    onPhoto = {
                                                        photoActor = agent
                                                        photoLauncher
                                                            .launch("image/*")
                                                    },
                                                    onDocs = { skill, task,
                                                               docs ->
                                                        agent.skillMD =
                                                            skill.ifEmpty {
                                                                null }
                                                        agent.taskMD =
                                                            task.ifEmpty {
                                                                null }
                                                        agent.agentsMD =
                                                            docs.ifEmpty {
                                                                null }
                                                        actors =
                                                            actors.toList()
                                                        save()
                                                    })
                                            }
                                        }
                                    }
                                    OutlinedButton(onClick = {
                                        addKind = "agent"
                                        addAccountId = account.id
                                    }) {
                                        Text("+ Tambah agent di akun ini")
                                    }
                                }
                            }
                        }
                        item {
                            Row(horizontalArrangement =
                                    Arrangement.spacedBy(8.dp)) {
                                Button(onClick = {
                                    // OpenAI2/3 dst, persis iOS;
                                    // nomor dinaikkan sampai
                                    // nama/id belum dipakai.
                                    var n = actors.count {
                                        it.service == "openai" } + 1
                                    while (actors.any {
                                            it.name == "OpenAI$n" })
                                        n++
                                    val id = "openai-api$n-" +
                                        (System.currentTimeMillis()
                                            % 100000)
                                    actors = actors + Actor(
                                        id, "OpenAI$n",
                                        "Format OpenAI (API)",
                                        "account", id,
                                        job = RISET_JOB,
                                        service = "openai",
                                        apiBase =
                                            "https://api.openai.com/v1",
                                        apiModel = "gpt-4o-mini")
                                    save()
                                    status = "@OpenAI$n ditambah — " +
                                        "isi API key lewat " +
                                        "tombol Atur API di Kru."
                                }) {
                                    Text("+ Tambah Aktor OpenAI") }
                                OutlinedButton(onClick = {
                                    addKind = "account"
                                    addAccountId = null
                                }) { Text("+ Tambah Akun") }
                            }
                        }
                        if (grants.isNotEmpty()) {
                            item {
                                Text("Izin berbagi selamanya",
                                    fontWeight = FontWeight.Bold)
                            }
                            items(grants) { grant ->
                                Card {
                                    Row(Modifier.padding(12.dp),
                                        verticalAlignment =
                                            Alignment.CenterVertically) {
                                        Text("@${grant.actorName}: " +
                                            grant.what,
                                            Modifier.weight(1f))
                                        TextButton(onClick = {
                                            grants = grants - grant
                                            save()
                                        }) { Text("Cabut") }
                                    }
                                }
                            }
                        }
                    }
                }
                tab == "Plugin" -> {
                    var pluginActor by remember {
                        mutableStateOf(actors.firstOrNull {
                            it.kind == "agent" }?.name ?: "") }
                    LazyColumn(
                        Modifier.weight(1f).padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(8.dp)) {
                        item {
                            Text("Plugin/konektor aslinya milik akun " +
                                "Muse masing-masing; katalog ini " +
                                "jalan pintas perintah relay.",
                                style = MaterialTheme
                                    .typography.bodySmall)
                            Row(Modifier.horizontalScroll(
                                rememberScrollState())) {
                                actors.forEach { actor ->
                                    FilterChip(
                                        selected =
                                            pluginActor == actor.name,
                                        onClick = {
                                            pluginActor = actor.name
                                        },
                                        label = {
                                            Text("@${actor.name}")
                                        })
                                    Spacer(Modifier.width(6.dp))
                                }
                            }
                            OutlinedButton(onClick = {
                                val target = actors.firstOrNull {
                                    it.name == pluginActor }
                                if (target?.service == "openai")
                                    status = "@${target.name} aktor " +
                                        "API: atur base URL/API " +
                                        "key/model di tab Kru."
                                else selected = target
                            }) {
                                Text("Buka jendela akun " +
                                    "(hubungkan konektor/izin)")
                            }
                        }
                        items(PLUGINS) { plugin ->
                            Card {
                                Column(Modifier.padding(12.dp),
                                    verticalArrangement =
                                        Arrangement.spacedBy(6.dp)) {
                                    Text(plugin.first,
                                        fontWeight = FontWeight.Bold)
                                    Text(plugin.second,
                                        style = MaterialTheme
                                            .typography.bodySmall)
                                    plugin.third.forEach { command ->
                                        OutlinedButton(onClick = {
                                            tab = "Chat"
                                            sendText("@$pluginActor " +
                                                command + ".", null)
                                        }) { Text(command) }
                                    }
                                }
                            }
                        }
                    }
                }
                else -> {
                    var preview by remember { mutableStateOf(true) }
                    Row(Modifier.padding(horizontal = 12.dp)) {
                        FilterChip(preview, { preview = true },
                            label = { Text("Pratinjau") })
                        Spacer(Modifier.width(6.dp))
                        FilterChip(!preview, { preview = false },
                            label = { Text("Tulis") })
                        Spacer(Modifier.weight(1f))
                        Text("${notes.split(Regex("\\s+"))
                            .count { it.isNotEmpty() }} kata · " +
                            "≈${tokens(notes)} token (estimasi)",
                            style = MaterialTheme.typography.bodySmall)
                    }
                    if (preview) {
                        Column(Modifier.weight(1f).padding(12.dp)
                            .verticalScroll(rememberScrollState())) {
                            MarkdownText(notes)
                        }
                    } else {
                        OutlinedTextField(notes, {
                            notes = it; save()
                        }, modifier = Modifier.weight(1f)
                            .fillMaxWidth().padding(12.dp))
                    }
                    Button(onClick = {
                        val clipboard = context.getSystemService(
                            ClipboardManager::class.java)
                        clipboard.setPrimaryClip(
                            ClipData.newPlainText("catatan", notes))
                        status = "Catatan tersalin."
                    }, modifier = Modifier.padding(12.dp)) {
                        Text("Salin catatan")
                    }
                }
            }
        }
    }


    selected?.let { actor ->
        AlertDialog(
            onDismissRequest = { selected = null },
            title = { Text(actor.name) },
            text = {
                Column {
                    if (actor.service == "openai") {
                        Text("Aktor API format OpenAI: tidak " +
                            "ada jendela web/parkir. Atur base " +
                            "URL, API key, dan model lewat " +
                            "tombol Atur API di tab Kru.")
                    } else {
                    AndroidView(factory = { webView(actor) },
                        modifier = Modifier.fillMaxWidth()
                            .height(520.dp))
                    Text(if (actor.parkedUrl != null)
                        "Terparkir di side chat grup ✓"
                        else "Belum parkir: buat/buka side chat " +
                            "khusus grup, lalu Parkir. Relay tidak " +
                            "akan masuk obrolan utama.",
                        style = MaterialTheme.typography.bodySmall)
                    Button(onClick = {
                        scope.launch {
                            parkActor(actor, webView(actor),
                                serviceHost(actor, actors)) {
                                status = it
                                actors = actors.toList(); save()
                            }
                        }
                    }, modifier = Modifier.fillMaxWidth()) {
                        Text("Parkir di chat ini")
                    }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { selected = null }) {
                    Text("Tutup") }
            })
    }
    addKind?.let { kind ->
        var name by remember { mutableStateOf("") }
        var role by remember { mutableStateOf("") }
        var job by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { addKind = null },
            title = { Text(if (kind == "agent")
                "Tambah Agent (1 akun)" else "Tambah Akun Muse") },
            text = {
                Column(verticalArrangement =
                    Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(name, { name = it },
                        label = { Text("Nama (@mention)") })
                    OutlinedTextField(role, { role = it },
                        label = { Text("Peran") })
                    OutlinedTextField(job, { job = it },
                        label = { Text("Job description") })
                }
            },
            confirmButton = {
                TextButton(enabled = name.isNotBlank(), onClick = {
                    val slug = name.lowercase()
                        .replace(Regex("[^a-z0-9]+"), "-") + "-" +
                        (System.currentTimeMillis() % 100000)
                    actors = actors + if (kind == "agent") {
                        val accountId = addAccountId ?: actors
                            .first { it.kind == "account" }.id
                        Actor("agent-$slug", name,
                            role.ifEmpty { "Anggota tim" },
                            "agent", accountId,
                            job = job.ifEmpty { role })
                    } else Actor(slug, name,
                        role.ifEmpty { "Anggota" },
                        "account", slug,
                        job = job.ifEmpty { role })
                    save(); addKind = null
                }) { Text("Tambah") }
            },
            dismissButton = {
                TextButton(onClick = { addKind = null }) {
                    Text("Batal") }
            })
    }
}

suspend fun parkActor(actor: Actor, view: WebView, host: String,
                      report: (String) -> Unit) {
    val url = view.url ?: ""
    val uri = Uri.parse(url)
    // Gerbang parkir mengikuti layanan aktor: @Gemini hanya
    // gemini.google.com, @Doubao hanya www.doubao.com, dst,
    // akun Muse hanya muse.ai. Aktor OpenAI tidak parkir.
    if (uri.host != host || uri.path == "/" ||
            uri.path.isNullOrEmpty()) {
        report("Belum bisa parkir: halaman ini masih obrolan " +
            "utama. Buat/buka side chat khusus @${actor.name}, " +
            "lalu Parkir lagi.")
        return
    }
    actor.parkedUrl = url
    actor.lastUrl = url
    actor.health = "login ✓ · parkir ✓ · composer diperiksa saat relay"
    report("@${actor.name} terparkir di side chat grup ✓")
}

suspend fun fixActor(actor: Actor, view: WebView, host: String,
                     report: (String) -> Unit) {
    val parked = validServiceUrl(actor.parkedUrl, host)
    if (parked == null) {
        report("Belum parkir — buka jendela @${actor.name}, " +
            "buat side chat khusus grup, lalu Parkir.")
        return
    }
    view.loadUrl(parked)
    delay(3500)
    view.js(RELAY_JS)
    val composer = view.js(
        "!!(window.__mgComposer && window.__mgComposer())")
    actor.health = "login ✓ · parkir ✓ · composer " +
        if (composer == "true") "✓ kalibrasi siap" else "✗"
    report("Perbaiki @${actor.name}: ${actor.health}")
}

@Composable
fun ActorAvatar(actor: Actor?) {
    val context = LocalContext.current
    val bitmap = remember(actor?.photoUri) {
        actor?.photoUri?.let { uri ->
            runCatching {
                context.contentResolver.openInputStream(
                    Uri.parse(uri))?.use {
                    BitmapFactory.decodeStream(it)
                }
            }.getOrNull()
        }
    }
    if (bitmap != null) {
        Image(bitmap.asImageBitmap(), contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.size(38.dp).clip(CircleShape))
    } else {
        Box(Modifier.size(38.dp).clip(CircleShape)
            .background(Color(0xFF6366F1)),
            contentAlignment = Alignment.Center) {
            Text(actor?.name?.take(1)?.uppercase() ?: "?",
                color = Color.White, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
fun ActorRow(actor: Actor, agentCount: Int?, parkedCount: Int?,
             onEnabled: ((Boolean) -> Unit)? = null) {
    Row(verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        ActorAvatar(actor)
        Column(Modifier.weight(1f)) {
            Text("@${actor.name}", fontWeight = FontWeight.Bold)
            Text(actor.role + " · " +
                if (actor.kind == "agent")
                    if (actor.parkedUrl != null)
                        "parkir side chat ✓" else "belum parkir ⚠️"
                else "ketua akun" +
                    (agentCount?.let {
                        " · $it agent · parkir " +
                            "${parkedCount ?: 0}/$it"
                    } ?: ""),
                style = MaterialTheme.typography.bodySmall)
            Text("Job: " + actor.job.ifEmpty {
                actor.persona.ifEmpty { actor.role } },
                style = MaterialTheme.typography.bodySmall)
            if (actor.health.isNotEmpty())
                Text("Status siap: ${actor.health}",
                    style = MaterialTheme.typography.bodySmall)
        }
        if (onEnabled != null)
            Switch(checked = actor.enabled,
                onCheckedChange = onEnabled)
    }
}

@Composable
fun ActorButtons(actor: Actor, onOpen: () -> Unit,
                 onPark: () -> Unit, onFix: () -> Unit,
                 onJob: (String) -> Unit,
                 onPhoto: (() -> Unit)?,
                 onDocs: ((String, String, String) -> Unit)? = null,
                 onApi: ((String, String, String) -> Unit)? = null) {
    var editingJob by remember { mutableStateOf(false) }
    var editingDocs by remember { mutableStateOf(false) }
    var editingApi by remember { mutableStateOf(false) }
    val isApi = actor.service == "openai"
    Row(Modifier.horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (isApi) {
            // Aktor API: tanpa jendela web/parkir/kalibrasi.
            if (onApi != null)
                OutlinedButton(onClick = { editingApi = true }) {
                    Text(if (actor.apiKey.isNullOrEmpty())
                        "Atur API (key belum diisi)"
                        else "Atur API") }
        } else {
            OutlinedButton(onClick = onOpen) {
                Text("Buka jendela") }
            OutlinedButton(onClick = onPark) {
                Text("Parkir di chat ini") }
            OutlinedButton(onClick = onFix) {
                Text("Perbaiki / Kalibrasi") }
        }
        OutlinedButton(onClick = { editingJob = true }) {
            Text("Atur job") }
        if (onDocs != null)
            OutlinedButton(onClick = { editingDocs = true }) {
                Text("Dokumen") }
        if (onPhoto != null)
            OutlinedButton(onClick = onPhoto) { Text("Foto") }
        else Text(when {
                isApi -> "API key tersimpan di perangkat ini"
                actor.service != null &&
                    actor.service != "muse" ->
                    "Foto mengikuti akun ${actor.name}"
                else -> "Foto mengikuti akun Muse"
            },
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(top = 12.dp))
    }
    if (editingJob) {
        var job by remember {
            mutableStateOf(actor.job.ifEmpty { actor.persona }) }
        AlertDialog(onDismissRequest = { editingJob = false },
            title = { Text("Job @${actor.name}") },
            text = {
                Column {
                    OutlinedTextField(job, { job = it },
                        label = { Text("Job description") })
                    Text("Agent hanya bekerja sesuai job; di luar " +
                        "job wajib minta bantuan @nama.",
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onJob(job); editingJob = false
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { editingJob = false }) {
                    Text("Batal") }
            })
    }
    if (editingApi && onApi != null) {
        var base by remember {
            mutableStateOf(actor.apiBase
                ?: "https://api.openai.com/v1") }
        var key by remember {
            mutableStateOf(actor.apiKey ?: "") }
        var model by remember {
            mutableStateOf(actor.apiModel ?: "gpt-4o-mini") }
        AlertDialog(onDismissRequest = { editingApi = false },
            title = { Text("API @${actor.name}") },
            text = {
                Column(verticalArrangement =
                        Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(base, { base = it },
                        label = { Text("Base URL (https://…)") },
                        modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(key, { key = it },
                        label = { Text("API key") },
                        visualTransformation =
                            PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(model, { model = it },
                        label = { Text("Model") },
                        modifier = Modifier.fillMaxWidth())
                    Text("POST {base}/chat/completions. Base " +
                        "URL, API key, dan model tersimpan " +
                        "hanya di perangkat ini dan tidak " +
                        "dikirim ke chat grup.",
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onApi.invoke(base.trim(), key.trim(),
                        model.trim())
                    editingApi = false
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { editingApi = false }) {
                    Text("Batal") }
            })
    }
    if (editingDocs && onDocs != null) {
        var docTab by remember { mutableStateOf(0) }
        var skill by remember {
            mutableStateOf(actor.skillMD ?: "") }
        var task by remember {
            mutableStateOf(actor.taskMD ?: "") }
        var agents by remember {
            mutableStateOf(actor.agentsMD ?: "") }
        AlertDialog(onDismissRequest = { editingDocs = false },
            title = { Text("Dokumen @${actor.name}") },
            text = {
                Column(verticalArrangement =
                    Arrangement.spacedBy(8.dp)) {
                    Row(Modifier.horizontalScroll(
                        rememberScrollState()),
                        horizontalArrangement =
                            Arrangement.spacedBy(6.dp)) {
                        listOf("skill.md", "task.md", "agents.md")
                            .forEachIndexed { index, label ->
                                FilterChip(
                                    selected = docTab == index,
                                    onClick = { docTab = index },
                                    label = { Text(label) })
                            }
                    }
                    OutlinedTextField(
                        value = when (docTab) {
                            0 -> skill
                            1 -> task
                            else -> agents
                        },
                        onValueChange = { value ->
                            when (docTab) {
                                0 -> skill = value
                                1 -> task = value
                                else -> agents = value
                            }
                        },
                        label = {
                            Text(when (docTab) {
                                0 -> "skill.md"
                                1 -> "task.md"
                                else -> "agents.md"
                            })
                        },
                        modifier = Modifier.fillMaxWidth()
                            .height(200.dp))
                    Text("Isi dokumen ini disisipkan ke " +
                        "setiap pesan relay @${actor.name} " +
                        "supaya dia bekerja sesuai skill " +
                        "tanpa bertanya ulang.",
                        style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    onDocs?.invoke(skill, task, agents)
                    editingDocs = false
                }) { Text("Simpan") }
            },
            dismissButton = {
                TextButton(onClick = { editingDocs = false }) {
                    Text("Batal") }
            })
    }
}

@Composable
fun ParticipantChips(actors: List<Actor>, selected: Set<String>,
                     onChange: (Set<String>) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState())
        .padding(horizontal = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        actors.forEach { actor ->
            FilterChip(
                selected = actor.id in selected,
                onClick = {
                    onChange(if (actor.id in selected)
                        selected - actor.id else selected + actor.id)
                },
                label = { Text("@${actor.name}") })
        }
    }
}

@Composable
fun MentionBar(composer: String, actors: List<Actor>,
               topic: Topic?, onInsert: (String) -> Unit) {
    val token = composer.split(" ").lastOrNull() ?: return
    if (!token.startsWith("@")) return
    val query = token.drop(1).lowercase()
    val pool = if (topic != null &&
            topic.participantIds.isNotEmpty())
        actors.filter { it.id in topic.participantIds } else actors
    Row(Modifier.horizontalScroll(rememberScrollState())
        .padding(horizontal = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        pool.filter { it.name.lowercase().startsWith(query) }
            .forEach { actor ->
                FilterChip(selected = false, onClick = {
                    val parts = composer.split(" ")
                        .dropLast(1) + "@${actor.name}"
                    onInsert(parts.joinToString(" ") + " ")
                }, label = {
                    Row(verticalAlignment =
                        Alignment.CenterVertically) {
                        ActorAvatar(actor)
                        Spacer(Modifier.width(6.dp))
                        Text("@${actor.name} · ${actor.role}")
                    }
                })
            }
        if ("all".startsWith(query)) {
            FilterChip(selected = false, onClick = {
                val parts = composer.split(" ").dropLast(1) + "@all"
                onInsert(parts.joinToString(" ") + " ")
            }, label = { Text("@all — semua") })
        }
    }
}

@Composable
fun MessageCard(message: GroupMessage, actor: Actor?,
                permit: Permit?, selecting: Boolean,
                checked: Boolean, onCheck: (Boolean) -> Unit,
                onReact: (String) -> Unit, onQuote: () -> Unit,
                onDecision: () -> Unit,
                onPermit: (String) -> Unit) {
    val context = LocalContext.current
    Card(colors = CardDefaults.cardColors(
        containerColor = if (message.from == "Boss")
            MaterialTheme.colorScheme.primaryContainer
            else MaterialTheme.colorScheme.surfaceVariant)) {
        Column(Modifier.padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (selecting) Checkbox(checked, onCheck)
                ActorAvatar(actor)
                Column {
                    Text(message.from, fontWeight = FontWeight.Bold)
                    Text(stamp(message.at) +
                        " · ≈${tokens(message.text)} token (estimasi)",
                        style = MaterialTheme.typography.bodySmall)
                }
            }
            message.attachmentUri?.let { uri ->
                val bitmap = remember(uri) {
                    runCatching {
                        context.contentResolver.openInputStream(
                            Uri.parse(uri))?.use {
                            BitmapFactory.decodeStream(it)
                        }
                    }.getOrNull()
                }
                if (bitmap != null) Image(
                    bitmap.asImageBitmap(),
                    contentDescription = message.attachmentName,
                    modifier = Modifier.fillMaxWidth()
                        .heightIn(max = 280.dp)
                        .clip(RoundedCornerShape(14.dp)),
                    contentScale = ContentScale.Crop)
                else if (message.attachmentName != null)
                    Text("📎 ${message.attachmentName}")
            } ?: message.attachmentName?.let {
                Text("📎 $it")
            }
            MarkdownText(message.text)
            if (message.reactions.isNotEmpty())
                Text(message.reactions.joinToString(" "))
            if (permit != null) {
                Card(colors = CardDefaults.cardColors(
                    containerColor =
                        MaterialTheme.colorScheme.tertiaryContainer)) {
                    Column(Modifier.padding(12.dp),
                        verticalArrangement =
                            Arrangement.spacedBy(8.dp)) {
                        Text("Izin berbagi",
                            fontWeight = FontWeight.Bold)
                        Text("@${permit.actorName} mau membagikan " +
                            "ke grup: ${permit.what}")
                        if (permit.decision != null)
                            Text(permit.decision!!,
                                fontWeight = FontWeight.Bold)
                        else Row(horizontalArrangement =
                            Arrangement.spacedBy(6.dp)) {
                            Button(onClick = {
                                onPermit("sekali") }) {
                                Text("Izinkan Sekali") }
                            OutlinedButton(onClick = {
                                onPermit("selamanya") }) {
                                Text("Selamanya") }
                            OutlinedButton(onClick = {
                                onPermit("tolak") }) {
                                Text("Tolak") }
                        }
                    }
                }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                listOf("👍", "❤️", "🔥", "✅", "👀").forEach { emoji ->
                    TextButton(onClick = { onReact(emoji) }) {
                        Text(emoji) }
                }
                TextButton(onClick = onQuote) {
                    Text("Balas kutip") }
                TextButton(onClick = onDecision) {
                    Text("Keputusan jadi tugas") }
            }
        }
    }
}

@Composable
fun MarkdownText(text: String) {
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val lines = text.lines()
        var i = 0
        while (i < lines.size) {
            val line = lines[i]
            val trimmed = line.trim()
            when {
                trimmed.startsWith("```") -> {
                    val lang = trimmed.drop(3).trim()
                        .ifEmpty { "kode" }
                    val code = StringBuilder()
                    i++
                    while (i < lines.size &&
                            !lines[i].trim().startsWith("```")) {
                        code.appendLine(lines[i]); i++
                    }
                    val joined = code.toString().trimEnd()
                    Card(colors = CardDefaults.cardColors(
                        containerColor = Color(0xFF111827))) {
                        Column(Modifier.padding(10.dp)) {
                            Row(verticalAlignment =
                                Alignment.CenterVertically) {
                                Text(lang.uppercase(),
                                    color = Color.White,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier.weight(1f))
                                TextButton(onClick = {
                                    val clipboard = context
                                        .getSystemService(
                                            ClipboardManager::class.java)
                                    clipboard.setPrimaryClip(
                                        ClipData.newPlainText(
                                            "kode", joined))
                                }) { Text("Salin") }
                            }
                            Text(joined, color = Color.White,
                                fontFamily = FontFamily.Monospace,
                                modifier = Modifier
                                    .horizontalScroll(
                                        rememberScrollState()))
                        }
                    }
                }
                trimmed.startsWith("|") && i + 1 < lines.size &&
                        lines[i + 1].contains("---") -> {
                    val rows = mutableListOf<List<String>>()
                    rows.add(cells(trimmed)); i += 2
                    while (i < lines.size &&
                            lines[i].trim().startsWith("|")) {
                        rows.add(cells(lines[i])); i++
                    }
                    Column(Modifier.horizontalScroll(
                        rememberScrollState())) {
                        rows.forEachIndexed { index, row ->
                            Row {
                                row.forEach { cell ->
                                    Text(inlineStrip(cell),
                                        fontWeight = if (index == 0)
                                            FontWeight.Bold
                                            else FontWeight.Normal,
                                        modifier = Modifier
                                            .padding(6.dp)
                                            .widthIn(min = 90.dp))
                                }
                            }
                        }
                    }
                    continue
                }
                trimmed.startsWith("#") -> {
                    val level = trimmed.takeWhile { it == '#' }.length
                    Text(inlineStrip(trimmed.drop(level).trim()),
                        style = when (level) {
                            1 -> MaterialTheme.typography.titleLarge
                            2 -> MaterialTheme.typography.titleMedium
                            else -> MaterialTheme.typography.titleSmall
                        }, fontWeight = FontWeight.Bold)
                }
                trimmed == "---" || trimmed == "***" ->
                    HorizontalDivider()
                trimmed.startsWith("> ") -> Text(
                    inlineStrip(trimmed.drop(2)),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                trimmed.startsWith("- ") ||
                        trimmed.startsWith("* ") ->
                    Text("• " + inlineStrip(trimmed.drop(2)))
                trimmed.isNotEmpty() ->
                    Text(inlineStrip(trimmed))
            }
            i++
        }
    }
}

fun cells(row: String): List<String> = row.trim()
    .trim('|').split("|").map { it.trim() }

fun inlineStrip(text: String): String = text
    .replace(Regex("\\*\\*([^*]+)\\*\\*"), "$1")
    .replace(Regex("~~([^~]+)~~"), "$1")
    .replace(Regex("\\*([^*]+)\\*"), "$1")
    .replace(Regex("`([^`]+)`"), "$1")

fun queryName(context: Context, uri: Uri): String {
    var name = "file"
    context.contentResolver.query(uri, null, null, null, null)
        ?.use { cursor ->
            val index = cursor.getColumnIndex(
                OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst())
                name = cursor.getString(index) ?: name
        }
    return name
}

val PLUGINS = listOf(
    Triple("GitHub", "Repo, commit, Actions, push", listOf(
        "cek repo GitHub kita dan status Actions terakhir",
        "perbaiki error build terakhir lalu push ulang, pantau sampai hijau",
        "review kode terakhir sesuai job kamu")),
    Triple("Gmail", "Baca, cari, balas email", listOf(
        "cek email penting hari ini dan rangkum",
        "cari email tentang topik berikutnya")),
    Triple("Kalender", "Jadwal dan pengingat", listOf(
        "cek jadwal hari ini",
        "buatkan pengingat sesuai pesan berikutku")),
    Triple("Drive & Docs", "File dan dokumen", listOf(
        "cari file tentang topik berikutnya",
        "buatkan dokumen sesuai arahan berikutku")),
    Triple("Browser", "Riset dan cek situs live", listOf(
        "riset web tentang topik berikutnya, sertakan sumber",
        "buka dan cek situs yang kusebut berikutnya")),
    Triple("Komputer & File", "Terminal, file, bangun aplikasi",
        listOf("bangun fitur sesuai arahan berikutku",
            "cek file proyek dan laporkan kondisinya")),
    Triple("Skill", "Skill khusus agent", listOf(
        "skill apa saja yang kamu punya untuk job kamu?")),
    Triple("VPS / SSH", "Server dan deploy", listOf(
        "cek kondisi server/VPS kita",
        "deploy versi terbaru sesuai arahan berikutku")),
    Triple("Media", "Gambar, video, audio", listOf(
        "buatkan gambar sesuai deskripsi berikutku",
        "buatkan podcast tentang topik berikutnya")),
    Triple("Memory", "Ingatan pemilik akun", listOf(
        "ingat hal yang kusebut berikutnya",
        "apa yang kamu ingat tentang proyek ini? Minta izin " +
            "dulu sebelum membagikan info pribadi")),
)

fun messagesJson(list: List<GroupMessage>): String =
    JSONArray().apply {
        list.forEach { m -> put(JSONObject()
            .put("from", m.from).put("text", m.text)
            .put("at", m.at)
            .put("attachmentName",
                m.attachmentName ?: JSONObject.NULL)
            .put("attachmentUri",
                m.attachmentUri ?: JSONObject.NULL)
            .put("permissionId",
                m.permissionId ?: JSONObject.NULL)
            .put("reactions", JSONArray(m.reactions))) }
    }.toString()

fun parseMessages(raw: String?): List<GroupMessage> {
    if (raw == null) return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            GroupMessage(o.getString("from"), o.getString("text"),
                o.optLong("at", System.currentTimeMillis()),
                o.optString("attachmentName").ifEmpty { null },
                o.optString("attachmentUri").ifEmpty { null },
                o.optString("permissionId").ifEmpty { null },
                runCatching {
                    val r = o.getJSONArray("reactions")
                    MutableList(r.length()) { r.optString(it) }
                }.getOrDefault(mutableListOf()))
        }
    }.getOrDefault(emptyList())
}

const val RISET_JOB = "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi."

private fun defaultActors(): List<Actor> = listOf(
        Actor("gemini", "Gemini", "Google Gemini", "account",
            "gemini", service = "gemini", job = RISET_JOB),
        Actor("doubao", "Doubao", "Doubao AI", "account",
            "doubao", service = "doubao", job = RISET_JOB),
        Actor("deepseek", "DeepSeek", "DeepSeek AI", "account",
            "deepseek", service = "deepseek", job = RISET_JOB),
        Actor("kimi", "Kimi", "Kimi AI", "account",
            "kimi", service = "kimi", job = RISET_JOB),
        Actor("qwen", "Qwen", "Qwen AI", "account",
            "qwen", service = "qwen", job = RISET_JOB),
        Actor("copilot", "Copilot", "Microsoft Copilot",
            "account", "copilot", service = "copilot",
            job = RISET_JOB),
        Actor("grok", "Grok", "Grok AI", "account",
            "grok", service = "grok", job = RISET_JOB),
        Actor("mistral", "Mistral", "Mistral Le Chat",
            "account", "mistral", service = "mistral",
            job = RISET_JOB),
        Actor("openai", "OpenAI", "Format OpenAI (API)",
            "account", "openai", service = "openai",
            job = RISET_JOB,
            apiBase = "https://api.openai.com/v1",
            apiModel = "gpt-4o-mini"),
        Actor("scout", "Scout", "Koordinator", "account", "scout",
            job = "Koordinator grup: membagi tugas, merangkum " +
                "hasil, memastikan keputusan akhir jelas."),
        Actor("agent-arsitek", "Arsitek", "Desain & arsitektur",
            "agent", "scout",
            job = "Desain & arsitektur: rancangan dan keputusan " +
                "desain. Bukan menulis kode produksi."),
        Actor("agent-engineer", "Engineer", "Implementasi",
            "agent", "scout",
            job = "Implementasi: menulis dan memperbaiki kode " +
                "sesuai rancangan."),
        Actor("agent-qa", "QA", "Pengujian", "agent", "scout",
            job = "Pengujian: menguji, mencari bug, " +
                "memverifikasi perbaikan."),
        Actor("agent-reverse", "Reverse", "Reverse Engineering & Build",
            "agent", "scout", job = "Reverse engineering IPA/APK/EXE/dylib iOS milik sendiri/izin pemilik: analisis struktur dan binary, patch/build ulang, jalankan build di GitHub Actions runner sampai artifact keluar."),
        Actor("agent-akademik", "Akademik", "Perkuliahan & Skripsi",
            "agent", "scout", job = "Perkuliahan: revisi skripsi, parafrase, sitasi, metodologi, analisis data, presentasi sidang. Membantu menulis/merevisi, bukan mengarang data."),
        Actor("agent-travel", "Travel", "Tiket & Perjalanan",
            "agent", "scout", job = "Tiket dan perjalanan: cari/bandingkan tiket pesawat/kereta/kapal, hotel, itinerary, siapkan pemesanan. Pembayaran akhir wajib izin pemilik."),
        Actor("agent-bisnis", "Bisnis", "Bisnis & Usaha",
            "agent", "scout", job = "Bisnis: ide usaha, hitung modal/harga/keuntungan, strategi jualan, proposal."),
        Actor("agent-konten", "Konten", "Konten & Media Sosial",
            "agent", "scout", job = "Konten: script video, caption, ide konten, jadwal posting, thumbnail."),
        Actor("agent-data", "Data", "Data & Statistik",
            "agent", "scout", job = "Data: olah spreadsheet/CSV, grafik, ringkasan angka, statistik."),
        Actor("agent-keuangan", "Keuangan", "Keuangan Pribadi",
            "agent", "scout", job = "Keuangan: catat pengeluaran, anggaran, pengingat tagihan."),
        Actor("agent-sehat", "Sehat", "Kesehatan & Kebugaran",
            "agent", "scout", job = "Sehat: jadwal olahraga, pola makan, pengingat obat. Bukan pengganti dokter."),
    )

private fun loadActors(
    prefs: android.content.SharedPreferences): List<Actor> {
    val raw = prefs.getString("actors", null)
    if (raw != null) {
        val saved = runCatching {
            val array = JSONArray(raw)
            List(array.length()) { i ->
                val o = array.getJSONObject(i)
                Actor(o.getString("id"), o.getString("name"),
                    o.getString("role"), o.getString("kind"),
                    o.getString("accountId"),
                    o.optString("persona"),
                    o.optString("job"),
                    o.optString("parkedUrl").ifEmpty { null },
                    o.optString("photoUri").ifEmpty { null },
                    // Field baru opsional: data lama tetap
                    // terbaca, enabled bawaan true.
                    enabled = o.optBoolean("enabled", true),
                    skillMD = o.optString("skillMD")
                        .ifEmpty { null },
                    taskMD = o.optString("taskMD")
                        .ifEmpty { null },
                    agentsMD = o.optString("agentsMD")
                        .ifEmpty { null },
                    service = o.optString("service")
                        .ifEmpty { null },
                    lastUrl = o.optString("lastUrl")
                        .ifEmpty { o.optString("lastURL") }
                        .ifEmpty { null },
                    apiBase = o.optString("apiBase")
                        .ifEmpty { null },
                    apiKey = o.optString("apiKey")
                        .ifEmpty { null },
                    apiModel = o.optString("apiModel")
                        .ifEmpty { null })
            }
        }.getOrNull()
        if (saved != null && saved.isNotEmpty()) {
            val merged = saved.toMutableList()
            // Pengguna lama: aktor bawaan yang hilang
            // (@Gemini/@Doubao/@DeepSeek/@Kimi/@Qwen/
            // @Copilot/@Grok/@Mistral/@OpenAI, Reverse/dll)
            // ditambahkan, seperti migrasi iOS.
            defaultActors().forEach { d ->
                if (merged.none { it.id == d.id }) merged.add(d)
            }
            // Aktor bawaan lama yang service-nya belum
            // tersimpan dilengkapi; aktor/foto/job/sakelar
            // tersimpan tidak diubah.
            val knownService = SERVICE_HOSTS.keys + "openai"
            merged.forEach { a ->
                if (a.service == null && a.id in knownService)
                    a.service = a.id
                if (a.service == "openai") {
                    if (a.apiBase.isNullOrEmpty())
                        a.apiBase = "https://api.openai.com/v1"
                    if (a.apiModel.isNullOrEmpty())
                        a.apiModel = "gpt-4o-mini"
                }
            }
            // URL parkir/terakhir dari layanan lain
            // tidak diterima untuk aktor ini; aktor API
            // tidak punya parkir/jendela web.
            merged.forEach { a ->
                if (a.service == "openai") {
                    a.parkedUrl = null
                    a.lastUrl = null
                } else {
                    val host = serviceHost(a, merged)
                    a.parkedUrl =
                        validServiceUrl(a.parkedUrl, host)
                    a.lastUrl =
                        validServiceUrl(a.lastUrl, host)
                }
            }
            return merged
        }
    }
    return defaultActors()
}

private fun loadMessages(
    prefs: android.content.SharedPreferences): List<GroupMessage> =
    parseMessages(prefs.getString("messages", null))

private fun loadTopics(
    prefs: android.content.SharedPreferences): List<Topic> {
    val raw = prefs.getString("topics", null) ?: return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            Topic(o.getString("id"), o.getString("title"),
                parseMessages(
                    o.optJSONArray("messages")?.toString())
                    .toMutableList(),
                runCatching {
                    val p = o.getJSONArray("participantIds")
                    List(p.length()) { p.optString(it) }
                }.getOrDefault(emptyList()))
        }
    }.getOrDefault(emptyList())
}

private fun loadTasks(
    prefs: android.content.SharedPreferences): List<TaskItem> {
    val raw = prefs.getString("tasks", null) ?: return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            TaskItem(o.getString("title"),
                o.optString("assignee"), o.optBoolean("done"))
        }
    }.getOrDefault(emptyList())
}

private fun loadPermits(
    prefs: android.content.SharedPreferences): List<Permit> {
    val raw = prefs.getString("permits", null) ?: return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            Permit(o.getString("id"), o.getString("actorId"),
                o.getString("actorName"), o.getString("what"),
                o.optString("topicId").ifEmpty { null },
                o.optString("decision").ifEmpty { null })
        }
    }.getOrDefault(emptyList())
}

private fun loadGrants(
    prefs: android.content.SharedPreferences): List<Grant> {
    val raw = prefs.getString("grants", null) ?: return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            Grant(o.getString("actorId"),
                o.getString("actorName"), o.getString("what"))
        }
    }.getOrDefault(emptyList())
}


const val RELAY_JS = """
// Inti relay Muse Group — mekanisme diadaptasi dari resep
// Muse-Productive (pianpilova-web): snapshot baris sebelum
// kirim, isi terverifikasi, Enter terverifikasi, panen beda
// himpunan. Ditulis ulang untuk Muse Group.
// Catatan audit 2026-12-18: querySelector textarea/
// contenteditable pertama sering bukan composer chat, dan
// execCommand insertText gagal di webview tersembunyi bila
// seleksi belum masuk editor. Karena itu composer dipilih
// dengan skor (terlihat, lebar, dekat bawah, bukan search),
// seleksi dipasang eksplisit, dan isi dicoba berlapis:
// execCommand -> beforeinput -> paste -> set langsung.
window.__mgNorm = (s) => (s || '')
  .replace(/[“”]/g, '"').replace(/[‘’]/g, "'")
  .replace(/\s+/g, ' ').trim().toLowerCase();
window.__mgComposer = () => {
  const cands = [...document.querySelectorAll(
    'textarea,[contenteditable="true"],' +
    '[contenteditable=""],[role="textbox"]')];
  let best = null, bestScore = -1e9;
  for (const el of cands) {
    if (el.disabled || el.readOnly) continue;
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    if (r.width < 80 || r.height < 14) continue;
    if (cs.display === 'none' ||
        cs.visibility === 'hidden') continue;
    const hint = ((el.getAttribute('placeholder') || '') +
      ' ' + (el.getAttribute('aria-label') || '') +
      ' ' + (el.getAttribute('data-placeholder') || ''))
      .toLowerCase();
    if (/search|cari|login|email|password|kata sandi/
        .test(hint)) continue;
    if (el.type === 'search' || el.type === 'email' ||
        el.type === 'password') continue;
    let score = r.bottom + r.width;
    if (el.isContentEditable) score += 500;
    if (el.getAttribute('role') === 'textbox') score += 200;
    if (/message|pesan|chat|tulis|ask|reply|balas/
        .test(hint)) score += 1000;
    if (score > bestScore) { bestScore = score; best = el; }
  }
  return best;
};
window.__mgValue = (input) => input
  ? (input.value ?? input.innerText ??
     input.textContent ?? '') : '';
window.__mgBusy = () => {
  const els = document.querySelectorAll(
    'button,[role="button"]');
  for (const el of els) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const label = ((el.getAttribute('aria-label') || '') +
      ' ' + (el.getAttribute('title') || '') + ' ' +
      (el.innerText || '')).trim().toLowerCase();
    if (/^(stop|hentikan|berhenti)$/.test(label) ||
        /stop (generating|response|streaming)|hentikan (respons|generasi|jawaban)/.test(label))
      return true;
  }
  return false;
};
window.__mgRows = () => {
  const input = window.__mgComposer();
  let root = document.body;
  if (input) {
    let el = input;
    for (let i = 0; i < 8 && el.parentElement; i++) {
      el = el.parentElement;
      const sib = [...el.children].find(c =>
        !c.contains(input) &&
        c.scrollHeight > c.clientHeight + 40 &&
        (c.innerText || '').trim().length > 0);
      if (sib) { root = sib; break; }
    }
  }
  const nodes = root.querySelectorAll(
    'model-response,.model-response-text,' +
    'message-content,article,' +
    '[data-message-author-role],' +
    '[class*="message"],[class*="bubble"]');
  let texts = [...nodes]
    .map(n => (n.innerText || '').trim())
    .filter(s => s.length > 0 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending|tampilkan lebih banyak|show more|see more|balas di grup;|sebut @nama bila perlu|grok$|gemini$|deepseek$|kimi$|qwen$|doubao$|copilot$|mistral$|claude$|chatgpt$|sumber$|sources$|bagikan$|share$|salin$|copy$|suka$|tidak suka$|like$|dislike$)/i.test(s));
  texts = texts.filter((s, i) =>
    !texts.some((o, j) => j !== i && s.length > o.length &&
      s.includes(o)));
  if (texts.length < 2) {
    texts = (root.innerText || '').split('\n')
      .map(s => s.trim()).filter(s => s.length > 1 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending|tampilkan lebih banyak|show more|see more|balas di grup;|sebut @nama bila perlu|grok$|gemini$|deepseek$|kimi$|qwen$|doubao$|copilot$|mistral$|claude$|chatgpt$|sumber$|sources$|bagikan$|share$|salin$|copy$|suka$|tidak suka$|like$|dislike$)/i.test(s));
  }
  return texts.slice(-80);
};
window.__mgFill = async (text) => {
  const sleep = (ms) =>
    new Promise(r => setTimeout(r, ms));
  const input = window.__mgComposer();
  if (!input) return JSON.stringify(
    {ok: false, why: 'composer-tidak-ketemu'});
  const tag = input.tagName.toLowerCase() +
    (input.isContentEditable ? '/editable' : '');
  const check = () => window.__mgNorm(
    window.__mgValue(input)).includes('muse group');
  const diag = (ok, how) => JSON.stringify({ok, how, tag,
    val: window.__mgValue(input).slice(0, 60)});
  try {
    input.scrollIntoView({block: 'center'});
  } catch (e) {}
  input.focus();
  try { input.click(); } catch (e) {}
  await sleep(200);
  const selectAll = () => {
    input.focus();
    if (input.setSelectionRange) {
      try {
        input.setSelectionRange(0,
          (input.value || '').length);
      } catch (e) {}
    } else {
      const sel = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(input);
      sel.removeAllRanges();
      sel.addRange(range);
    }
  };
  // 1) execCommand dengan seleksi eksplisit.
  selectAll();
  let done = false;
  try {
    done = document.execCommand('insertText', false, text);
  } catch (e) {}
  await sleep(250);
  if (done && check()) return diag(true, 'exec');
  // 2) beforeinput (editor Lexical/ProseMirror).
  selectAll();
  try {
    input.dispatchEvent(new InputEvent('beforeinput', {
      inputType: 'insertText', data: text,
      bubbles: true, cancelable: true}));
  } catch (e) {}
  await sleep(250);
  if (check()) return diag(true, 'beforeinput');
  // 3) Paste sintetis.
  selectAll();
  try {
    const dt = new DataTransfer();
    dt.setData('text/plain', text);
    input.dispatchEvent(new ClipboardEvent('paste', {
      clipboardData: dt, bubbles: true,
      cancelable: true}));
  } catch (e) {}
  await sleep(250);
  if (check()) return diag(true, 'paste');
  // 4) Set langsung + event input (React tracker hack).
  if (input.tagName === 'TEXTAREA' ||
      input.tagName === 'INPUT') {
    const proto = input.tagName === 'TEXTAREA'
      ? HTMLTextAreaElement.prototype
      : HTMLInputElement.prototype;
    const setter = Object.getOwnPropertyDescriptor(
      proto, 'value').set;
    if (input._valueTracker) {
      input._valueTracker.setValue('');
    }
    setter.call(input, text);
  } else {
    input.textContent = text;
  }
  try {
    input.dispatchEvent(new InputEvent('input', {
      inputType: 'insertText', data: text,
      bubbles: true}));
  } catch (e) {
    input.dispatchEvent(
      new Event('input', {bubbles: true}));
  }
  input.dispatchEvent(new Event('change',
    {bubbles: true}));
  await sleep(300);
  if (check()) return diag(true, 'direct');
  return diag(false, 'semua-strategi-gagal');
};
window.__mgAttach = async (name, mime, b64) => {
  const bytes = Uint8Array.from(atob(b64),
    c => c.charCodeAt(0));
  const file = new File([bytes], name, {type: mime});
  const findInput = () =>
    document.querySelector('input[type="file"]');
  let input = findInput();
  if (!input) {
    const btns = [...document.querySelectorAll(
      'button, [role="button"]')];
    const label = e => ((e.getAttribute(
      'aria-label') || '') + ' ' +
      (e.textContent || '')).toLowerCase();
    const hit = btns.find(e =>
      /lampiran|attach|unggah|upload|tambah file|add file/
        .test(label(e)) && e.offsetParent !== null);
    if (hit) {
      hit.click();
      await new Promise(r => setTimeout(r, 900));
      input = findInput();
    }
  }
  if (input) {
    try {
      const dt = new DataTransfer();
      dt.items.add(file);
      input.files = dt.files;
      input.dispatchEvent(new Event('input',
        {bubbles: true}));
      input.dispatchEvent(new Event('change',
        {bubbles: true}));
      return 'attached';
    } catch (e) { /* lanjut ke drop */ }
  }
  // Cadangan: jatuhkan file ke kolom ketik.
  const box = window.__mgComposer &&
    window.__mgComposer();
  if (box) {
    const dt = new DataTransfer();
    dt.items.add(file);
    for (const type of ['dragenter','dragover','drop']) {
      box.dispatchEvent(new DragEvent(type,
        {bubbles: true, cancelable: true,
         dataTransfer: dt}));
    }
    return 'attached';
  }
  return 'no-input';
};
window.__mgEnter = () => {
  const input = window.__mgComposer();
  if (!input) return false;
  input.focus();
  for (const type of ['keydown', 'keypress', 'keyup']) {
    input.dispatchEvent(new KeyboardEvent(type, {
      key: 'Enter', code: 'Enter', keyCode: 13, which: 13,
      bubbles: true, cancelable: true}));
  }
  return true;
};
window.__mgClickSend = () => {
  const input = window.__mgComposer();
  const buttons = [...document.querySelectorAll(
    'button:not([disabled])')].filter(b => {
      const r = b.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  let send = buttons.find(b =>
    /send|kirim/i.test(
      b.getAttribute('aria-label') || ''));
  if (!send && input) {
    const ir = input.getBoundingClientRect();
    const near = buttons.filter(b => {
      const r = b.getBoundingClientRect();
      return Math.abs(r.top - ir.top) < 120 &&
        r.left > ir.left + ir.width * 0.5;
    });
    if (near.length) send = near[near.length - 1];
  }
  if (!send) return false;
  send.click();
  return true;
};
window.__mgInputValue = () =>
  window.__mgValue(window.__mgComposer()).trim();

"""
