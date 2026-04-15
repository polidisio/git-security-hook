#!/usr/bin/env bash
# MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
# Intune macOS Detection Script
# Exit 0 = compliant, Exit 1 = non-compliant

set -uo pipefail  # no -e so we can handle each check explicitly

EXPECTED_VERSION="1.0.0"
HOOK_FILE="/etc/git-security/hooks/pre-push"
MANIFEST_FILE="/etc/git-security/install-manifest.json"
EXPECTED_HOOKS_DIR="/etc/git-security/hooks"

fail() {
    echo "[detect] FAIL: $*"
    exit 1
}

# Check 1: hook file exists
[[ -f "${HOOK_FILE}" ]] || fail "hook file missing at ${HOOK_FILE}"

# Check 2: version marker present
grep -q "MEDSAVANA_SECURITY_HOOK_VERSION=${EXPECTED_VERSION}" "${HOOK_FILE}" \
    || fail "version marker missing or wrong in hook file"

# Check 3: manifest exists
[[ -f "${MANIFEST_FILE}" ]] || fail "manifest missing at ${MANIFEST_FILE}"

# Check 4: SHA256 matches manifest
EXPECTED_HASH=$(grep '"hookSha256"' "${MANIFEST_FILE}" | sed 's/.*"\([a-f0-9]*\)".*/\1/')
[[ -n "${EXPECTED_HASH}" ]] || fail "could not parse hookSha256 from manifest"

ACTUAL_HASH=$(shasum -a 256 "${HOOK_FILE}" | awk '{print $1}')
[[ "${ACTUAL_HASH}" == "${EXPECTED_HASH}" ]] \
    || fail "hash mismatch (expected ${EXPECTED_HASH}, got ${ACTUAL_HASH})"

# Check 5: system git config points to hook dir
# Try to find git binary (prefer Xcode first, then Homebrew)
GIT_EXE=""
for git_path in /usr/bin/git /opt/homebrew/bin/git /usr/local/bin/git; do
    if [[ -x "${git_path}" ]]; then
        GIT_EXE="${git_path}"
        break
    fi
done

[[ -n "${GIT_EXE}" ]] || fail "git not found in standard locations"

CONFIGURED_PATH=$("${GIT_EXE}" config --system core.hooksPath 2>/dev/null) \
    || fail "core.hooksPath not set in system git config"

[[ "${CONFIGURED_PATH}" == "${EXPECTED_HOOKS_DIR}" ]] \
    || fail "core.hooksPath='${CONFIGURED_PATH}', expected '${EXPECTED_HOOKS_DIR}'"

echo "[detect] PASS: all compliance checks passed (v${EXPECTED_VERSION})"
exit 0
