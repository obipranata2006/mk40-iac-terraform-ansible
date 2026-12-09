# Laporan Praktikum Modul 5 (Pertemuan ke-11 – Lab 6)

**Infrastructure as Code (IaC): Provisi Infrastruktur dengan Terraform dan Manajemen Konfigurasi Idempoten dengan Ansible**

Mata Kuliah DevOps (MK40) – S1 Teknologi Informasi, Universitas Pendidikan Nasional (Undiknas)

---

## 1. Identitas Praktikan & Arsitektur IaC

| Komponen | Keterangan |
|---|---|
| Nama Lengkap & NIM Praktikan | I Made Obi Pranata / 42430003 |
| Tautan Repositori GitHub IaC | https://github.com/obipranata2006/mk40-iac-terraform-ansible |
| Provider yang Digunakan | Terraform Docker lokal (`kreuzwerker/docker`) – Opsi 3 pada modul |
| Total Waktu Re-Provisioning (Destroy → Live) | ISI_WAKTU_DARI_SC05 |
| Studi Kasus Aplikasi | `campus-helpdesk-api` (Go/Golang) – endpoint `GET /healthz` dan `GET /api/incidents` |

### 1.1 Arsitektur

Provisi dilakukan dalam dua fase dari mesin pengendali (MacBook, Control Node):

1. **Fase 1 – Terraform (Day-0).** Terraform membangun image Ubuntu 24.04 (systemd + OpenSSH), jaringan Docker, dan satu container yang berperan sebagai server target. Terraform juga menanam SSH public key dan menulis berkas inventory Ansible secara otomatis (`ansible/inventory.ini`).
2. **Fase 2 – Ansible (Day-1).** Ansible masuk ke server lewat SSH (agentless) dan mengonfigurasi: user non-root `devops_ops`, sudo, direktori data persisten, build aplikasi Go, service systemd, serta SSH hardening dengan handler.

```
Control Node (MacBook)
 ├─ terraform/  ──apply──►  Docker: network + image + container "server" (Ubuntu 24.04, systemd, sshd)
 │                                   │  port 2222 ► 22 (SSH)   port 8090 ► 8080 (API)  [hanya 127.0.0.1]
 └─ ansible/    ──SSH────────────────┘  user non-root, service helpdesk-api, SSH hardening
```

### 1.2 Struktur Repositori

```
mk40-iac-terraform-ansible/
├── terraform/                # providers.tf, variables.tf, main.tf, outputs.tf, terraform.tfvars.example
├── image/Dockerfile          # image server: Ubuntu 24.04 + systemd + OpenSSH
├── ansible/
│   ├── ansible.cfg
│   ├── site.yml
│   └── roles/docker_server/
│       ├── tasks/main.yml    # 12 task idempoten
│       ├── handlers/main.yml # Reload systemd, Restart helpdesk-api, Restart SSH Service
│       └── files/app/        # source code campus-helpdesk-api (Go)
└── docs/screenshots/         # bukti SC-01 s.d. SC-06
```

### 1.3 Perbedaan dari Panduan Modul (dan alasannya)

Modul memakai Opsi 1 (OCI) dan Opsi 2 (DigitalOcean) sebagai standar utama, sedangkan laporan ini memakai **Opsi 3 (Terraform Docker lokal)** yang disebut modul sebagai alternatif sah bagi mahasiswa yang terkendala akun cloud atau verifikasi kartu. Konsekuensinya:

- **Server = container Docker**, bukan VM cloud. Bukti "VM aktif" (SC-02) memakai `docker ps` dan `terraform state list`.
- **Docker Engine tidak dipasang di dalam server.** Docker-in-Docker memerlukan akses kernel yang tidak stabil pada Docker Desktop, sehingga aplikasi Go dikompilasi di server dan dijalankan sebagai **service systemd**.
- **UFW tidak dipakai.** Firewall tingkat OS membutuhkan modul kernel yang tidak tersedia di container. Sebagai gantinya, pembatasan akses dilakukan oleh Terraform: port hanya dipublikasikan ke `127.0.0.1`.
- **Port aplikasi di host = 8090** (bukan 8080), karena port 8080 sudah dipakai container lain di komputer praktikan. Di dalam server, aplikasi tetap berjalan pada port 8080.
- **Jumlah resource Terraform = 4** (network, image, container, file inventory), bukan 6 seperti contoh pada modul (OCI memiliki VCN, subnet, security list, dsb.).

