# Checklist Paritas Penuh Muse Group

Aturan Bang Mujer (2026-12-18): apa yang ada di iOS wajib ada
juga di Android + Windows + macOS, termasuk fitur iOS
berikutnya. Pengecualian hanya khusus iOS, diganti padanan
platformnya. Setiap fitur baru iOS harus masuk checklist ini
dan dikejar di tiga platform lain pada tahap yang sama.

| Fitur | iOS | Android | Windows | macOS | Catatan |
| --- | --- | --- | --- | --- | --- |
| Tab Chat/Diskusi/Tugas/Kru/Plugin/Catatan | ✓ | ✓ | ✓ | ✓ | |
| Relay v2: snapshot, isi terverifikasi, tombol kirim dulu, panen beda himpunan, antre per akun | ✓ | ✓ | ✓ | ✓ | Inti JS relay sama |
| Parkir side chat persisten + gerbang anti obrolan utama | ✓ | ✓ | ✓ | ✓ | |
| Kalibrasi + status siap + tombol Perbaiki | ✓ | ✓ | ✓ | ✓ | |
| Kru hierarkis akun → agent | ✓ | ✓ | ✓ | ✓ | |
| Job per agent + minta bantuan @nama | ✓ | ✓ | ✓ | ✓ | |
| Foto agent manual | ✓ | ✓ | ✓ | ✓ | |
| Foto akun mengikuti avatar Muse otomatis | dimatikan | △ | △ | △ | Bang Mujer mematikan foto otomatis Scout di iOS (2026-12-18); foto agent manual tetap ada |
| Agent default 11: Arsitek, Engineer, QA, Reverse, Akademik, Travel, Bisnis, Konten, Data, Keuangan, Sehat | ✓ | ✓ | ✓ | ✓ | Pengguna lama dapat lewat merge default yang hilang |
| Sakelar hidup/mati per agent | ✓ | ✓ | ✓ | ✓ | Agent mati tidak dibangunkan @all/@nama, termasuk peserta diskusi |
| Dokumen per agent skill.md/task.md/agents.md | ✓ | ✓ | ✓ | ✓ | Editor di tab Kru; isi disisipkan ke prompt relay agent itu |
| Jembatan @Gemini (akun Google khusus) | ✓ | ✓ | ✓ | ✓ | Webview gemini.google.com sesi terpisah, parkir percakapan khusus; login bisa ditolak Google, relay belum teruji live di semua platform |
| Versi aplikasi 1.0.0 + rilis GitHub otomatis | ✓ | ✓ | ✓ | ✓ | Release `v1.0.<run>` berisi IPA/APK/DMG/EXE |
| Kartu izin sekali/selamanya/tolak + cabut | ✓ | ✓ | ✓ | ✓ | |
| Katalog plugin + tombol perintah | ✓ | ✓ | ✓ | ✓ | Plugin asli milik akun Muse |
| Kirim foto/video/semua file | ✓ | ✓ | ✓ | ✓ | Thumbnail video desktop/Android terbatas |
| Markdown: heading, tebal/miring/coret, blok kode berlabel + Salin, tabel, daftar, kutipan | ✓ | ✓ | ✓ | ✓ | |
| Estimasi token per pesan + total, label estimasi | ✓ | ✓ | ✓ | ✓ | Token asli tidak terekspos |
| Diskusi per topik + peserta forum per topik | ✓ | ✓ | ✓ | ✓ | @all hanya peserta |
| Autocomplete @mention | ✓ | ✓ | ✓ | ✓ | Diskusi: hanya peserta |
| Hapus pilih-banyak Chat/Diskusi | ✓ | ✓ | ✓ | ✓ | |
| Reaksi + balas kutip | ✓ | ✓ | ✓ | ✓ | |
| Keputusan diskusi jadi tugas | ✓ | ✓ | ✓ | ✓ | |
| Tugas per agent + kirim ke agent | ✓ | ✓ | ✓ | ✓ | |
| Catatan Markdown pratinjau/tulis + salin | ✓ | ✓ | ✓ | ✓ | |
| Notifikasi balasan | ✓ | ✓ | ✓ | ✓ | Desktop: Notification API |
| Latar belakang | audio senyap (khusus iOS) | foreground service | jendela aktor tetap hidup | jendela aktor tetap hidup | Padanan platform |
| Hub antar-perangkat Cloudflare | kode+docs | kode+docs | kode+docs | kode+docs | Deploy menunggu wrangler login pemilik, tanpa secret di chat |
| Liquid Glass iOS 26 | ✓ | gaya Material mengikuti | gaya desktop | gaya desktop | Bahasa desain per platform |

## Verifikasi

Repo dibuat publik (2026-12-18) sehingga Actions jalan lagi;
rilis pertama v1.0.52 hijau semua platform. Baris agent
default/sakelar/dokumen/@Gemini untuk Android + Windows +
macOS disiapkan lokal sesudah rilis itu dan baru terbukti
setelah push + run berikutnya hijau (run lama otomatis
dibatalkan oleh concurrency); error kompilasi per platform
diperbaiki lalu push ulang.
