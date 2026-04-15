#!/usr/bin/env bash
# MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
# macOS installation script for Medsavana Git push security hook.
# Run as root (Intune MDM script context or sudo).
set -euo pipefail

HOOK_VERSION="1.0.0"
HOOK_DIR="/etc/git-security/hooks"
HOOK_FILE="${HOOK_DIR}/pre-push"
MANIFEST_FILE="/etc/git-security/install-manifest.json"

# ─── HOOK CONTENT ────────────────────────────────────────────────────────────
read -r -d '' HOOK_CONTENT << 'EOF' || true
#!/usr/bin/env bash
# MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
# Git pre-push security hook - blocks pushes to unauthorized remotes.
# Managed by IT Security. Do not modify. Changes will be detected and remediated.
# Support: itsecurity@medsavana.com

set -euo pipefail

readonly PATTERN_SSH='^git@bitbucket\.org:medsavana/[A-Za-z0-9_][A-Za-z0-9_.-]*(\.git)?$'
readonly PATTERN_HTTPS='^https://([A-Za-z0-9._~%-]+@)?bitbucket\.org/medsavana/[A-Za-z0-9_][A-Za-z0-9_.-]*(\.git)?$'
readonly LOG_MAX_BYTES=10485760

if [[ -n "${MSYSTEM:-}" || "${OSTYPE:-}" == "msys" || "${OSTYPE:-}" == "cygwin" ]]; then
    LOG_DIR="${LOCALAPPDATA}/GitSecurityHook"
else
    LOG_DIR="${HOME}/.git-security"
fi
LOG_FILE="${LOG_DIR}/git-push-audit.log"

STDIN_DATA=$(cat)
REFS_COUNT=$(echo "${STDIN_DATA}" | grep -c '[^[:space:]]' || true)
REMOTE_NAME="${1:-unknown}"
REMOTE_URL="${2:-}"
TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%S+00:00")
GIT_USER=$(whoami 2>/dev/null || echo "${USERNAME:-unknown}")
REPO_PATH=$(git rev-parse --show-toplevel 2>/dev/null || echo "${PWD:-unknown}")

mkdir -p "${LOG_DIR}" 2>/dev/null || echo "[git-hook] WARNING: could not create ${LOG_DIR}" >&2

rotate_log_if_needed() {
    if [[ -f "${LOG_FILE}" ]]; then
        local size
        size=$(wc -c < "${LOG_FILE}" 2>/dev/null || echo 0)
        if (( size >= LOG_MAX_BYTES )); then
            mv -f "${LOG_FILE}" "${LOG_FILE}.1" 2>/dev/null || true
        fi
    fi
}

write_log() {
    local action="$1"
    rotate_log_if_needed
    printf '%s | %s | %s | %s | %s | %s | refs:%d\n' \
        "${TIMESTAMP}" "${GIT_USER}" "${action}" \
        "${REMOTE_NAME}" "${REMOTE_URL}" "${REPO_PATH}" "${REFS_COUNT}" \
        >> "${LOG_FILE}" || echo "[git-hook] WARNING: could not write to ${LOG_FILE}" >&2
}

is_allowed_remote() {
    local url="$1"
    [[ -z "${url}" ]] && return 1
    echo "${url}" | grep -qE "${PATTERN_SSH}" 2>/dev/null && return 0
    echo "${url}" | grep -qE "${PATTERN_HTTPS}" 2>/dev/null && return 0
    return 1
}

chain_to_local_hook() {
    local toplevel
    toplevel=$(git rev-parse --show-toplevel 2>/dev/null) || return 0
    local local_hook="${toplevel}/.git/hooks/pre-push"
    if [[ -f "${local_hook}" && -x "${local_hook}" ]]; then
        echo "${STDIN_DATA}" | "${local_hook}" "${REMOTE_NAME}" "${REMOTE_URL}"
        return $?
    fi
    return 0
}

