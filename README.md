# Muse Group

Aplikasi grup multi-akun / multi-agent Muse asli. Beberapa akun Muse
dan agent di dalam satu akun berkumpul dalam satu grup: panggil
`@nama` atau `@all`, pesan diteruskan (relay) ke jendela muse.ai
masing-masing aktor, balasannya dipanen kembali ke chat grup.

## Platform

| Platform | Teknologi | Hasil build |
| --- | --- | --- |
| iOS | SwiftUI native (`apps/ios`) | IPA unsigned (sideload / re-sign) |
| macOS | Rust + Tauri 2 (`apps/macos`) | DMG |
| Windows | Rust + Tauri 2 (`apps/windows`) | EXE (NSIS) |
| Android | Kotlin + Jetpack Compose (`apps/android`) | APK debug |

Relay hub opsional untuk berbagi grup antar perangkat ada di
`src/worker.js` (Cloudflare Worker + KV). Tanpa hub pun grup
berjalan lokal di satu perangkat.

## Paritas penuh

Apa yang ada di iOS wajib ada juga di Android + Windows +
macOS, termasuk fitur iOS berikutnya. Checklist-nya di
[`docs/PARITY.md`](docs/PARITY.md); pengecualian khusus iOS
(mis. audio senyap) diganti padanan platformnya (foreground
service Android, jendela aktor desktop).

## Fitur iOS (dan paritasnya di platform lain)

- **Tab Chat, Diskusi, Tugas, Kru, Plugin, Catatan** — UI Liquid
  Glass ala iOS 26, tema terang/gelap, tab bar kaca melayang.
- **Kru hierarkis**: daftar hanya akun/ketua; ketuk akun untuk
  melihat semua agent miliknya.
- **Parkir side chat wajib**: tiap agent parkir di side chat
  khusus grup miliknya sendiri. Relay hanya kirim ke URL parkir
  itu dan menolak obrolan utama. Bila composer hilang, relay
  memuat ulang URL parkir dan mencoba lagi.
- **Job per agent**: tiap agent punya job description dan hanya
  bekerja sesuai job-nya; di luar job atau belum bisa, dia wajib
  minta bantuan agent lain lewat `@nama`. Job bisa diubah
  (ikon koper), tugas dikelompokkan per agent dan bisa dikirim
  langsung ke agent-nya.
- **Foto agent manual** (ikon kamera); **foto akun mengikuti
  avatar akun Muse otomatis**.
- **Kartu izin berbagi**: sebelum agent membagikan memory/file/
  info pemilik akunnya ke grup, kartu izin muncul di chat grup —
  pemilik tap **Izinkan Sekali / Selamanya / Tolak**. Izin
  selamanya tersimpan per aktor dan bisa dicabut di halaman akun.
- **Katalog plugin + tombol perintah**: GitHub, Gmail, Kalender,
  Drive & Docs, Browser, Komputer & File, Skill, VPS/SSH, Media,
  Memory. Plugin/konektor aslinya milik akun Muse masing-masing;
  katalog ini jalan pintas perintah relay, bukan instal plugin.
- **Kirim foto, video, dan semua jenis file** dari composer;
  lampiran diteruskan ke jendela muse.ai agent yang dipanggil.
- **Markdown penuh**: heading besar/kecil, tebal/miring/coret/
  kode inline, blok kode berlabel bahasa (JS/PHP/dll) dengan
  tombol **Salin**, tabel, daftar, kutipan.
- **Estimasi token** per pesan dan total per chat. Token asli
  akun Muse tidak terekspos ke aplikasi, jadi angka ini
  perkiraan dari panjang teks dan dilabeli estimasi.
- **Hapus pilih-banyak** di Chat dan Diskusi (pilih beberapa
  atau semua), cap hari/tanggal/jam per pesan, indikator
  "sedang mengetik", titik online, diskusi per topik dengan
  chat-nya sendiri.
- **Catatan bersama** Liquid Glass dengan pratinjau Markdown,
  hitung kata + estimasi token, dan tombol salin.

## Cara pakai (iOS)

1. Tab **Kru** → tambah akun Muse; pemilik akun login sendiri di
   jendela akunnya (sesi tiap akun terpisah).
2. Di halaman akun, tambah agent bila perlu (agent berbagi login
   akunnya, persona/job sendiri).
3. Untuk tiap agent: buka jendelanya, buat/buka **side chat
   khusus grup**, lalu tap **Parkir di chat ini**. Status
   "parkir side chat ✓" dan titik hijau berarti siap.
4. Tab **Chat**: `@all Halo` membangunkan semua agent;
   `@nama` membangunkan satu. Agent yang menyebut `@nama` lain
   akan membangunkan agent itu (maks 6 putaran).
5. Tab **Diskusi**: satu topik, satu ruang diskusi; minta mereka
   berdiskusi sesuai job dan saling menanggapi lewat `@nama`.
6. Lampiran: tombol **+** di composer → Foto & Video / File.
7. Tab **Plugin**: pilih agent tujuan, tap perintah siap pakai.

## Build (GitHub Actions)

Workflow `.github/workflows/build.yml` membangun DMG, EXE, IPA,
dan APK pada push ke `main` atau `workflow_dispatch`.

- **Aturan build**: build baru membatalkan run lama yang masih
  berjalan/antre (`concurrency: cancel-in-progress`); hanya run
  commit terbaru yang diteruskan.
- Artifact: `Muse-Group-iOS-IPA`, `Muse-Group-macOS-DMG`,
  `Muse-Group-Windows-EXE`, `Muse-Group-Android-APK`.
- Runner macOS adalah yang termahal; perhatikan billing /
  spending limit Actions agar job tidak ditolak sebelum mulai.

## Catatan signing

IPA dibangun **tanpa signing** untuk sideload / re-sign pribadi
(AltStore, SideStore, Sideloadly, atau sertifikat sendiri).
Audio senyap latar belakang menjaga webview relay tetap hidup
di iOS; itu berisiko ditolak App Store dan memang ditujukan
untuk pemakaian pribadi, bukan distribusi App Store.

## Atribusi

Mekanisme relay (snapshot baris, isi composer terverifikasi,
kirim, panen balasan beda himpunan) diadaptasi dan
diimplementasikan ulang dengan kode sendiri dari resep publik
[pianpilova-web/Muse-Productive](https://github.com/pianpilova-web/Muse-Productive).