---

## 2. Analisis Konseptual Infrastructure as Code

### 2.1 Pemisahan Tanggung Jawab Terraform vs. Ansible

**Terraform** adalah alat *provisioning*: ia membuat dan menghancurkan infrastruktur (jaringan, server, firewall) dan menyimpan pemetaan antara kode dan resource nyata di berkas state. **Ansible** adalah alat *configuration management*: ia mengatur isi sistem operasi di dalam server yang sudah ada (paket, user, berkas konfigurasi, service) tanpa agen, cukup lewat SSH.

Alasan keduanya dipakai bersama dan bukan hanya skrip Bash:

| Dimensi | Skrip Bash (imperatif) | Terraform & Ansible (deklaratif) |
|---|---|---|
| Fokus | Urutan langkah ("jalankan A, lalu B, lalu C") | Kondisi akhir yang diinginkan (*desired state*) |
| Dijalankan ulang | Bisa error atau membuat duplikat karena perintah dieksekusi buta | Memeriksa kondisi saat ini dulu, lalu hanya menerapkan selisihnya |
| Pelacakan kondisi | Tidak ada | Terraform memiliki state; Ansible memeriksa target pada tiap task |
| Pratinjau perubahan | Tidak ada | `terraform plan` menampilkan `+ create`, `~ update`, `- destroy` sebelum diterapkan |
| Reproduktibilitas | Bergantung pada ingatan dan kondisi awal | Server dapat dibangun ulang identik dari kode |
| Review dan audit | Sulit | Berkas teks yang dapat disimpan di Git dan direview lewat Pull Request |

Pembagian peran ini juga membuat tiap alat dipakai sesuai kekuatannya: Terraform paham API infrastruktur dan siklus hidup resource, sedangkan Ansible paham isi sistem operasi. Dengan begitu configuration drift antar-server dapat dihindari.

### 2.2 Mekanisme State Management (`terraform.tfstate`)

`terraform.tfstate` adalah berkas JSON yang memetakan resource yang dideklarasikan di berkas `.tf` ke ID resource nyata (di sini: ID network, image, dan container Docker). Saat `terraform plan` dijalankan, Terraform membandingkan kode, state, dan kondisi nyata untuk menghitung apa yang harus ditambah, diubah, atau dihapus.

**Risiko jika state hilang:** Terraform menganggap tidak ada resource yang pernah dibuat. `apply` berikutnya akan mencoba membuat ulang semuanya sehingga bisa gagal karena nama bentrok (misalnya nama container atau network yang sudah ada) atau membuat duplikat, sedangkan resource lama menjadi "yatim" dan tidak lagi dikelola oleh Terraform. `terraform destroy` pun tidak dapat menghapusnya.

**Risiko jika state diedit manual:** state dapat tidak sinkron dengan kenyataan sehingga `plan` memberikan pratinjau yang salah, misalnya menghapus resource yang masih dibutuhkan atau mengabaikan resource yang sebenarnya perlu diubah. Berkas state yang rusak juga dapat membuat seluruh operasi gagal.

**Praktik keamanan pada laporan ini:** state dapat memuat data sensitif, sehingga `*.tfstate`, `*.tfstate.*`, `terraform.tfvars`, dan direktori `.terraform/` dimasukkan ke `.gitignore` dan tidak diunggah ke GitHub. Untuk kerja tim, state sebaiknya disimpan pada remote backend dengan penguncian (*state locking*).

### 2.3 Pembuktian Idempotency (`changed=0`)

Sebuah operasi disebut idempoten apabila dijalankan berkali-kali pada target yang sama selalu menghasilkan kondisi akhir yang sama tanpa efek samping. Pada Ansible, setiap modul memeriksa kondisi target terlebih dahulu dan hanya bertindak jika ada selisih dari kondisi yang dideklarasikan:

