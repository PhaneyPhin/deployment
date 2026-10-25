# Deployment Security & Vault Protection Specification

This document details the secret management and automated pre-commit protection guardrails for the **WeCard Digital Invitation Platform** deployment pipeline.

---

## 🛡️ Pre-Commit Hook Security Architecture

To prevent accidental leaks of sensitive credentials, database passwords, Cloudflare API tokens, and SSH keys, a mandatory Git pre-commit hook is located at:

```
deployment/hooks/pre-commit
```

### Protection Rules
The hook executes automatically before any `git commit` operation and performs three compliance checks:

1. **Ansible Vault Encryption Enforcement**:
   - Any staged file matching `*vault*.yml` or `*vault*.yaml` (excluding `.example` and `.template` files) must begin with the `$ANSIBLE_VAULT;` header.
   - If an unencrypted vault file is staged, the commit is **immediately aborted** with an alert detailing the required encryption command.

2. **Ansible Vault Password Key File Block**:
   - Any file named `.pass.txt` or ending with `.pass.txt` is strictly forbidden from being staged.

3. **Sensitive Environment Secrets Block**:
   - Files matching `.env`, `.env.local`, `.env.production`, or `.env.dev` (excluding `.env.example`) are blocked from commits.

---

## 🚀 Installation & Activation

To activate the security hook across both the root repository and the deployment workspace:

```bash
# Run the automated installer
./deployment/hooks/install-hooks.sh
```

Or configure manually:
```bash
# From repository root:
git config core.hooksPath deployment/hooks

# If committing inside deployment/:
git config core.hooksPath hooks
```

---

## 🔐 Managing Ansible Vault Secrets

The deployment secrets file is located at:
```
deployment/ansible/inventory/group_vars/all/vault.yml
```

### Encryption Key File
The vault decryption key is stored in:
```
deployment/ansible/.pass.txt
```
*(This file is excluded from Git via `.gitignore` and guarded by the pre-commit hook)*.

### Common Vault Commands

| Action | Command |
|---|---|
| **View Secrets (Read-Only)** | `ansible-vault view deployment/ansible/inventory/group_vars/all/vault.yml` |
| **Edit Secrets** | `ansible-vault edit deployment/ansible/inventory/group_vars/all/vault.yml` |
| **Encrypt Unencrypted Vault** | `cd deployment/ansible && ansible-vault encrypt inventory/group_vars/all/vault.yml` |
| **Decrypt Vault (Temporary)** | `cd deployment/ansible && ansible-vault decrypt inventory/group_vars/all/vault.yml` |
| **Rekey (Change Password)** | `cd deployment/ansible && ansible-vault rekey inventory/group_vars/all/vault.yml` |

> [!NOTE]
> `ansible.cfg` in `deployment/ansible/` and the root repository are configured with `vault_password_file = deployment/ansible/.pass.txt`. You do **not** need to pass `--vault-password-file` manually when executing `ansible`, `ansible-playbook`, `ansible-vault view`, or `ansible-vault edit`.

---

## 🧪 Testing Pre-Commit Protection

To verify that the pre-commit hook is protecting your commits:

```bash
# 1. Temporarily decrypt the vault file
cd deployment/ansible
ansible-vault decrypt inventory/group_vars/all/vault.yml

# 2. Attempt to stage and commit
git add inventory/group_vars/all/vault.yml
git commit -m "test: commit unencrypted vault"

# Expected Output:
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# [SECURITY ALERT] COMMIT REJECTED: Unencrypted Vault File Staged!
# ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
# File: deployment/ansible/inventory/group_vars/all/vault.yml is NOT encrypted with Ansible Vault.

# 3. Re-encrypt to restore security
ansible-vault encrypt inventory/group_vars/all/vault.yml
```

---

## 🌐 CI/CD Defense-in-Depth (GitHub Actions)

In addition to the client-side pre-commit hook, [`.github/workflows/deploy-dev.yml`](file:///Users/macbookpro/dev/e-invitation/.github/workflows/deploy-dev.yml) runs an automated security scan before any deployment step:

1. Verifies that no commit contains an unencrypted `vault.yml`.
2. Reads the vault password securely from GitHub Repository Secrets (`${{ secrets.ANSIBLE_VAULT_PASSWORD }}`).
3. Injects the password at runtime into temporary runner storage (`/tmp/.vault_pass.txt`).
4. Shreds the temporary password file upon workflow completion.
