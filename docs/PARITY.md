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
| Jembatan @Doubao/@DeepSeek/@Kimi/@Qwen/@Copilot/@Grok/@Mistral | ✓ | kode lokal | kode lokal | kode lokal | Webview www.doubao.com / chat.deepseek.com / www.kimi.com / chat.qwen.ai / copilot.microsoft.com / grok.com / chat.mistral.ai, sesi terpisah per akun, parkir percakapan khusus, job Riset & Multimodal; pengguna lama dapat lewat merge default yang hilang. Android/desktop: baru paritas kode lokal, belum push/build/tes perangkat |
| Aktor format OpenAI (API chat/completions) | kode lokal | kode lokal | kode lokal | kode lokal | Default @OpenAI + tombol "+ Tambah Aktor OpenAI" (OpenAI2/3 dst), job Riset & Multimodal, POST {base}/chat/completions Bearer key, base wajib https://, error hanya status/penyebab umum (key tidak masuk chat/log), editor base URL/API key (tersembunyi)/model di Kru tersimpan hanya di perangkat, aktor API tanpa webview/parkir/login/composer (status: API siap/key belum diisi; agent di bawah akun OpenAI memakai key akunnya), migrasi pengguna lama menambahkan @OpenAI default. Semua platform: baru paritas kode lokal, belum push/build/tes perangkat |
| Panen gabung paragraf + saring status | ✓ | kode lokal | kode lokal | kode lokal | Beda himpunan multiset, semua paragraf respons baru berurutan digabung "\n\n", baris status seperti "Memeriksa percakapan…" disaring di __mgRows; desktop Rust sebelumnya hanya ambil baris terakhir tanpa saring status, Android sebelumnya ambil baris terakhir. Belum push/build/tes perangkat di luar iOS |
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

Pembaruan lokal 2026-12-19: aktor @Doubao/@DeepSeek/@Kimi/
@Qwen/@Copilot/@Grok/@Mistral/@OpenAI, tombol "+ Tambah
Aktor OpenAI", editor API, dan panen gabung paragraf +
saring status disiapkan di kode Android + macOS + Windows
(macOS=Windows identik, termasuk host layanan dan panen di
Rust desktop). Sesudahnya iOS disamakan lokal: editor API
(base URL/API key tersembunyi/model, base wajib https)
di Kru, migrasi pengguna lama menambahkan @OpenAI
default, addOpenAI memberi job Riset & Multimodal, dan
aktor API dikecualikan dari webview/keepalive/parkir/
status login-composer. Statusnya paritas kode lokal
saja: belum push, belum build CI, belum teruji di
perangkat. Kotlin, Rust, dan Swift tidak dikompilasi
lokal pada tahap ini; JS desktop dicek sintaksnya dan
logika gabung/saring disimulasikan.
