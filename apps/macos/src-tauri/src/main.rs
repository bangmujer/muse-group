// Muse Group desktop — Rust + Tauri 2.
// Tiap akun asli = jendela layanannya (muse.ai,
// gemini.google.com, www.doubao.com, chat.deepseek.com,
// www.kimi.com, chat.qwen.ai, copilot.microsoft.com,
// grok.com, chat.mistral.ai) dengan data directory sesi
// terpisah; agent berbagi folder akunnya.
// Relay v2 setara iOS: parkir side chat, snapshot baris,
// isi composer terverifikasi, tombol kirim dulu, panen
// beda himpunan. Pemilik login sendiri.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::collections::HashMap;
use std::sync::Mutex;
use tauri::{AppHandle, Listener, Manager, WebviewUrl,
            WebviewWindowBuilder};

#[derive(Default)]
struct RelayState {
    rows: Mutex<HashMap<String, Vec<String>>>,
    diag: Mutex<HashMap<String, String>>,
    urls: Mutex<HashMap<String, String>>,
    values: Mutex<HashMap<String, String>>,
}

fn actor_label(actor_id: &str) -> String {
    format!("actor-{}", actor_id)
}

const RELAY_SCRIPT: &str = r##"// Inti relay Muse Group — mekanisme diadaptasi dari resep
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
"##;

fn emit_js(actor_id: &str, kind: &str, expr: &str) -> String {
    format!(
        "window.__TAURI__ && window.__TAURI__.event.emit(\
         'mg-relay', {{ actor: {:?}, kind: {:?}, \
         value: ({}) }})",
        actor_id, kind, expr)
}

/// Host webview layanan aktor (persis iOS). "openai"
/// tidak punya webview (UI menangani lewat API), jadi
/// tidak pernah sampai sini; selain daftar ini muse.ai
/// (bawaan, termasuk UI lama tanpa parameter service).
fn service_host(service: Option<&str>) -> &'static str {
    match service {
        Some("gemini") => "gemini.google.com",
        Some("doubao") => "www.doubao.com",
        Some("deepseek") => "chat.deepseek.com",
        Some("kimi") => "www.kimi.com",
        Some("qwen") => "chat.qwen.ai",
        Some("copilot") => "copilot.microsoft.com",
        Some("grok") => "grok.com",
        Some("mistral") => "chat.mistral.ai",
        _ => "muse.ai",
    }
}

/// Baris baru sesudah pesan terkirim, beda himpunan
/// multiset terhadap snapshot sebelum kirim; semua
/// paragraf respons baru yang berurutan digabung
/// (Gemini dll memecah balasan per paragraf) — persis
/// newReply iOS. Baris status ("Memeriksa percakapan…"
/// dll) sudah disaring di __mgRows.
fn new_reply(before: &[String], after: &[String])
    -> Option<String> {
    let mut pool: Vec<&String> = before.iter().collect();
    let mut fresh: Vec<&String> = Vec::new();
    for row in after {
        if let Some(idx) = pool.iter().position(|r| *r == row) {
            pool.remove(idx);
        } else {
            fresh.push(row);
        }
    }
    let probe = "[Muse Group";
    let sent_idx = fresh.iter()
        .position(|r| r.contains(probe));
    match sent_idx {
        // Cadangan: baris baru terakhir yang bukan
        // potongan pesan terkirim. Tetap deduplikasi:
        // satu baris panen bisa memuat blok dobel.
        None => fresh.iter().rev()
            .find(|r| r.chars().count() > 1
                && !r.contains(probe))
            .map(|r| dedupe_reply(r)),
        Some(idx) => {
            let candidates: Vec<&str> = fresh[idx + 1..]
                .iter()
                .filter(|r| r.chars().count() > 1
                    && !r.contains(probe))
                .map(|r| r.as_str())
                .collect();
            if candidates.is_empty() {
                None
            } else {
                Some(dedupe_reply(&candidates.join("\n\n")))
            }
        }
    }
}


