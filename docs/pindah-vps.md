# Pindah VPS (dev)

Domain tetap **`dev.mylelang.id`** (web) dan **`api.dev.mylelang.id`** (API + WebSocket). DNS di Cloudflare, proxy abu-abu (DNS only) sampai HTTPS Caddy berhasil. Tutorial pasang dari nol ada di [README](../README.md). Dokumen ini yang dipakai saat server diganti.

Stack tidak berubah: Ubuntu/Debian, Docker Compose, image di-build di VPS, layout:

```
/opt/mylelang/mylelang-infra
/opt/mylelang/mylelangbackend
/opt/mylelang/mylelangweb
```

Target mesin: 8 GB RAM / 8 vCPU. ClamAV butuh sekitar 2 GB; `bootstrap-vps.sh` menambah swap 4 GB.

## Yang disimpan di laptop

Git tidak menyimpan secret. Yang membuat pindah server cepat adalah salinan di laptop, bukan generate ulang.

| Artefak | Lokasi | Perlakuan saat pindah |
| --- | --- | --- |
| Env aplikasi | `mylelang-infra/env/dev.env` | `scp` ke VPS. Permission `600`. |
| Catatan server | `env/vps.local` (salin dari `env/vps.local.example`) | Isi IP, user SSH, path key. |
| Key SSH ke VPS | `~/.ssh/mylelang-dev-vps` | Public key masuk `authorized_keys` VPS baru. Private key yang sama jadi secret Actions `DEV_SSH_KEY`. |
| Key VPS → GitHub | `~/.ssh/mylelang_deploy` | Salin ke VPS (`~/.ssh/mylelang_deploy`). Public key tetap di akun GitHub, tidak perlu dibuat ulang. |

Password VPS tidak disimpan di repo dan tidak ditempel di chat. Akses berikutnya pakai SSH key.

Isi `env/vps.local` begitu IP baru diketahui, misalnya:

```
PUBLIC_IP=103.10.20.30
SSH_USER=mylelangserver
SSH_PORT=22
SSH_IDENTITY=~/.ssh/mylelang-dev-vps
GITHUB_DEPLOY_KEY=~/.ssh/mylelang_deploy
TAILSCALE_IP=
```

## Yang tidak digenerate ulang

Dari `env/dev.env` yang sudah ada, pertahankan:

- `POSTGRES_PASSWORD` dan `DATABASE_URL` (harus selaras)
- `OBJECT_STORAGE_SECRET_KEY` dan access key MinIO
- empat encryption key dan `TRANSACTION_PIN_PEPPER`
- `GOOGLE_CLIENT_ID` / `NEXT_PUBLIC_GOOGLE_CLIENT_ID` (origin Google tetap `https://dev.mylelang.id`)
- domain dan `NEXT_PUBLIC_*` yang memakai `https://dev.mylelang.id` dan `https://api.dev.mylelang.id`

Satu nilai **wajib ditimpa** di VPS baru sebelum `deploy.sh`:

```env
TAILSCALE_IP=127.0.0.1
```

IP Tailscale VPS lama tidak ada di mesin baru. Kosongkan key ini dan Docker akan mem-publish Postgres serta MinIO ke `0.0.0.0`. Setelah Tailscale terpasang, ganti dengan `tailscale ip -4` (README bagian Tailscale) dan catat angkanya di `env/vps.local`.

## Instalasi bersih

Ini jalur default kalau VPS lama tidak bisa diakses. Database, upload, dan sertifikat mulai kosong. Volume Docker tidak ikut pindah.

