> **Current setup and operations:** [Aitheab Ansible deployment](../../docs/operations/deployment.md). This is the maintained entry point for installation, repository layout, and targeted deployment. Older sections below may describe legacy services or historical plans.

# WeCard Ansible Automation Architecture

This directory contains the Ansible playbooks, roles, and inventory configurations for automating the provisioning, hardening, proxy setup, and zero-downtime deployment of the WeCard Digital Invitation platform on DigitalOcean droplets proxied by Cloudflare.

For full architectural documentation, refer to [deployment/README.md](../README.md).

---

## ⚡ Quick Start

### 1. Requirements
- Ansible core >= 2.15.0
- Required Ansible collections:
  ```bash
  ansible-galaxy collection install community.docker community.general ansible.posix
  ```

### 2. Inventory & Vault Configuration
1. Configure `inventory/hosts.ini` with your droplet IP.
2. Create an encrypted secrets vault:
   ```bash
   cp inventory/group_vars/all/vault.example.yml inventory/group_vars/all/vault.yml
   ansible-vault encrypt inventory/group_vars/all/vault.yml
   ```

### 3. Execution Commands

#### Test Connectivity
```bash
ansible dev -i inventory/hosts.ini -m ping
```

#### Run Individual Playbooks
```bash
# 1. Base OS Hardening, UFW, Fail2ban & Docker Engine
ansible-playbook -i inventory/hosts.ini playbooks/01-server-setup.yml

# 2. Nginx Reverse Proxy with Cloudflare Real-IP and Origin SSL
ansible-playbook -i inventory/hosts.ini playbooks/02-nginx-cloudflare.yml --ask-vault-pass

# 3. Application Deployment, Prisma Migrations & Health Checks
ansible-playbook -i inventory/hosts.ini playbooks/03-deploy-app.yml --ask-vault-pass
```

#### Run Master All-In-One Playbook
```bash
ansible-playbook -i inventory/hosts.ini playbooks/site.yml --ask-vault-pass
```

### Romduol template release

`ansible-playbook playbooks/04-deploy-romduol.yml` builds and replaces only the
backend, frontend, invitation builder and CMS frontend. It backs up PostgreSQL,
then runs the idempotent `prisma/seed-romduol.js` registration for template
`01948571-3000-7000-8000-000000000001`. Existing designs are not overwritten.
This release does not run migrations, CMS repair, general catalog seeds or
infrastructure restarts.

### Full dev application release

`ansible-playbook playbooks/08-deploy-dev-stack.yml` synchronizes and builds all
six application services: API, portal, invitation builder, artwork editor, CMS
API and CMS frontend. It takes PostgreSQL and consistent SQLite backups before
replacing containers, then checks every application's local endpoint. Existing
secrets, uploaded data, CMS content and published designs are preserved. It does
not run catalog seeds, CMS repair, explicit migrations or infrastructure restarts.

### Fresh droplet deployment

The dev inventory now targets `68.183.191.225`. For an explicitly authorized
fresh database, run server setup (01), HTTPS setup (02), application preparation
(09), then initialization (10) with `-e fresh_dev_confirmed=true`. Playbook 09
refuses an existing environment, and 10 refuses an existing application schema.
Initial data includes the invitation catalog, Romduol, approved covers and the
published Aitheap homepage. Use playbook 08 for subsequent releases.