/// DOM sebagian layanan memuat balasan yang sama dua
/// kali (node bersarang sama panjang lolos saring
/// superset __mgRows). Polanya tidak selalu paruh ==
/// paruh: bisa ada baris pembuka/status di antara dua
/// salinan, atau pembuka ikut dobel sebelum isi dobel
/// (kasus @Akademik). Runtuhkan salinan kedua dari
/// blok paragraf ternormalisasi yang sama dan berdekatan
/// (jeda maks 3 paragraf); pengulangan jauh dan
/// paragraf pendek yang sah tidak disentuh — persis
/// dedupeReply iOS.
fn dedupe_reply(text: &str) -> String {
    fn norm(s: &str) -> String {
        s.replace(['“', '”'], "\"")
            .replace(['‘', '’'], "'")
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .to_lowercase()
    }
    let mut parts: Vec<String> = text
        .split("\n\n")
        .map(|p| p.trim().to_string())
        .filter(|p| !p.is_empty())
        .collect();
    while parts.len() >= 2 {
        let norms: Vec<String> =
            parts.iter().map(|p| norm(p)).collect();
        // (panjang blok, jeda, indeks salinan kedua)
        let mut best: Option<(usize, usize, usize)> =
            None;
        for first in 0..parts.len() {
            for len in 1..=(parts.len() - first) {
                let block = &norms[first..first + len];
                // Paragraf tunggal pendek persis
                // berurutan (pembuka @Akademik dobel)
                // juga diruntuhkan; berjeda wajib >=40.
                if len > 1 && block.iter()
                    .map(|p| p.chars().count())
                    .sum::<usize>() < 40 {
                    continue;
                }
                let lo = first + len;
                let hi = (parts.len() - len).min(lo + 3);
                if hi < lo {
                    continue;
                }
                for second in lo..=hi {
                    if &norms[second..second + len]
                        != block
                        || (len == 1 && second != lo
                            && block[0].chars().count()
                                < 40) {
                        continue;
                    }
                    let gap = second - lo;
                    let better = match best {
                        None => true,
                        Some((bl, bg, _)) => {
                            len > bl ||
                                (len == bl && gap < bg)
                        }
                    };
                    if better {
                        best = Some((len, gap, second));
                    }
                }
            }
        }
        match best {
            None => break,
            Some((len, _, second)) => {
                let _ = parts
                    .drain(second..second + len)
                    .count();
            }
        }
    }
    parts.join("\n\n")
}

