> **Current setup and operations:** [Aitheab deployment](../docs/operations/deployment.md). This is the maintained entry point for installation, repository layout, and targeted deployment. Older sections below may describe legacy services or historical plans.

# WeCard Digital Invitation Platform — Production Deployment Architecture

Production-grade Ansible automation, Docker containerization, Nginx reverse proxy with Cloudflare Real-IP restoration, and GitHub Actions CI/CD pipeline targeting a DigitalOcean droplet on domain `dev.aitheab.com`.

---

## 🏛️ High-Level Infrastructure Architecture

```
                          [ Client Request ]
                                   │
                                   ▼
                 ╔═══════════════════════════════════╗
                 ║      Cloudflare Global Edge       ║
                 ║  - Proxied DNS (A: dev.aitheab.com)║
                 ║  - Full (Strict) SSL Encryption   ║
                 ║  - WAF, DDoS Protection, Turnstile ║
                 ╚═══════════════════════════════════╝
                                   │
                    HTTPS (Cloudflare Origin CA)
                                   │
                                   ▼
             ╔═══════════════════════════════════════════╗
             ║       DigitalOcean Ubuntu Droplet         ║
             ║  - UFW Firewall (Deny all, Allow 22/80/443)║
             ║  - Fail2ban SSH Protection                ║
             ║  - Kernel Sysctl Tuning (somaxconn, vm)  ║
             ║                                           ║
             ║   [ Host Nginx Gateway (Port 80/443) ]    ║
             ║   - Cloudflare Real-IP Restoration        ║
             ║   - 50MB Media Upload Limit               ║
             ║   - WebSocket Upgrade (Socket.io)         ║
             ║   - 365d Immutable Static Caching         ║
             ║           │                   │           ║
             ║    (127.0.0.1:3000)    (127.0.0.1:4000)   ║
             ║           │                   │           ║
             ║           ▼                   ▼           ║
             ║     ┌───────────┐       ┌───────────┐     ║
             ║     │  Frontend │       │  Backend  │     ║
             ║     │ (Next 15) │       │ (Nest 11) │     ║
             ║     └─────┬─────┘       └─────┬─────┘     ║
             ║           │  wecard-network   │           ║
             ║           └─────────┬─────────┘           ║
             ║                     │                     ║
             ║           ┌─────────┴─────────┐           ║
             ║           ▼                   ▼           ║
             ║     ┌───────────┐       ┌───────────┐     ║
             ║     │ PostgreSQL│       │  Redis 7  │     ║
             ║     │ (v16 data)│       │  (cache)  │     ║
             ║     └───────────┘       └───────────┘     ║
             ╚═══════════════════════════════════════════╝
```

---

## 📁 Repository Deployment Layout

```
deployment/
├── README.md                              # Complete infrastructure guide (this document)
├── SECURITY.md                            # Secrets management & vault pre-commit specification
├── hooks/
│   ├── pre-commit                         # Pre-commit hook blocking unencrypted vault/pass files
│   └── install-hooks.sh                   # One-line installer for git hooks
├── docker/
│   ├── Dockerfile.frontend                # Multi-stage Next.js 15 standalone build
│   ├── Dockerfile.backend                 # Multi-stage NestJS 11 + Prisma build
│   ├── docker-compose.prod.yml            # Production stack (frontend, backend, postgres, redis)
│   └── nginx/
│       ├── cloudflare-ips.conf            # Official Cloudflare IPv4 & IPv6 CIDRs
│       └── dev.aitheab.com.conf           # Production Nginx virtual host with SSL & WebSockets
├── ansible/
│   ├── ansible.cfg                        # Ansible configuration (pipelining, paths)
│   ├── inventory/
│   │   ├── hosts.ini                      # Inventory hosts file
│   │   └── group_vars/
│   │       ├── all.yml                    # Global system & deployment variables
│   │       └── vault.example.yml          # Template for encrypted secrets
│   ├── roles/
│   │   ├── common/                        # UFW, fail2ban, sysctl, baseline tools
│   │   ├── docker/                        # Official Docker CE & compose plugin
│   │   ├── nginx_cloudflare/              # Nginx, Cloudflare Real-IP, SSL origin cert
│   │   └── app_deploy/                    # Git pull, .env, compose build, prisma migrate, healthcheck
│   └── playbooks/
│       ├── 01-server-setup.yml            # Provision base OS and Docker
│       ├── 02-nginx-cloudflare.yml        # Setup Nginx and Cloudflare SSL
│       ├── 03-deploy-app.yml              # Deploy / update application (used by CI/CD)
│       └── site.yml                       # Master all-in-one provisioning & deployment
└── .github/workflows/
    └── deploy-dev.yml                     # Automated CI/CD deployment on push to `dev`
```

