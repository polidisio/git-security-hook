#Requires -Version 5.1
<#
.SYNOPSIS
    Installs the Medsavana Git push security hook system-wide.
.DESCRIPTION
    Deploys a pre-push hook to C:\ProgramData\GitSecurityHook\hooks\ and
    configures git system-level core.hooksPath to point to that directory.
    Designed to run as SYSTEM under Microsoft Intune.
.NOTES
    MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
    Version: 1.0.0
    Requires: Git for Windows installed before this script runs.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ─── CONSTANTS ───────────────────────────────────────────────────────────────
$HOOK_VERSION   = "1.0.0"
$HOOK_DIR       = "C:\ProgramData\GitSecurityHook\hooks"
$MANIFEST_FILE  = "C:\ProgramData\GitSecurityHook\install-manifest.json"
$LOG_BASE_DIR   = "C:\ProgramData\GitSecurityHook"   # not the per-user log, just the dir

# ─── HOOK CONTENT ────────────────────────────────────────────────────────────
# The hook is embedded here as a here-string so this PS1 is self-contained.
# Line endings must be LF (not CRLF) because bash on Windows will fail on CRLF
# shebang lines. The -replace below converts any CRLF to LF.
$HOOK_CONTENT = @'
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
'@

# ─── HELPER: FIND GIT ────────────────────────────────────────────────────────
function Find-GitExecutable {
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $gitCmd) {
        throw "Git is not installed or not in PATH. Install Git for Windows before deploying this hook."
    }
    return $gitCmd.Source  # e.g. C:\Program Files\Git\cmd\git.exe
}

# ─── MAIN INSTALL LOGIC ──────────────────────────────────────────────────────
try {
    Write-Host "[Install-GitSecurity] Starting installation v${HOOK_VERSION}"

    # 1. Verify git is present
    $gitExe = Find-GitExecutable
    Write-Host "[Install-GitSecurity] Found git at: $gitExe"

    # 2. Create hook directory
    if (-not (Test-Path $HOOK_DIR)) {
        New-Item -ItemType Directory -Path $HOOK_DIR -Force | Out-Null
        Write-Host "[Install-GitSecurity] Created hook directory: $HOOK_DIR"
    }

    # 3. Write hook file with LF line endings
    $hookPath  = Join-Path $HOOK_DIR "pre-push"
    $hookBytes = [System.Text.Encoding]::UTF8.GetBytes(
        $HOOK_CONTENT.Replace("`r`n", "`n").Replace("`r", "`n")
    )
    [System.IO.File]::WriteAllBytes($hookPath, $hookBytes)
    Write-Host "[Install-GitSecurity] Wrote hook file: $hookPath"

    # 4. Set ACL: SYSTEM=FullControl, Admins=FullControl, Users=ReadAndExecute
    #    This ensures all users can execute the hook but not modify it.
    $acl = Get-Acl $HOOK_DIR
    $acl.SetAccessRuleProtection($true, $false)  # disable inheritance

    $rules = @(
        [System.Security.AccessControl.FileSystemAccessRule]::new(
            "SYSTEM", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"),
        [System.Security.AccessControl.FileSystemAccessRule]::new(
            "BUILTIN\Administrators", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"),
        [System.Security.AccessControl.FileSystemAccessRule]::new(
            "BUILTIN\Users", "ReadAndExecute", "ContainerInherit,ObjectInherit", "None", "Allow")
    )

    foreach ($rule in $rules) { $acl.AddAccessRule($rule) }
    Set-Acl -Path $HOOK_DIR -AclObject $acl
    Write-Host "[Install-GitSecurity] Set ACL on hook directory"

    # 5. Set core.hooksPath in git SYSTEM config
    #    This applies to ALL users on the machine.
    #    Uses forward slashes — git config accepts both on Windows.
    $hookDirForwardSlash = $HOOK_DIR.Replace('\', '/')
    & $gitExe config --system core.hooksPath $hookDirForwardSlash
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to set git system config core.hooksPath (exit code: $LASTEXITCODE)"
    }
    Write-Host "[Install-GitSecurity] Set git system config: core.hooksPath=$hookDirForwardSlash"

    # 6. Write install manifest (used by detection script)
    $manifest = @{
        version     = $HOOK_VERSION
        installedAt = (Get-Date -Format "o")
        hookPath    = $hookPath
        hooksDir    = $HOOK_DIR
        gitExe      = $gitExe
        hookSha256  = (Get-FileHash -Algorithm SHA256 -Path $hookPath).Hash
    } | ConvertTo-Json
    [System.IO.File]::WriteAllText($MANIFEST_FILE, $manifest)
    Write-Host "[Install-GitSecurity] Wrote manifest: $MANIFEST_FILE"

    Write-Host "[Install-GitSecurity] Installation complete."
    exit 0
}
catch {
    Write-Error "[Install-GitSecurity] FAILED: $_"
    exit 1
}
