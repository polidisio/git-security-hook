#Requires -Version 5.1
<#
.SYNOPSIS
    Uninstalls the Medsavana Git push security hook system-wide.
.DESCRIPTION
    Removes the pre-push hook from C:\ProgramData\GitSecurityHook\ and
    clears the git system-level core.hooksPath configuration.
    Designed to run as SYSTEM under Microsoft Intune.
.NOTES
    MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
    Version: 1.0.0
    Run as: SYSTEM (Intune) or Administrator
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$HOOK_BASE_DIR = "C:\ProgramData\GitSecurityHook"

# ─── HELPER: REQUIRE ADMIN ────────────────────────────────────────────────────
function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ─── MAIN UNINSTALL LOGIC ────────────────────────────────────────────────────
try {
    Write-Host "[Uninstall-GitSecurity] Starting uninstall"

    # 1. Require admin/SYSTEM
    if (-not (Test-Administrator)) {
        throw "Must run as Administrator or SYSTEM"
    }

    # 2. Unset core.hooksPath in git system config
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $gitCmd) {
        & $gitCmd.Source config --system --unset core.hooksPath 2>$null
        # exit code 5 means key didn't exist, that's OK
        Write-Host "[Uninstall-GitSecurity] Cleared core.hooksPath from git system config"
    }
    else {
        Write-Host "[Uninstall-GitSecurity] Git not found in PATH (may already be uninstalled)"
    }

    # 3. Remove hook directory
    if (Test-Path $HOOK_BASE_DIR) {
        Remove-Item $HOOK_BASE_DIR -Recurse -Force
        Write-Host "[Uninstall-GitSecurity] Removed: $HOOK_BASE_DIR"
    }
    else {
        Write-Host "[Uninstall-GitSecurity] Hook directory not found (may already be uninstalled)"
    }

    # 4. Preserve user audit logs
    # %LOCALAPPDATA%\GitSecurityHook\ directories are NOT removed - they contain audit logs
    Write-Host "[Uninstall-GitSecurity] User audit logs preserved in %LOCALAPPDATA%\GitSecurityHook\"

    Write-Host "[Uninstall-GitSecurity] Uninstall complete."
    exit 0
}
catch {
    Write-Error "[Uninstall-GitSecurity] FAILED: $_"
    exit 1
}
