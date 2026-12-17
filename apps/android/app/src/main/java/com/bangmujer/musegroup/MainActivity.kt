package com.bangmujer.musegroup

import android.annotation.SuppressLint
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject
import kotlin.coroutines.resume

/**
 * Muse Group Android: banyak akun Muse asli dalam satu grup.
 * Tiap akun = WebView muse.ai dengan profil sesi terpisah
 * (AndroidX WebKit multi-profile bila perangkat mendukung;
 * agent dalam 1 akun berbagi profil akunnya).
 * Pemilik akun login sendiri; aplikasi tidak melihat password.
 */
data class Actor(
    val id: String, val name: String, val role: String,
    val kind: String, val accountId: String,
    val persona: String = "",
)

data class GroupMessage(val from: String, val text: String)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { MaterialTheme { MuseGroupApp() } }
    }
}

@SuppressLint("SetJavaScriptEnabled")
fun makeWebView(context: android.content.Context,
                profile: String): WebView {
    val view = WebView(context)
    // Profil sesi terpisah per akun (multi-profile AndroidX WebKit).
    runCatching {
        val storeClass = Class.forName(
            "androidx.webkit.ProfileStore")
        val store = storeClass.getMethod("getInstance")
            .invoke(null)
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
    view.loadUrl("https://muse.ai/")
    return view
}

suspend fun WebView.js(script: String): String =
    suspendCancellableCoroutine { cont ->
        evaluateJavascript(script) { value ->
            cont.resume(value?.trim('"')
                ?.replace("\\n", "\n")
                ?.replace("\\\"", "\"") ?: "")
        }
    }

@Composable
fun MuseGroupApp() {
    val context = LocalContext.current
    val prefs = remember {
        context.getSharedPreferences("muse-group", 0)
    }
    var actors by remember { mutableStateOf(loadActors(prefs)) }
    var messages by remember { mutableStateOf(loadMessages(prefs)) }
    var tab by remember { mutableStateOf(0) }
    var composer by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<Actor?>(null) }
    var showGuide by remember { mutableStateOf(false) }
    var addKind by remember { mutableStateOf<String?>(null) }
    val webViews = remember { mutableMapOf<String, WebView>() }
    val scope = rememberCoroutineScope()

    fun webView(actor: Actor): WebView =
        webViews.getOrPut(actor.id) {
            makeWebView(context, "mg-" + actor.accountId)
        }

    fun save() {
        prefs.edit()
            .putString("actors", JSONArray().apply {
                actors.forEach { a -> put(JSONObject()
                    .put("id", a.id).put("name", a.name)
                    .put("role", a.role).put("kind", a.kind)
                    .put("accountId", a.accountId)
                    .put("persona", a.persona)) }
            }.toString())
            .putString("messages", JSONArray().apply {
                messages.takeLast(500).forEach { m -> put(
                    JSONObject().put("from", m.from)
                        .put("text", m.text)) }
            }.toString())
            .apply()
    }

    fun targets(text: String): List<Actor> {
        val lower = " " + text.lowercase() + " "
        if ("@all" in lower || "@semua" in lower) {
            val withAgents = actors.filter { it.kind == "agent" }
                .map { it.accountId }.toSet()
            return actors.filter {
                it.kind == "agent" || it.accountId !in withAgents
            }
        }
        val hit = actors.filter {
            "@" + it.name.lowercase() in lower
        }
        return hit.ifEmpty { targets("@all") }
    }

    suspend fun harvest(view: WebView): String = view.js(
        """(() => { const n = document.querySelectorAll(
          '[data-message-author-role="assistant"],' +
          '.assistant-message, article');
          const last = n[n.length - 1];
          return last ? last.innerText.trim() : ''; })()""")

    suspend fun deliver(actor: Actor, from: String,
                        text: String, hop: Int) {
        status = "Mengantar ke ${actor.name}…"
        val view = webView(actor)
        val before = harvest(view)
        val persona = if (actor.kind == "agent")
            "Kamu adalah agent \"${actor.name}\" (${actor.role}) " +
            "di dalam satu akun Muse yang sama dengan agent lain. " +
            (if (actor.persona.isEmpty()) ""
             else "Persona/tugasmu: ${actor.persona} ") +
            "Jawab HANYA sebagai ${actor.name}.\n" else ""
        val relay = persona + "[Muse Group — dari $from] $text\n" +
            "Balas di grup; sebut @nama bila perlu membangunkan " +
            "anggota lain."
        val quoted = JSONObject.quote(relay)
        view.js("""(() => {
          const input = document.querySelector(
            'textarea,[contenteditable=true]');
          if (!input) return false;
          input.focus();
          document.execCommand('selectAll', false, null);
          document.execCommand('insertText', false, $quoted);
          const buttons = [...document.querySelectorAll('button')];
          const send = buttons.find(b =>
            /send|kirim/i.test(b.getAttribute('aria-label') || ''))
            || buttons[buttons.length - 1];
          if (send) send.click();
          return true; })()""")
        var last = before
        var stable = 0
        var reply: String? = null
        for (i in 0 until 60) {
            delay(2000)
            val now = harvest(view)
            if (now.isNotEmpty() && now != before) {
                if (now == last) {
                    if (++stable >= 2) { reply = now; break }
                } else { stable = 0; last = now }
            }
        }
        val finalReply = reply ?: last.takeIf { it != before }
            ?: return
        messages = messages + GroupMessage(actor.name, finalReply)
        save()
        val okWords = setOf("siap", "oke", "ok", "hadir", "aman",
            "masuk", "diterima", "baik", "beres", "noted",
            "mantap", "iya", "ya")
        val words = finalReply.lowercase()
            .split(Regex("[^\\p{L}]+")).filter { it.isNotEmpty() }
        val empty = words.size in 1..4 &&
            words.all { it in okWords }
        if (hop >= 6 || empty) return
        actors.filter {
            it.id != actor.id &&
            "@" + it.name.lowercase() in finalReply.lowercase()
        }.forEach { target ->
            delay(1500)
            deliver(target, actor.name, finalReply, hop + 1)
        }
    }

    Scaffold(
        bottomBar = {
            NavigationBar {
                NavigationBarItem(
                    selected = tab == 0, onClick = { tab = 0 },
                    icon = { Text("Grup") }, label = { Text("Grup") })
                NavigationBarItem(
                    selected = tab == 1, onClick = { tab = 1 },
                    icon = { Text("Akun") }, label = { Text("Akun") })
            }
        }
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(12.dp),
                horizontalArrangement = Arrangement.SpaceBetween) {
                Text("Muse Group",
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold)
                TextButton(onClick = { showGuide = true }) {
                    Text("Panduan")
                }
            }
            if (status.isNotEmpty()) {
                Text(status, Modifier.padding(horizontal = 12.dp),
                    style = MaterialTheme.typography.bodySmall)
            }
            if (tab == 0) {
                LazyColumn(
                    Modifier.weight(1f).padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(messages) { message ->
                        Column(
                            Modifier.fillMaxWidth()
                                .padding(4.dp),
                        ) {
                            Text(message.from,
                                fontWeight = FontWeight.Bold)
                            Text(message.text,
                                fontFamily = if ("```" in message.text)
                                    FontFamily.Monospace else null)
                        }
                    }
                }
                Row(Modifier.padding(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = composer,
                        onValueChange = { composer = it },
                        placeholder = {
                            Text("Pesan grup… @agent, @akun, @all")
                        },
                        modifier = Modifier.weight(1f),
                    )
                    Button(
                        enabled = !busy,
                        onClick = {
                            val text = composer.trim()
                            if (text.isEmpty()) return@Button
                            composer = ""
                            busy = true
                            messages = messages +
                                GroupMessage("Boss", text)
                            save()
                            scope.launch {
                                targets(text).forEach {
                                    deliver(it, "Boss", text, 0)
                                }
                                status = "Selesai."
                                busy = false
                            }
                        },
                    ) { Text("Kirim") }
                }
            } else {
                Row(Modifier.padding(horizontal = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { addKind = "account" }) {
                        Text("+ Tambah Akun")
                    }
                    OutlinedButton(onClick = { addKind = "agent" }) {
                        Text("+ Agent (1 akun)")
                    }
                }
                LazyColumn(Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(actors) { actor ->
                        Card(onClick = { selected = actor }) {
                            Column(Modifier.padding(12.dp)) {
                                Text("@${actor.name}",
                                    fontWeight = FontWeight.Bold)
                                Text("${actor.role} · " +
                                    if (actor.kind == "agent")
                                        "agent 1 akun"
                                    else "akun Muse")
                            }
                        }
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
                AndroidView(
                    factory = { webView(actor) },
                    modifier = Modifier.fillMaxWidth()
                        .height(520.dp),
                )
            },
            confirmButton = {
                TextButton(onClick = { selected = null }) {
                    Text("Tutup")
                }
            },
        )
    }

    if (showGuide) {
        AlertDialog(
            onDismissRequest = { showGuide = false },
            title = { Text("Panduan Muse Group") },
            text = {
                Text("Konsep: banyak akun Muse asli dalam satu " +
                    "grup; tiap akun login sendiri, aplikasi tidak " +
                    "melihat password.\n\n" +
                    "1. Tambah Akun, pemilik login di jendelanya.\n" +
                    "2. + Agent (1 akun) untuk banyak agent dalam " +
                    "satu akun (@Arsitek, @Engineer, @QA).\n" +
                    "3. @nama / @all di chat grup; router anti-loop " +
                    "meneruskan @mention antar-anggota.\n" +
                    "4. Semua sesi tersimpan di perangkat ini — " +
                    "perlakukan seperti perangkat bersama yang " +
                    "dipercaya.")
            },
            confirmButton = {
                TextButton(onClick = { showGuide = false }) {
                    Text("Tutup")
                }
            },
        )
    }

    addKind?.let { kind ->
        var name by remember { mutableStateOf("") }
        var role by remember { mutableStateOf("") }
        var persona by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { addKind = null },
            title = {
                Text(if (kind == "agent") "Tambah Agent (1 akun)"
                     else "Tambah Akun Muse")
            },
            text = {
                Column(
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    OutlinedTextField(name, { name = it },
                        label = { Text("Nama (@mention)") })
                    OutlinedTextField(role, { role = it },
                        label = { Text("Peran") })
                    if (kind == "agent") {
                        OutlinedTextField(persona, { persona = it },
                            label = { Text("Persona/tugas") })
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = name.isNotBlank(),
                    onClick = {
                        val slug = name.lowercase()
                            .replace(Regex("[^a-z0-9]+"), "-") +
                            "-" + (System.currentTimeMillis() % 100000)
                        actors = actors + if (kind == "agent") {
                            val account = actors.first {
                                it.kind == "account"
                            }
                            Actor("agent-$slug", name,
                                role.ifEmpty { "Anggota tim" },
                                "agent", account.id, persona)
                        } else {
                            Actor(slug, name,
                                role.ifEmpty { "Anggota" },
                                "account", slug)
                        }
                        save()
                        addKind = null
                    },
                ) { Text("Tambah") }
            },
            dismissButton = {
                TextButton(onClick = { addKind = null }) {
                    Text("Batal")
                }
            },
        )
    }
}