| Modul | Cara mendeteksi kondisi target |
|---|---|
| `ansible.builtin.apt` | Memeriksa apakah paket sudah terpasang dan cache apt masih valid (`cache_valid_time`) |
| `ansible.builtin.user` | Membandingkan akun, shell, home, dan keanggotaan grup dengan kondisi yang diminta |
| `ansible.posix.authorized_key` | Memeriksa apakah kunci sudah ada pada `authorized_keys` |
| `ansible.builtin.copy` | Membandingkan checksum isi, pemilik, dan mode berkas tujuan |
| `ansible.builtin.file` | Memeriksa keberadaan direktori, pemilik, dan mode |
| `ansible.builtin.command` + `creates:` | Dilewati jika berkas hasil (binary aplikasi) sudah ada |
| `ansible.builtin.lineinfile` | Memeriksa apakah baris yang cocok sudah bernilai sama dengan yang diminta |
| `ansible.builtin.systemd` | Memeriksa apakah service sudah berstatus `started` dan `enabled` |

Pada **eksekusi pertama**, server masih mentah sehingga banyak task berstatus `changed`. Pada **eksekusi kedua**, seluruh kondisi sudah sesuai, sehingga hasilnya `changed=0`. Handler `Restart SSH Service` hanya dipicu (`notify`) bila berkas `sshd_config` benar-benar berubah, sehingga pada eksekusi ulang SSH tidak di-restart lagi.

---

## 3. Bukti Screenshot & Logbook Pengujian (SC-01 s.d. SC-06)

### 3.1 Tabel Logbook Verifikasi Pengujian IaC

| Kode Uji | Skenario Pengujian | Bukti Screenshot | Indikator Verifikasi | Status |
|---|---|---|---|---|
| IAC-01 | Provisi server, jaringan, dan inventory via `terraform apply` | `sc01-tahap1-terraform-plan-apply.png` | 4 resource tercipta otomatis lewat CLI tanpa klik UI | PASS |
| IAC-02 | Validasi state Terraform dan status server aktif | `sc02-tahap2-cloud-vm-state.png` | `terraform state list` valid dan container berstatus Up | PASS |
| IAC-03 | Uji idempotency Ansible (eksekusi ke-1 vs ke-2) | `sc03-tahap4-ansible-idempotency.png` | Eksekusi ke-2 menghasilkan `changed=0`, `failed=0` | PASS |
| IAC-04 | Konfigurasi user non-root, aplikasi, dan service | `sc04-tahap4-verify-server-nonroot.png` | User `devops_ops`, service `active`, endpoint merespons `200 OK` | PASS |
| IAC-05 | Uji siklus `terraform destroy` dan re-provisioning | `sc05-tahap5-destroy-reprovision.png` | Infrastruktur bersih saat destroy dan terbangun identik saat apply | PASS |
| IAC-06 | Studi kasus mandiri: custom API dan SSH hardening dengan handler | `sc06-tahap6-mandiri-ssh-hardening.png` | `PermitRootLogin no`, `/api/incidents` merespons 200, eksekusi ulang `changed=0` | PASS |

### 3.2 Bukti Screenshot

#### SC-01 – Provisi infrastruktur dengan `terraform apply` (IAC-01)

Terraform membuat seluruh resource langsung dari CLI. Hasil akhir menampilkan `Apply complete!` beserta output.

![SC-01 – terraform apply](docs/screenshots/sc01-tahap1-terraform-plan-apply.png)

#### SC-02 – State Terraform dan server aktif (IAC-02)

`terraform state list` menampilkan resource yang dikelola, dan `docker ps` memperlihatkan container server berstatus Up.

![SC-02 – state dan container aktif](docs/screenshots/sc02-tahap2-cloud-vm-state.png)

#### SC-03 – Uji idempotency Ansible (IAC-03)

Eksekusi pertama mengonfigurasi server mentah (`changed` > 0). Eksekusi kedua memperlihatkan `changed=0` dan `failed=0`.

![SC-03 – idempotency Ansible](docs/screenshots/sc03-tahap4-ansible-idempotency.png)

#### SC-04 – Verifikasi server, user non-root, dan aplikasi (IAC-04)

Endpoint `/`, `/healthz`, dan `/api/incidents` merespons dengan benar. Login SSH sebagai `devops_ops` menunjukkan user non-root dalam grup `sudo`, service aktif, dan direktori data dimiliki `devops_ops`.

