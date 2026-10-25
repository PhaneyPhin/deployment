#!/usr/bin/env bash
# =============================================================================
# Deployment Security Hook Installer
# Location: deployment/hooks/install-hooks.sh
# =============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DEPLOYMENT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "🔒 Configuring Git Pre-Commit Security Hook..."

# Ensure executable permissions
chmod +x "${SCRIPT_DIR}/pre-commit"

# If repository root has .git, configure root hooks path
if [ -d "${ROOT_DIR}/.git" ]; then
    git -C "${ROOT_DIR}" config core.hooksPath deployment/hooks
    echo "✅ Root repository configured: git config core.hooksPath deployment/hooks"
fi

# If deployment/ has its own .git, configure deployment hooks path
if [ -d "${DEPLOYMENT_DIR}/.git" ]; then
    git -C "${DEPLOYMENT_DIR}" config core.hooksPath hooks
    echo "✅ Deployment repository configured: git config core.hooksPath hooks"
fi

echo "🛡️ Pre-commit protection is active. Unencrypted vault files will be blocked."
