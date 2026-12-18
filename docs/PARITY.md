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
| Foto akun mengikuti avatar Muse otomatis | ✓ | △ | △ | △ | Android/desktop: foto akun diatur manual/di jendela akun; scrape avatar otomatis belum sekuat iOS |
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

Build GitHub Actions saat ini ditolak sebelum job mulai karena
billing/spending limit akun, jadi paritas di atas adalah paritas
kode ter-push, belum bukti build hijau per platform. Begitu
billing beres, satu run terbaru (run lama otomatis dibatalkan
oleh concurrency) harus membuktikan DMG/EXE/IPA/APK hijau;
error kompilasi per platform diperbaiki lalu push ulang.