![SC-04 – verifikasi server dan user non-root](docs/screenshots/sc04-tahap4-verify-server-nonroot.png)

#### SC-05 – Destroy dan re-provisioning (IAC-05)

Seluruh resource dihapus dengan `terraform destroy`, lalu dibangun ulang dengan `terraform apply` dan `ansible-playbook`. Total waktu pembangunan ulang: **2 MENIT 40 DETIK**.

![SC-05 – destroy dan re-provisioning](docs/screenshots/sc05-tahap5-destroy-reprovision.png)

#### SC-06 – Latihan mandiri: SSH hardening dengan Handler (IAC-06)

Dua task `lineinfile` menonaktifkan login root dan login password, disertai handler `Restart SSH Service`. Eksekusi ulang tetap `changed=0`, dan endpoint `/api/incidents` tetap merespons.

![SC-06 – SSH hardening dan idempotency](docs/screenshots/sc06-tahap6-mandiri-ssh-hardening.png)

---

## 4. Latihan Mandiri

1. **Aplikasi `campus-helpdesk-api` kustom.** Aplikasi REST API ditulis dengan Go (`ansible/roles/docker_server/files/app/main.go`) dengan endpoint `GET /healthz` dan `GET /api/incidents` yang mengembalikan daftar tiket insiden jaringan kampus beserta NIM `42430003`. Ansible membuat direktori persisten `/opt/helpdesk-data` berpemilik `devops_ops:devops_ops`, mengompilasi aplikasi, dan menjalankannya sebagai service systemd.
2. **SSH hardening dengan Handler.** Task 11 dan 12 pada `tasks/main.yml` memakai `ansible.builtin.lineinfile` untuk mengatur `PermitRootLogin no` dan `PasswordAuthentication no`, dengan validasi `sshd -t` dan `notify: Restart SSH Service`. Handler hanya berjalan bila berkas konfigurasi berubah, sehingga eksekusi ulang tetap `changed=0`.

---

## 5. Keamanan Kredensial & Server Hardening

- `.gitignore` mengecualikan `.terraform/`, `*.tfstate`, `*.tfstate.*`, `terraform.tfvars`, `ansible/inventory.ini`, `*.pem`, dan `id_ed25519*`. Hanya `terraform.tfvars.example` (berisi nilai contoh) yang diunggah.
- Kunci privat SSH (`~/.ssh/mk40_iac_key`) disimpan di luar repositori. Hanya kunci publik yang ditanam ke server.
- Aplikasi berjalan sebagai user non-root (`devops_ops`), bukan `root`.
- Login `root` dan login berbasis password via SSH dinonaktifkan; akses hanya lewat kunci SSH.
- Port server hanya dipublikasikan ke `127.0.0.1` (`2222` untuk SSH dan `8090` untuk API) sebagai pengganti firewall.

---

## 6. Cara Menjalankan Ulang

Prasyarat: Docker Desktop (Running), Terraform ≥ 1.8, Ansible ≥ 2.16, koleksi `ansible.posix` dan `community.general`, serta pasangan kunci SSH `~/.ssh/mk40_iac_key`.

```bash
# 0. Kunci SSH (sekali saja)
ssh-keygen -t ed25519 -C "mk40-iac-lab6" -f ~/.ssh/mk40_iac_key -N ""

# 1. Provisi infrastruktur
cd terraform
cp terraform.tfvars.example terraform.tfvars      # isi NIM dan lokasi docker.sock
terraform init
terraform validate
terraform plan
terraform apply -auto-approve

# 2. Konfigurasi server (jalankan dua kali untuk uji idempotency)
cd ../ansible
ansible all -m ping
ansible-playbook site.yml
ansible-playbook site.yml                          # wajib changed=0

# 3. Verifikasi aplikasi
curl -i http://127.0.0.1:8090/
curl http://127.0.0.1:8090/healthz
curl http://127.0.0.1:8090/api/incidents

# 4. Bersihkan
cd ../terraform
terraform destroy -auto-approve
```

Catatan: setelah hardening SSH diterapkan, login `root` ditolak. Jalankan Ansible berikutnya dengan `-e ansible_user=devops_ops`.
