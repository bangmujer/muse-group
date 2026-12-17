# Muse Group macOS (Rust + Tauri)

Versi macOS ditulis **Rust** memakai Tauri 2 + WKWebView
(bawaan macOS), bukan Electron — jauh lebih ringan.
Kode Rust dan UI-nya sama dengan versi Windows.

- Tiap akun = jendela WKWebView muse.ai dengan **data
  directory sesi terpisah** per akun. Agent dalam 1 akun
  berbagi data directory akunnya, jendelanya sendiri.
- Pemilik akun login sendiri; aplikasi tidak melihat password.
- Chat grup @nama/@all, router anti-loop, Panduan (Guide).

Jalankan (di Mac, perlu Rust): `cargo tauri dev`
Build DMG: `cargo tauri build`