if is_allowed_remote "${REMOTE_URL}"; then
    write_log "ALLOWED"
    chain_to_local_hook
    exit $?
else
    write_log "BLOCKED"
    echo "" >&2
    echo "╔══════════════════════════════════════════════════════════════╗" >&2
    echo "║           GIT PUSH BLOCKED BY SECURITY POLICY               ║" >&2
    echo "╚══════════════════════════════════════════════════════════════╝" >&2
    echo "" >&2
    echo "  Remote:  ${REMOTE_URL}" >&2
    echo "" >&2
    echo "  Pushes are only permitted to:" >&2
    echo "    SSH:   git@bitbucket.org:medsavana/<repo>" >&2
    echo "    HTTPS: https://bitbucket.org/medsavana/<repo>" >&2
    echo "" >&2
    echo "  This event has been logged." >&2
    echo "  Contact itsecurity@medsavana.com if you believe this is an error." >&2
    echo "" >&2
    exit 1
fi
EOF

# ─── MAIN ────────────────────────────────────────────────────────────────────
echo "[install] Starting Medsavana Git security hook installation v${HOOK_VERSION}"

# Create hook directory with restrictive ownership
install -d -m 755 -o root -g wheel "${HOOK_DIR}"
echo "[install] Created hook directory: ${HOOK_DIR}"

# Write hook file
echo "${HOOK_CONTENT}" > "${HOOK_FILE}"
chmod 755 "${HOOK_FILE}"
chown root:wheel "${HOOK_FILE}"
echo "[install] Wrote and configured hook file: ${HOOK_FILE}"

# ─── DETECT AND CONFIGURE ALL GIT INSTALLATIONS ──────────────────────────────
configure_git_system() {
    local git_exe="$1"
    local hooks_path="$2"

    if "${git_exe}" config --system core.hooksPath "${hooks_path}" 2>/dev/null; then
        echo "[install] Set core.hooksPath for: ${git_exe}"
    else
        echo "[install] WARNING: Could not set core.hooksPath for: ${git_exe}"
    fi
}

# Detect git installations and capture the first one for the manifest
GIT_EXE=""
if [[ -x /usr/bin/git ]]; then
    GIT_EXE="/usr/bin/git"
    configure_git_system /usr/bin/git "${HOOK_DIR}"
fi

# Homebrew git (Apple Silicon)
if [[ -x /opt/homebrew/bin/git && -z "${GIT_EXE}" ]]; then
    GIT_EXE="/opt/homebrew/bin/git"
    configure_git_system /opt/homebrew/bin/git "${HOOK_DIR}"
elif [[ -x /opt/homebrew/bin/git ]]; then
    configure_git_system /opt/homebrew/bin/git "${HOOK_DIR}"
fi

# Homebrew git (Intel)
if [[ -x /usr/local/bin/git && -z "${GIT_EXE}" ]]; then
    GIT_EXE="/usr/local/bin/git"
    configure_git_system /usr/local/bin/git "${HOOK_DIR}"
elif [[ -x /usr/local/bin/git ]]; then
    configure_git_system /usr/local/bin/git "${HOOK_DIR}"
fi

# ─── WRITE MANIFEST ──────────────────────────────────────────────────────────
HOOK_SHA256=$(shasum -a 256 "${HOOK_FILE}" | awk '{print $1}')
mkdir -p "$(dirname "${MANIFEST_FILE}")"
cat > "${MANIFEST_FILE}" << MANIFEST_EOF
{
  "version": "${HOOK_VERSION}",
  "installedAt": "$(date -u +"%Y-%m-%dT%H:%M:%S+00:00")",
  "hookPath": "${HOOK_FILE}",
  "hooksDir": "${HOOK_DIR}",
  "gitExe": "${GIT_EXE}",
  "hookSha256": "${HOOK_SHA256}"
}
MANIFEST_EOF

echo "[install] Medsavana Git security hook v${HOOK_VERSION} installed successfully."
exit 0
