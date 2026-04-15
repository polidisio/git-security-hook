#Requires -Version 5.1
<#
.SYNOPSIS
    Detects whether the Medsavana Git push security hook is correctly installed.
.NOTES
    Intune Proactive Remediation - Detection Script
    Exit 0 = compliant (no remediation needed)
    Exit 1 = non-compliant (trigger remediation)
    MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'SilentlyContinue'  # Detection must not throw; every failure = non-compliant

$EXPECTED_VERSION = "1.0.0"
$HOOK_DIR         = "C:\ProgramData\GitSecurityHook\hooks"
$HOOK_FILE        = "C:\ProgramData\GitSecurityHook\hooks\pre-push"
$MANIFEST_FILE    = "C:\ProgramData\GitSecurityHook\install-manifest.json"
$EXPECTED_HOOKS_PATH = $HOOK_DIR.Replace('\', '/')

function Test-Compliant {
    # Check 1: manifest exists
    if (-not (Test-Path $MANIFEST_FILE)) {
        Write-Host "[Detect] FAIL: manifest not found at $MANIFEST_FILE"
        return $false
    }

    # Check 2: hook file exists
    if (-not (Test-Path $HOOK_FILE)) {
        Write-Host "[Detect] FAIL: hook file not found at $HOOK_FILE"
        return $false
    }

    # Check 3: hook file contains version marker
    $hookContent = [System.IO.File]::ReadAllText($HOOK_FILE)
    if ($hookContent -notmatch "MEDSAVANA_SECURITY_HOOK_VERSION=$EXPECTED_VERSION") {
        Write-Host "[Detect] FAIL: hook version marker missing or wrong (expected $EXPECTED_VERSION)"
        return $false
    }

    # Check 4: SHA256 matches manifest
    try {
        $manifest = Get-Content $MANIFEST_FILE | ConvertFrom-Json
        $currentHash = (Get-FileHash -Algorithm SHA256 -Path $HOOK_FILE).Hash
        if ($currentHash -ne $manifest.hookSha256) {
            Write-Host "[Detect] FAIL: hook file SHA256 mismatch (expected $($manifest.hookSha256), got $currentHash)"
            return $false
        }
    }
    catch {
        Write-Host "[Detect] FAIL: could not verify SHA256 - $_"
        return $false
    }

    # Check 5: git system config core.hooksPath is correct
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $gitCmd) {
        Write-Host "[Detect] FAIL: git not found in PATH"
        return $false
    }

    $configuredPath = & $gitCmd.Source config --system core.hooksPath 2>$null
    if ($configuredPath -ne $EXPECTED_HOOKS_PATH) {
        Write-Host "[Detect] FAIL: core.hooksPath='$configuredPath', expected='$EXPECTED_HOOKS_PATH'"
        return $false
    }

    Write-Host "[Detect] PASS: all compliance checks passed (v$EXPECTED_VERSION)"
    return $true
}

if (Test-Compliant) {
    exit 0   # Compliant
} else {
    exit 1   # Non-compliant, trigger remediation
}