#[tauri::command]
async fn open_actor(app: AppHandle, actor_id: String,
                    account_id: String, title: String,
                    url: Option<String>,
                    service: Option<String>)
    -> Result<(), String> {
    let label = actor_label(&actor_id);
    // URL awal (parkir/terakhir) hanya diterima bila
    // host-nya sesuai layanan aktor; selain itu buka
    // home layanan (gemini.google.com / muse.ai).
    let host = service_host(service.as_deref());
    let valid_url = url.filter(|u| {
        u.parse::<tauri::Url>()
            .map(|p| p.host_str() == Some(host))
            .unwrap_or(false)
    });
    let target = valid_url.clone()
        .unwrap_or_else(|| format!("https://{host}/"));
    if let Some(window) = app.get_webview_window(&label) {
        let _ = window.show();
        let _ = window.set_focus();
        if valid_url.is_some() {
            let quoted = serde_json::to_string(&target)
                .map_err(|e| e.to_string())?;
            let _ = window.eval(format!(
                "if(location.href!=={quoted})\
                 location.href={quoted}"));
        }
        return Ok(());
    }
    let data_dir = app.path().app_data_dir()
        .map_err(|e| e.to_string())?
        .join("sessions").join(&account_id);
    std::fs::create_dir_all(&data_dir)
        .map_err(|e| e.to_string())?;
    WebviewWindowBuilder::new(
        &app, &label,
        WebviewUrl::External(target.parse()
            .map_err(|_| "URL tidak valid".to_string())?))
        .title(title)
        .inner_size(900.0, 760.0)
        .data_directory(data_dir)
        .initialization_script(RELAY_SCRIPT)
        .build()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
async fn actor_url(app: AppHandle, actor_id: String,
                   account_id: String, title: String,
                   service: Option<String>)
    -> Result<String, String> {
    open_actor(app.clone(), actor_id.clone(), account_id,
               title, None, service).await?;
    let window = app.get_webview_window(
        &actor_label(&actor_id))
        .ok_or("jendela aktor tidak ada")?;
    let _ = window.eval(emit_js(
        &actor_id, "url", "location.href"));
    sleep_ms(400).await;
    Ok(app.state::<RelayState>().urls.lock().unwrap()
        .get(&actor_id).cloned().unwrap_or_default())
}

async fn sleep_ms(ms: u64) {
    tauri::async_runtime::spawn(async move {
        std::thread::sleep(
            std::time::Duration::from_millis(ms));
    }).await.ok();
}

#[tauri::command]
async fn relay_send(app: AppHandle, actor_id: String,
                    account_id: String, title: String,
                    text: String, parked_url: String,
                    service: Option<String>,
                    attachment: Option<serde_json::Value>)
    -> Result<String, String> {
    // Gerbang parkir: tidak pernah ke obrolan utama.
    let parsed: tauri::Url = parked_url.parse()
        .map_err(|_| "URL parkir tidak valid".to_string())?;
    if parsed.host_str()
        != Some(service_host(service.as_deref())) {
        return Err(
            "URL parkir bukan host layanan aktor ini"
                .into());
    }
    if parsed.path() == "/" || parsed.path().is_empty() {
        return Err("belum diparkir di side chat".into());
    }
    open_actor(app.clone(), actor_id.clone(),
               account_id.clone(), title.clone(),
               Some(parked_url.clone()), service).await?;
    let window = app.get_webview_window(
        &actor_label(&actor_id))
        .ok_or("jendela aktor tidak ada")?;
    let state = app.state::<RelayState>();
    sleep_ms(1500).await;
    let _ = window.eval(RELAY_SCRIPT.to_string());
    sleep_ms(500).await;

    // Snapshot baris sebelum kirim.
    let _ = window.eval(emit_js(
        &actor_id, "rows",
        "JSON.stringify(window.__mgRows ? \
         window.__mgRows() : [])"));
    sleep_ms(500).await;
    let before: Vec<String> = state.rows.lock().unwrap()
        .get(&actor_id).cloned().unwrap_or_default();

    // Isi terverifikasi, muat ulang parkir bila gagal.
    let quoted = serde_json::to_string(&text)
        .map_err(|e| e.to_string())?;
    let mut diag = String::new();
    let mut filled = false;
    for attempt in 0..4 {
        if attempt == 1 {
            let q = serde_json::to_string(&parked_url)
                .map_err(|e| e.to_string())?;
            let _ = window.eval(format!(
                "location.href={q}"));
            sleep_ms(3500).await;
            let _ = window.eval(RELAY_SCRIPT.to_string());
            sleep_ms(800).await;
        }
        state.diag.lock().unwrap().remove(&actor_id);
        let _ = window.eval(format!(
            "(async()=>{{ const r = window.__mgFill ? \
             await window.__mgFill({quoted}) : \
             '{{\\\"ok\\\":false}}'; \
             window.__TAURI__.event.emit('mg-relay', \
             {{actor:{:?},kind:'diag',value:r}}); }})()",
            actor_id));
        for _ in 0..20 {
            sleep_ms(500).await;
            if let Some(d) = state.diag.lock().unwrap()
                .get(&actor_id).cloned() {
                diag = d;
                break;
            }
        }
        if diag.contains("\"ok\":true") {
            filled = true;
            break;
        }
    }
    if !filled {
        return Err(format!(
            "isi kolom tidak terverifikasi {diag}"));
    }

    // Lampiran foto/video/file bila ada.
    if let Some(att) = attachment {
        let name = att["name"].as_str().unwrap_or("file");
        let mime = att["mime"].as_str()
            .unwrap_or("application/octet-stream");
        let b64 = att["b64"].as_str().unwrap_or("");
        state.diag.lock().unwrap().remove(&actor_id);
        let _ = window.eval(format!(
            "(async()=>{{ const r = window.__mgAttach ? \
             await window.__mgAttach({:?},{:?},{:?}) : \
             'no-input'; \
             window.__TAURI__.event.emit('mg-relay', \
             {{actor:{:?},kind:'diag',value:r}}); }})()",
            name, mime, b64, actor_id));
        let mut attached = String::new();
        for _ in 0..20 {
            sleep_ms(500).await;
            if let Some(d) = state.diag.lock().unwrap()
                .get(&actor_id).cloned() {
                attached = d;
                break;
            }
        }
        if attached != "attached" {
            return Err(format!(
                "lampiran gagal ditempel ({attached})"));
        }
        sleep_ms(1500).await;
    }

    // Tombol kirim dulu, Enter cadangan, verifikasi kosong.
    for mode in ["__mgClickSend", "__mgEnter",
                 "__mgClickSend"] {
        let _ = window.eval(format!(
            "window.{mode} && window.{mode}()"));
        sleep_ms(1200).await;
        let _ = window.eval(emit_js(
            &actor_id, "value",
            "window.__mgInputValue ? \
             window.__mgInputValue() : ''"));
        sleep_ms(400).await;
        let value = state.values.lock().unwrap()
            .get(&actor_id).cloned().unwrap_or_default();
        if !value.contains("[Muse Group") {
            break;
        }
    }

    // Panen beda himpunan, tunggu stabil.
    let mut last = String::new();
    let mut stable = 0;
    for _ in 0..90 {
        sleep_ms(2000).await;
        let _ = window.eval(emit_js(
            &actor_id, "rows",
            "JSON.stringify(window.__mgRows ? \
             window.__mgRows() : [])"));
        sleep_ms(400).await;
        let rows = state.rows.lock().unwrap()
            .get(&actor_id).cloned().unwrap_or_default();
        if let Some(candidate) = new_reply(&before, &rows) {
            // Selama tombol stop/generating masih
            // aktif, balasan belum final walau teks
            // jeda lebih lama dari ambang stabil.
            state.values.lock().unwrap()
                .insert(actor_id.clone(), String::new());
            let _ = window.eval(emit_js(
                &actor_id, "value",
                "String(window.__mgBusy ? \
                 window.__mgBusy() : false)"));
            sleep_ms(400).await;
            let busy_now = state.values.lock().unwrap()
                .get(&actor_id).map(|v| v == "true")
                .unwrap_or(false);
            if busy_now {
                stable = 0;
                last = candidate;
                continue;
            }
            if candidate == last {
                stable += 1;
                if stable >= 2 {
                    return Ok(last);
                }
            } else {
                stable = 0;
                last = candidate;
            }
        }
    }
    if last.is_empty() {
        Err("balasan tidak terpanen".into())
    } else {
        Ok(last + "\n\n[balasan mungkin terpotong: \
            timeout panen, cek jendela aktor]")
    }
}

fn main() {
    tauri::Builder::default()
        .manage(RelayState::default())
        .setup(|app| {
            let handle = app.handle().clone();
            app.listen("mg-relay", move |event| {
                if let Ok(value) = serde_json::from_str::<
                    serde_json::Value>(event.payload()) {
                    let actor = value["actor"].as_str()
                        .unwrap_or("").to_string();
                    let kind = value["kind"].as_str()
                        .unwrap_or("");
                    let text = value["value"].as_str()
                        .unwrap_or("").to_string();
                    let state = handle.state::<RelayState>();
                    match kind {
                        "rows" => {
                            let rows: Vec<String> =
                                serde_json::from_str(&text)
                                    .unwrap_or_default();
                            state.rows.lock().unwrap()
                                .insert(actor, rows);
                        }
                        "diag" => {
                            state.diag.lock().unwrap()
                                .insert(actor, text);
                        }
                        "url" => {
                            state.urls.lock().unwrap()
                                .insert(actor, text);
                        }
                        "value" => {
                            state.values.lock().unwrap()
                                .insert(actor, text);
                        }
                        _ => {}
                    }
                }
            });
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            open_actor, actor_url, relay_send])
        .run(tauri::generate_context!())
        .expect("gagal menjalankan Muse Group");
}
