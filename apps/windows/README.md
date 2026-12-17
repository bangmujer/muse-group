# Muse Group Windows (Rust + Tauri)

Versi Windows ditulis **Rust** memakai Tauri 2 + WebView2
(bawaan Windows), bukan Electron — jauh lebih ringan.

- Tiap akun = jendela WebView2 muse.ai dengan **data directory
  sesi terpisah** per akun. Agent dalam 1 akun berbagi data
  directory akunnya, jendelanya sendiri.
- Pemilik akun login sendiri; aplikasi tidak melihat password.
- Chat grup @nama/@all, router anti-loop, Panduan (Guide).

Jalankan (di Windows, perlu Rust + WebView2):
`cargo tauri dev` · Build installer NSIS: `cargo tauri build`