---

## 🛠️ Step-by-Step Setup Guide

### 1. DigitalOcean Droplet Provisioning

1. Log into your [DigitalOcean Cloud Console](https://cloud.digitalocean.com/).
2. Click **Create** > **Droplets**.
3. **Choose Region:** Singapore (`SGP1`) — optimal for Cambodian and Southeast Asian users.
4. **Choose Image:** `Ubuntu 24.04 LTS x64` (or `Ubuntu 22.04 LTS x64`).
5. **Droplet Size:**
   - Minimum: **Basic Droplet** with **2 vCPU / 4GB RAM** (80GB NVMe SSD).
   - *Note:* If using a 2GB RAM droplet, the `common` role configures swap and sysctl `vm.overcommit_memory=1` for Redis safety.
6. **Authentication:** Select **SSH Key** and add your local SSH public key (`~/.ssh/id_rsa.pub` or `~/.ssh/id_ed25519.pub`).
7. **Hostname:** `wecard-dev-droplet`
8. Click **Create Droplet** and note the assigned Public IPv4 address (e.g. `159.203.x.x`).

---

### 2. Cloudflare DNS & SSL/TLS Configuration

#### A. Configure DNS Record
1. Go to the [Cloudflare Dashboard](https://dash.cloudflare.com/) and select the zone `aitheab.com`.
2. Navigate to **DNS** > **Records** > **Add Record**:
   - **Type:** `A`
   - **Name:** `dev` (resolves to `dev.aitheab.com`)
   - **IPv4 address:** `<Your_Droplet_Public_IP>`
   - **Proxy status:** **Proxied** (Orange cloud icon must be enabled)
   - **TTL:** `Auto`

#### B. Set SSL/TLS Encryption Mode
1. In Cloudflare, navigate to **SSL/TLS** > **Overview**.
2. Select **Full (strict)** or **Full** mode.
   *(Since Certbot issues a valid trusted Let's Encrypt certificate, both Full and Full (strict) work seamlessly).*

#### C. SSL with Certbot (Let's Encrypt) — Automated
The Ansible playbook automates Let's Encrypt certificate issuance via **Certbot** using the HTTP-01 webroot challenge:
1. Nginx exposes `/.well-known/acme-challenge/` routed to `/var/www/certbot`.
2. Cloudflare passes ACME challenge traffic directly to the origin server.
3. Ansible runs Certbot to obtain valid certificates for `dev.aitheab.com`.
4. The certificates are linked to:
   - Certificate: `/etc/ssl/certs/dev.aitheab.com.crt` -> `/etc/letsencrypt/live/dev.aitheab.com/fullchain.pem`
   - Private Key: `/etc/ssl/private/dev.aitheab.com.key` -> `/etc/letsencrypt/live/dev.aitheab.com/privkey.pem`
5. A daily cron job automatically runs `certbot renew --quiet --deploy-hook "systemctl reload nginx"` at 03:30 AM.

*(Optional Alternative: If you prefer Cloudflare Origin CA instead of Certbot, you can paste the certificate into `vault.yml` under `vault_ssl_certificate` and set `ssl_provider: origin_ca`).*

#### D. Enable WebSockets
1. Navigate to **Network** in Cloudflare.
2. Ensure **WebSockets** is toggled to **ON** (required for Socket.io real-time wishes and RSVP notifications).

---

### 3. GitHub Actions Secrets Configuration

In your GitHub repository:
1. Navigate to **Settings** > **Secrets and variables** > **Actions** > **New repository secret**.
2. Add the following required secrets:

| Secret Name | Description | Example / Default |
|:---|:---|:---|
| `DO_DROPLET_IP` | DigitalOcean Droplet Public IPv4 address | `159.203.x.x` |
| `DO_SSH_PRIVATE_KEY` | Private SSH Key for root access to Droplet | `-----BEGIN OPENSSH PRIVATE KEY...` |
| `DB_PASSWORD` | PostgreSQL password for user `wecard` | High-entropy string (min 24 chars) |
| `JWT_ACCESS_SECRET` | 15-minute Access Token Secret | Min 32 characters |
| `JWT_REFRESH_SECRET` | 30-day Refresh Token Secret | Min 32 characters |
| `COOKIE_SECRET` | HttpOnly cookie signing secret | Min 32 characters |
| `REDIS_PASSWORD` | Redis server password | Secure string (or leave empty) |
| `R2_ACCOUNT_ID` | Cloudflare R2 Account ID | From Cloudflare dashboard |
| `R2_ACCESS_KEY_ID` | Cloudflare R2 API Access Key | From Cloudflare R2 tokens |
| `R2_SECRET_ACCESS_KEY` | Cloudflare R2 API Secret Key | From Cloudflare R2 tokens |
| `TELEGRAM_BOT_TOKEN` | Telegram Bot API Token for RSVP | `8948643700:AAGC8nWV5TQ...` |
| `FACEBOOK_APP_SECRET` | Meta Facebook App Secret | From Meta Developers Portal |
| `BAKONG_WEBHOOK_SECRET` | NBC Bakong KHQR Webhook HMAC key | Secret key for payment callbacks |

---

### 4. Running Ansible Manually from Local Machine

#### Step 1: Install Local Prerequisites
Ensure Ansible is installed on your local machine:
```bash
# macOS (via Homebrew)
brew install ansible

# Ubuntu / Debian
sudo apt update && sudo apt install -y ansible
```

Install the required Ansible collections:
```bash
ansible-galaxy collection install community.docker community.general ansible.posix
```

#### Step 2: Configure Inventory
Edit `deployment/ansible/inventory/hosts.ini` with your actual droplet IP:
```ini
[dev]
dev_droplet ansible_host=YOUR_DROPLET_IP ansible_user=root ansible_python_interpreter=/usr/bin/python3
```

#### Step 3: Configure Vault Secrets
Create your encrypted vault file:
```bash
cd deployment/ansible
cp inventory/group_vars/all/vault.example.yml inventory/group_vars/all/vault.yml
ansible-vault encrypt inventory/group_vars/all/vault.yml
# Enter a vault password when prompted
```

#### Step 4: Test SSH Connectivity
```bash
ansible dev -i inventory/hosts.ini -m ping
```

#### Step 5: Execute Provisioning & Deployment Playbooks

##### Option A: Complete Provisioning (First-Time Setup)
```bash
ansible-playbook -i inventory/hosts.ini playbooks/site.yml --ask-vault-pass
```

##### Option B: Step-by-Step Execution
1. **Server Hardening & Docker CE Installation:**
   ```bash
   ansible-playbook -i inventory/hosts.ini playbooks/01-server-setup.yml
   ```
2. **Nginx Reverse Proxy & Cloudflare SSL Setup:**
   ```bash
   ansible-playbook -i inventory/hosts.ini playbooks/02-nginx-cloudflare.yml --ask-vault-pass
   ```
3. **Application Deployment & Verification:**
   ```bash
   ansible-playbook -i inventory/hosts.ini playbooks/03-deploy-app.yml
   ```
   *(By default, this uses `deploy_method: sync` to transfer source files directly from your machine to the droplet via SSH/rsync. No GitHub deploy keys or SSH keys are required on the droplet).*

---

### 5. Automated CI/CD Deployments

The GitHub Actions workflow `.github/workflows/deploy-dev.yml` automatically executes on every push to the `dev` branch or on manual trigger via **Run workflow** in the GitHub Actions tab.

**CI/CD Pipeline Stages:**
1. Code checkout and SSH agent initialization with `DO_SSH_PRIVATE_KEY`.
2. Installation of Ansible and collection plugins on the runner.
3. Execution of `playbooks/03-deploy-app.yml` targeting `dev.aitheab.com`.
4. Automated Prisma database migrations (`npx prisma migrate deploy`).
5. Live public healthcheck probe against `https://dev.aitheab.com/api/v1/health` with retry verification.
6. Publication of a comprehensive deployment status report to the GitHub Step Summary.

---

### 6. Vault Protection & Anti-Commit Guard

To prevent accidental commits of plaintext credentials or unencrypted Ansible Vault files, two enforcement layers are enabled (see [`SECURITY.md`](SECURITY.md) for full documentation):

1. **Deployment Git Pre-Commit Hook ([`deployment/hooks/pre-commit`](hooks/pre-commit))**:
   - Inspects all staged files on every `git commit`.
   - If any `vault.yml` file is staged without being encrypted with Ansible Vault (i.e. does not begin with `$ANSIBLE_VAULT;`), the commit is automatically rejected.
   - Rejects any commit attempting to stage `.pass.txt` or `.env` files.
   - Installed via:
     ```bash
     ./deployment/hooks/install-hooks.sh
     ```

2. **GitHub Actions CI/CD Guard ([`.github/workflows/deploy-dev.yml`](../.github/workflows/deploy-dev.yml))**:
   - Scans the repository for unencrypted vault files on every push to `dev`.
   - If an unencrypted vault is found, the workflow halts with a critical failure before deployment can occur.

3. **Encrypting / Decrypting the Vault File**:
   ```bash
   # Encrypt vault.yml using .pass.txt
   ansible-vault encrypt deployment/ansible/inventory/group_vars/all/vault.yml

   # View or edit encrypted vault
   ansible-vault view deployment/ansible/inventory/group_vars/all/vault.yml
   ansible-vault edit deployment/ansible/inventory/group_vars/all/vault.yml

   # Decrypt vault back to plaintext (if ever needed locally)
   ansible-vault decrypt deployment/ansible/inventory/group_vars/all/vault.yml
   ```

---

### 7. Operations, Log Debugging & Maintenance

#### Check Container Status
SSH into your droplet:
```bash
ssh root@YOUR_DROPLET_IP
cd /opt/wecard
docker compose -f docker-compose.prod.yml ps
```

#### Inspect Live Container Logs
```bash
# Follow backend NestJS logs
docker compose -f docker-compose.prod.yml logs -f --tail=100 backend

# Follow frontend Next.js logs
docker compose -f docker-compose.prod.yml logs -f --tail=100 frontend

# Follow PostgreSQL logs
docker compose -f docker-compose.prod.yml logs -f --tail=100 postgres

# Follow Redis logs
docker compose -f docker-compose.prod.yml logs -f --tail=100 redis
```

#### Inspect Host Nginx & Cloudflare Real-IP Logs
```bash
# Real-time access log showing restored client IPs
tail -f /var/log/nginx/access.log

# Error log
tail -f /var/log/nginx/error.log

# Test Nginx syntax
nginx -t

# Reload Nginx without dropping connections
systemctl reload nginx
```

#### Manual Database Shell & Prisma Studio
```bash
# Open interactive PostgreSQL shell
docker compose -f docker-compose.prod.yml exec postgres psql -U wecard -d wecard_db

# Run Prisma status check
docker compose -f docker-compose.prod.yml run --rm backend npx prisma migrate status
```

#### Fast Rollback Procedure
If an issue occurs in production, you can instantly roll back to any previous commit or tag:
```bash
# Run deployment playbook specifying a target commit hash
ansible-playbook -i inventory/hosts.ini playbooks/03-deploy-app.yml \
  -e "git_branch=COMMIT_HASH_HERE" --ask-vault-pass
```

## Aitheap CMS content isolation

CMS images bundle `aitheap-builder/backend/seeds/aitheap.json`, a curated seed containing only Aitheap home, privacy, terms and their media metadata. Developer SQLite databases are excluded from deployment and images. Startup seeds empty CMS databases only; existing CMS edits are preserved.

The deployment runs `node scripts/repair-aitheap-site.mjs --apply` in `cms-backend`. It first creates a consistent SQLite backup under `/data/backups`, removes the explicitly identified copied GDDE entries, documents, layouts, media metadata and unused content types from the active Aitheap database, rebases bundled assets to the CMS domain, selects the Aitheap homepage and publishes a fresh release. Existing Aitheap page content and unrelated custom entries are retained. Old releases containing the copied GDDE catalog are removed from Aitheap; the full pre-cleanup SQLite backup remains available for recovery. Shared object-storage files are retained for the separate GDDE site.

For an existing installation, skip the application catalog seeder unless intentionally updating seed records:

```sh
cd deployment/ansible
ANSIBLE_STDOUT_CALLBACK=default ansible-playbook playbooks/03-deploy-app.yml --tags app,deploy --skip-tags seed
```

After deployment, verify CMS release page identities, not only HTTP health: the configured homepage must be `aitheap-home`, and copied GDDE entries must not appear in the current public release. PostgreSQL and CMS volumes must never be removed to fix site content.

### Shared homepage preview and application rendering

The Figma-style homepage is stored as standard CMS nodes (`aitheap-reference-home`), not substituted by a separately hardcoded application page. Both the portal `CmsPageRenderer` and CMS `/site` use the same `SiteRuntime` and styles. The migration upgrades older home layouts once, makes a backup first and preserves later CMS edits. Build/publish in CMS updates the release consumed by the application on the next request.

The invitation collection is an application feature slot shared by both hosts. `/content-catalog` proxies the public marketplace API from the configured server-only `APPLICATION_API_ORIGIN` (Docker: `http://backend:4000/api/v1`) so previews do not depend on cross-origin browser requests. Public links use `settings.siteUrl`; preview content links stay in `/site`. Signed-in account controls use the portal session.
