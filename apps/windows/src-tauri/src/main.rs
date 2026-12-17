// Muse Group Windows — Rust + Tauri 2 + WebView2.
// Tiap akun Muse asli = jendela WebView2 muse.ai dengan data
// directory sesi terpisah. Agent dalam 1 akun berbagi data
// directory akunnya. Pemilik login sendiri; aplikasi tidak
// pernah melihat password.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::collections::HashMap;
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, Listener, Manager, WebviewUrl,
            WebviewWindowBuilder};

#[derive(Default)]
struct RelayState {
    /// Balasan terakhir yang dipanen per aktor.
    replies: Mutex<HashMap<String, String>>,
}

fn actor_label(actor_id: &str) -> String {
    format!("actor-{}", actor_id)
}

/// Buka (atau fokuskan) jendela muse.ai untuk akun/agent.
/// `account_id` menentukan folder sesi: agent memakai folder
/// akun pemiliknya, jadi login cukup sekali.
#[tauri::command]
async fn open_actor(app: AppHandle, actor_id: String,
                    account_id: String, title: String)
    -> Result<(), String> {
    let label = actor_label(&actor_id);
    if let Some(window) = app.get_webview_window(&label) {
        let _ = window.show();
        let _ = window.set_focus();
        return Ok(());
    }
    let data_dir = app.path().app_data_dir()
        .map_err(|e| e.to_string())?
        .join("sessions").join(&account_id);
    std::fs::create_dir_all(&data_dir)
        .map_err(|e| e.to_string())?;
    WebviewWindowBuilder::new(
        &app, &label,
        WebviewUrl::External(
            "https://muse.ai/".parse().unwrap()))
        .title(title)
        .inner_size(900.0, 760.0)
        .data_directory(data_dir)
        .initialization_script(HARVEST_SCRIPT)
        .build()
        .map_err(|e| e.to_string())?;
    Ok(())
}

/// Script yang disuntikkan ke halaman muse.ai: memanen balasan
/// asisten terakhir dan melaporkannya ke Rust lewat event.
const HARVEST_SCRIPT: &str = r#"
window.__mgHarvest = () => {
  const nodes = document.querySelectorAll(
    '[data-message-author-role="assistant"],' +
    '.assistant-message, article');
  const last = nodes[nodes.length - 1];
  return last ? last.innerText.trim() : '';
};
window.__mgSend = (text) => {
  const input = document.querySelector(
    'textarea,[contenteditable=true]');
  if (!input) return false;
  input.focus();
  document.execCommand('selectAll', false, null);
  document.execCommand('insertText', false, text);
  const buttons = [...document.querySelectorAll('button')];
  const send = buttons.find(b =>
    /send|kirim/i.test(b.getAttribute('aria-label') || ''))
    || buttons[buttons.length - 1];
  if (send) send.click();
  return true;
};
"#;

/// Antar pesan ke chat aktor, tunggu balasan baru yang stabil.
#[tauri::command]
async fn relay_send(app: AppHandle, actor_id: String,
                    account_id: String, title: String,
                    text: String) -> Result<String, String> {
    open_actor(app.clone(), actor_id.clone(), account_id, title)
        .await?;
    let label = actor_label(&actor_id);
    let window = app.get_webview_window(&label)
        .ok_or("jendela aktor tidak ada")?;
    let state = app.state::<RelayState>();
    let before = state.replies.lock().unwrap()
        .get(&actor_id).cloned().unwrap_or_default();

    // Minta halaman melaporkan balasan saat ini, lalu kirim.
    let quoted = serde_json::to_string(&text)
        .map_err(|e| e.to_string())?;
    window.eval(format!(
        "window.__mgSend && window.__mgSend({quoted})"))
        .map_err(|e| e.to_string())?;

    // Panen berkala sampai balasan berubah dan stabil.
    let mut last = before.clone();
    let mut stable = 0;
    for _ in 0..60 {
        tokio_sleep(2000).await;
        window.eval(format!(
            "window.__TAURI__ && window.__TAURI__.event.emit(\
             'mg-harvest', {{ actor: {:?}, \
             text: window.__mgHarvest ? window.__mgHarvest() : '' }})",
            actor_id))
            .map_err(|e| e.to_string())?;
        tokio_sleep(300).await;
        let now = state.replies.lock().unwrap()
            .get(&actor_id).cloned().unwrap_or_default();
        if !now.is_empty() && now != before {
            if now == last {
                stable += 1;
                if stable >= 2 { return Ok(now); }
            } else {
                stable = 0;
                last = now;
            }
        }
    }
    if last != before { Ok(last) } else { Ok(String::new()) }
}

async fn tokio_sleep(ms: u64) {
    // Hindari dependensi tokio langsung; Tauri memakai runtime-nya.
    tauri::async_runtime::spawn(async move {
        std::thread::sleep(std::time::Duration::from_millis(ms));
    }).await.ok();
}

fn main() {
    tauri::Builder::default()
        .manage(RelayState::default())
        .setup(|app| {
            let handle = app.handle().clone();
            app.listen("mg-harvest", move |event| {
                if let Ok(value) = serde_json::from_str::<
                    serde_json::Value>(event.payload()) {
                    if let (Some(actor), Some(text)) = (
                        value["actor"].as_str(),
                        value["text"].as_str()) {
                        let state = handle.state::<RelayState>();
                        state.replies.lock().unwrap()
                            .insert(actor.to_string(),
                                    text.to_string());
                    }
                }
            });
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            open_actor, relay_send])
        .run(tauri::generate_context!())
        .expect("gagal menjalankan Muse Group");
}
