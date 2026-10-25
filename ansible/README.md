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
