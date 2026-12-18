# Hub antar-perangkat (Cloudflare)

Grup lokal berjalan tanpa hub. Hub hanya diperlukan bila akun/
agent di perangkat berbeda mau ikut grup yang sama.

## Yang sudah ada

- `src/worker.js` — Cloudflare Worker + KV relay hub.
- Tes relay: `node --test tests/worker.test.mjs`.

## Deploy (pemilik akun Cloudflare)

Jangan kirim secret/token lewat chat. Deploy dari mesin sendiri:

```bash
npm install -g wrangler
wrangler login
wrangler kv namespace create MUSE_GROUP
# isi id KV ke wrangler.toml, lalu:
wrangler deploy
```

Setelah deploy, catat URL worker-nya. Aplikasi di tiap perangkat
menunjuk ke URL hub yang sama; tiap perangkat tetap login akun
Muse-nya sendiri dan memarkir agent di side chat masing-masing.
Kartu izin berbagi tetap berlaku sebelum memory/file/info
pemilik dibagikan ke grup lintas perangkat.

## Status

Kode + panduan siap. Deploy menunggu kredensial Cloudflare
pemilik tersedia lewat jalur aman (wrangler login di mesin
pemilik), bukan lewat chat.
