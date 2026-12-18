// Muse Group desktop — Rust + Tauri 2.
// Tiap akun Muse asli = jendela muse.ai dengan data
// directory sesi terpisah; agent berbagi folder akunnya.
// Relay v2 setara iOS: parkir side chat, snapshot baris,
// isi composer terverifikasi, tombol kirim dulu, panen
// beda himpunan. Pemilik login sendiri.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::collections::{HashMap, HashSet};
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
    'article,[data-message-author-role],' +
    '[class*="message"],[class*="bubble"]');
  let texts = [...nodes]
    .map(n => (n.innerText || '').trim())
    .filter(s => s.length > 0);
  texts = texts.filter((s, i) =>
    !texts.some((o, j) => j !== i && s.length > o.length &&
      s.includes(o)));
  if (texts.length < 2) {
    texts = (root.innerText || '').split('\n')
      .map(s => s.trim()).filter(s => s.length > 1);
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

#[tauri::command]
async fn open_actor(app: AppHandle, actor_id: String,
                    account_id: String, title: String,
                    url: Option<String>)
    -> Result<(), String> {
    let label = actor_label(&actor_id);
    let target = url.clone()
        .unwrap_or_else(|| "https://muse.ai/".into());
    if let Some(window) = app.get_webview_window(&label) {
        let _ = window.show();
        let _ = window.set_focus();
        if url.is_some() {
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
                   account_id: String, title: String)
    -> Result<String, String> {
    open_actor(app.clone(), actor_id.clone(), account_id,
               title, None).await?;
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
                    attachment: Option<serde_json::Value>)
    -> Result<String, String> {
    // Gerbang parkir: tidak pernah ke obrolan utama.
    let parsed: tauri::Url = parked_url.parse()
        .map_err(|_| "URL parkir tidak valid".to_string())?;
    if parsed.path() == "/" || parsed.path().is_empty() {
        return Err("belum diparkir di side chat".into());
    }
    open_actor(app.clone(), actor_id.clone(),
               account_id.clone(), title.clone(),
               Some(parked_url.clone())).await?;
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
    let before: HashSet<String> = state.rows.lock().unwrap()
        .get(&actor_id).cloned().unwrap_or_default()
        .into_iter().collect();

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
        let fresh: Vec<&String> = rows.iter()
            .filter(|r| !before.contains(*r)
                && !r.contains("[Muse Group"))
            .collect();
        if let Some(candidate) = fresh.last() {
            if *candidate == &last {
                stable += 1;
                if stable >= 2 {
                    return Ok(last);
                }
            } else {
                stable = 0;
                last = (*candidate).clone();
            }
        }
    }
    if last.is_empty() {
        Err("balasan tidak terpanen".into())
    } else {
        Ok(last)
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