1. **SSH key.** Dari laptop: `ssh-keygen -t ed25519 -f ~/.ssh/mylelang-dev-vps`. Public key dipasang lewat panel VPS, atau sekali login lalu tempel ke `~/.ssh/authorized_keys`. Logout/login tidak memakai password lagi.
2. **Git + infra.** Di VPS: `sudo apt-get update && sudo apt-get install -y git`, lalu clone infra ke `/opt/mylelang/mylelang-infra`. URL-nya ikut remote laptop (`git -C mylelang-infra remote -v`). Saat dokumen ini ditulis, origin laptop adalah `github.com/bagawe/mylelang-nfra`. Nama folder di disk tetap `mylelang-infra`.
3. **Bootstrap.** `sudo ./scripts/bootstrap-vps.sh`, lalu logout SSH dan login lagi. Cek `docker ps` tanpa sudo.
4. **GitHub dari VPS.** Kalau `~/.ssh/mylelang_deploy` sudah ada di laptop, salin private key itu ke VPS dan pakai SSH config di README bagian “VPS ↔ GitHub SSH”. Kalau belum ada, buat di VPS, tempel public key ke akun GitHub yang punya akses ketiga repo, lalu **salin private key-nya ke laptop** (`~/.ssh/mylelang_deploy`, mode `600`). Remote ketiga repo harus `git@github.com:bagawe/...`, bukan HTTPS.
5. **Clone app.** `mylelangbackend` dan `mylelangweb`, branch `main`.
6. **Env.** Dari laptop: `scp env/dev.env USER@IP:/opt/mylelang/mylelang-infra/env/dev.env`, lalu `chmod 600`. Set `TAILSCALE_IP=127.0.0.1`.
7. **DNS.** Cloudflare, record A `dev` dan `api.dev` → IP baru, proxy abu-abu. Tunggu `dig +short dev.mylelang.id` dan `dig +short api.dev.mylelang.id` sama dengan IP itu. Baru jalankan deploy, supaya Caddy mendapat sertifikat.
8. **Deploy.** `./scripts/deploy.sh`. ClamAV cold start bisa beberapa menit.
9. **Seed** (hanya DB kosong): `docker compose --env-file env/dev.env run --rm seed`, lalu akun demo kalau perlu (`seed-users` / `./scripts/seed-demo-ready.sh`). Lihat README bagian F.
10. **API key web.** Service client lama tidak ada di database baru. Mint ulang (README bagian G), tulis `API_KEY` di `env/dev.env` **VPS dan laptop**, lalu `./scripts/deploy.sh` sekali lagi.
11. **Cek.** `curl -I https://dev.mylelang.id` dan `curl -s https://api.dev.mylelang.id/api/v1/health/live`.
12. **GitHub Actions.** Di repo backend dan web, perbarui secret `DEV_SSH_HOST` (IP baru), `DEV_SSH_USER`, `DEV_SSH_KEY` (isi private key `mylelang-dev-vps`), `DEV_SSH_PORT`. User itu harus sudah di group `docker`.
13. **Backup.** Cron `scripts/pg-backup.sh` (README bagian I). Dump hanya hidup 7 hari di disk VPS; salin berkala ke luar VPS kalau datanya perlu selamat dari mesin mati.
14. **Tailscale** menyusul kalau Postgres/MinIO perlu dibuka dari laptop. Situs publik tidak menunggu langkah ini. Dozzle (log container) ikut `TAILSCALE_IP:8080`. Sebelum Tailscale terpasang, itu `127.0.0.1:8080` dan dibuka lewat SSH tunnel. `dozzle/users.yml` dibuat di VPS, tidak di-commit.
15. Stack di VPS lama jangan dinyalakan lagi selama DNS sudah pindah. Dua mesin pada domain yang sama berebut sertifikat.

## Pindah dengan data

Hanya kalau ada dump yang masih bisa diambil (VPS lama sempat hidup, atau file `mylelang-*.sql.gz` dari `pg-backup.sh` sudah disalin keluar).

- Pakai `env/dev.env` yang sama, termasuk `API_KEY`, encryption key, dan password Postgres/MinIO. Jangan mint service key baru.
- Restore setelah Postgres healthy, sebelum seed:

```sh
gunzip -c mylelang-YYYYMMDD.sql.gz | docker compose --env-file env/dev.env exec -T postgres \
  psql -U mylelang -d mylelang
```

- Lewati `seed`, `seed-users`, dan langkah mint `API_KEY`.
- File upload ada di volume MinIO (`miniodata`), bukan di dump Postgres. Tanpa salinan volume itu, metadata file ada di database tetapi objeknya tidak. Untuk dev, biasanya cukup DB baru plus seed.

## Sesudah server baru dipakai

- `env/vps.local` berisi IP, user, dan (nanti) `TAILSCALE_IP`.
- `env/dev.env` di laptop sama dengan yang di VPS, termasuk `API_KEY` hasil mint kalau instalasinya bersih.
- Private key `mylelang_deploy` ada di laptop, bukan hanya di VPS.
- `DEV_SSH_HOST` di Actions menunjuk IP baru.

Deploy harian setelah itu tetap `./scripts/deploy.sh` atau push `main` (Actions). Ganti `NEXT_PUBLIC_*` tetap lewat `./scripts/apply-dev-env.sh`.
