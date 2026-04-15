#!/usr/bin/env bash
# MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
# Uninstall script for Medsavana Git security hook (macOS)
# Removes system-level hook configuration and files.
# Run as root (Intune MDM script context or sudo).

set -uo pipefail

HOOK_DIR="/etc/git-security/hooks"
HOOK_FILE="${HOOK_DIR}/pre-push"
MANIFEST_FILE="/etc/git-security/install-manifest.json"
BASE_DIR="/etc/git-security"

# ─── REQUIRE ROOT ─────────────────────────────────────────────────────────────
if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo "[uninstall] ERROR: must run as root" >&2
    exit 1
fi

echo "[uninstall] Starting Medsavana Git security hook uninstall"

# ─── UNSET CORE.HOOKSPATH FOR ALL GIT INSTALLATIONS ──────────────────────────
# Xcode Command Line Tools / system git
if [[ -x /usr/bin/git ]]; then
    /usr/bin/git config --system --unset core.hooksPath 2>/dev/null || true
    echo "[uninstall] Cleared core.hooksPath for: /usr/bin/git"
fi

# Homebrew git (Apple Silicon)
if [[ -x /opt/homebrew/bin/git ]]; then
    /opt/homebrew/bin/git config --system --unset core.hooksPath 2>/dev/null || true
    echo "[uninstall] Cleared core.hooksPath for: /opt/homebrew/bin/git"
fi

# Homebrew git (Intel)
if [[ -x /usr/local/bin/git ]]; then
    /usr/local/bin/git config --system --unset core.hooksPath 2>/dev/null || true
    echo "[uninstall] Cleared core.hooksPath for: /usr/local/bin/git"
fi

# ─── REMOVE FILES ─────────────────────────────────────────────────────────────
rm -f "${HOOK_FILE}" "${MANIFEST_FILE}"
echo "[uninstall] Removed hook file and manifest"

# ─── REMOVE DIRECTORIES IF EMPTY ──────────────────────────────────────────────
rmdir "${HOOK_DIR}" 2>/dev/null || true
rmdir "${BASE_DIR}" 2>/dev/null || true
echo "[uninstall] Removed directories (if empty)"

# ─── PRESERVE USER AUDIT LOGS ─────────────────────────────────────────────────
# ~/.git-security/ directories are NOT removed - these contain user audit logs
# that may be needed for compliance and forensic investigation.
echo "[uninstall] User audit logs preserved in ~/.git-security/"

echo "[uninstall] Medsavana Git security hook uninstalled successfully."
exit 0