private fun loadActors(
    prefs: android.content.SharedPreferences,
): List<Actor> {
    val raw = prefs.getString("actors", null)
    if (raw != null) {
        runCatching {
            val array = JSONArray(raw)
            return List(array.length()) { i ->
                val o = array.getJSONObject(i)
                Actor(o.getString("id"), o.getString("name"),
                    o.getString("role"), o.getString("kind"),
                    o.getString("accountId"),
                    o.optString("persona"))
            }
        }
    }
    return listOf(
        Actor("scout", "Scout", "Koordinator", "account", "scout"),
        Actor("agent-arsitek", "Arsitek", "Desain & arsitektur",
            "agent", "scout", "Fokus rancangan dan keputusan desain."),
        Actor("agent-engineer", "Engineer", "Implementasi",
            "agent", "scout", "Fokus menulis dan memperbaiki kode."),
        Actor("agent-qa", "QA", "Pengujian",
            "agent", "scout", "Fokus menguji dan mencari bug."),
    )
}

private fun loadMessages(
    prefs: android.content.SharedPreferences,
): List<GroupMessage> {
    val raw = prefs.getString("messages", null) ?: return emptyList()
    return runCatching {
        val array = JSONArray(raw)
        List(array.length()) { i ->
            val o = array.getJSONObject(i)
            GroupMessage(o.getString("from"), o.getString("text"))
        }
    }.getOrDefault(emptyList())
}
