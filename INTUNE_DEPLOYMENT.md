# Intune Deployment Guide

Step-by-step guide to deploy the Medsavana Git Push Security Hook via Microsoft Intune.

## Windows Deployment

### Phase 1: Create Win32 App (One-time installation)

#### Step 1: Package the Application

**Prerequisites:**
- Download [Win32 Content Prep Tool](https://github.com/Microsoft/Microsoft-Win32-Content-Prep-Tool/releases)
- Git for Windows must be pre-installed on target machines (or deploy first via separate app)

**Packaging:**
```powershell
# On a Windows machine with the prep tool
$sourceFolder = "C:\Packaging\GitSecurity"
$setupFile = "Install-GitSecurity.ps1"
$outputFolder = "C:\Packaging\Output"

# Copy Install-GitSecurity.ps1 to C:\Packaging\GitSecurity\

& "C:\Program Files\Microsoft Win32 Content Prep Tool\IntuneWinAppUtil.exe" `
    -c $sourceFolder `
    -s $setupFile `
    -o $outputFolder

# Result: GitSecurity.intunewin ready for upload
```

#### Step 2: Create App in Intune

1. Navigate to **Intune** > **Apps** > **Windows** > **Add** > **Windows app (Win32)**
2. Upload the `.intunewin` file
3. Fill in the following fields:

| Field | Value |
|-------|-------|
| **Name** | `Medsavana Git Push Security Hook v1.0.0` |
| **Description** | `Enforces push restrictions to medsavana Bitbucket repos only. Deployment required for all Windows machines.` |
| **Publisher** | `Medsavana IT Security` |
| **App version** | `1.0.0` |
| **Install command** | `powershell.exe -ExecutionPolicy Bypass -NoProfile -File Install-GitSecurity.ps1` |
| **Uninstall command** | `powershell.exe -ExecutionPolicy Bypass -NoProfile -Command "& { Remove-Item 'C:\ProgramData\GitSecurityHook' -Recurse -Force -ErrorAction SilentlyContinue; & 'C:\Program Files\Git\cmd\git.exe' config --system --unset core.hooksPath 2>$null }"` |
| **Install behavior** | `System` |
| **Device restart behavior** | `No specific action` |

4. **Configure Return Codes** (optional but recommended):
   - Click "Return codes"
   - Keep defaults: 0 and 1707 = Success

5. **Configure Detection Rule** (critical for compliance):
   - Select **Use custom detection script**
   - Paste content of `windows/Detect-GitSecurity.ps1`
   - Associated values: (leave blank)
   - Run script as 32-bit: `No`
   - Enforce script signature check: `No` (unless you code-sign)

6. **Assignments**:
   - Click **Assignments** > **Add group**
   - Select: `All Devices` or create a security group for targeted rollout
   - Assignment type: `Required`

7. **Review + Create**

### Phase 2: Create Proactive Remediation (Ongoing compliance monitoring)

This runs hourly to detect and fix non-compliant installations.

1. Navigate to **Intune** > **Devices** > **Scripts and remediations** > **Remediations** > **Create**
2. Fill in:

| Field | Value |
|-------|-------|
| **Name** | `Medsavana Git Push Security Hook - Compliance` |
| **Description** | `Detects and remediates non-compliant Git push security hook installations. Runs hourly.` |
| **Publisher** | `Medsavana IT Security` |
| **Run script using the logged-on credentials** | `No` (run as SYSTEM) |
| **Enforce script signature check** | `No` |
| **Run script in 64-bit PowerShell** | `Yes` |

3. **Detection Script**:
   - Click **Detection script** > **Edit**
   - Paste entire content of `windows/Detect-GitSecurity.ps1`

4. **Remediation Script**:
   - Click **Remediation script** > **Edit**
   - Paste entire content of `windows/Remediate-GitSecurity.ps1`

5. **Schedule**:
   - **Frequency**: `Every 1 hour`
   - Runs 24/7

6. **Assignments**:
   - Assign to same group as Win32 App (all Windows machines)
   - Assignment type: `Required`

7. **Review + Create**

### Verification on Windows

After deployment, verify on a test machine:

```powershell
# Run as admin or wait for Intune to deploy

# 1. Check hook exists
Test-Path "C:\ProgramData\GitSecurityHook\hooks\pre-push"

# 2. Check git system config
git config --system core.hooksPath
# Should return: C:/ProgramData/GitSecurityHook/hooks

# 3. Run detection script manually (should exit 0)
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\windows\Detect-GitSecurity.ps1
echo $LASTEXITCODE  # Should be 0

# 4. Test hook with a test push
cd C:\test-repo
git remote add bitbucket git@bitbucket.org:medsavana/test.git
git push -u bitbucket main  # Should succeed or show hook running

# 5. Check log file
Get-Content "$env:LOCALAPPDATA\GitSecurityHook\git-push-audit.log" -Tail 5
```

---

## macOS Deployment

### Phase 1: Create Shell Script App

1. Navigate to **Intune** > **Devices** > **macOS** > **Configuration** > **Shell scripts** > **Add**
2. Fill in:

| Field | Value |
|-------|-------|
| **Name** | `Medsavana Git Push Security Hook - macOS` |
| **Description** | `Installs Git push restriction hook. Ensures only medsavana Bitbucket repos can be pushed to.` |
| **Upload script** | Select `macos/install-git-security.sh` |
| **Run script as signed-in user** | `No` (run as root) |
| **Hide script notifications** | `Yes` |
| **Script frequency** | `Every 1 day` |
| **Max number of times to retry if script fails** | `3` |

3. **Assignments**:
   - Assign to `All Devices` or macOS security group
   - Assignment type: `Required`

### Phase 2: Create Compliance Policy (Detection)

1. Navigate to **Intune** > **Devices** > **Compliance policies** > **Create policy** > **macOS**
2. Create a custom compliance check:
   - Use "Custom Attributes" to run `macos/detect-git-security.sh`
   - Script output should contain "PASS"

Alternatively, use **Custom Configuration Profile** with shell script custom attribute.

### Verification on macOS

```bash
# After deployment (as root or via MDM)

# 1. Check hook exists
ls -la /etc/git-security/hooks/pre-push

# 2. Check git system config
git config --system core.hooksPath
# Should return: /etc/git-security/hooks

# 3. Run detection script
bash ./macos/detect-git-security.sh
echo $?  # Should be 0

# 4. Test with allowed remote
cd ~/test-repo
git remote add origin git@bitbucket.org:medsavana/test.git
git push -u origin main  # Should work

# 5. Check log
tail ~/.git-security/git-push-audit.log
```

---

## Linux Deployment (Non-Intune)

Linux machines managed by MDM platforms other than Intune (Jamf, Kandji, etc.) can use:

### Option 1: Ansible Playbook

```yaml
---
- name: Deploy Medsavana Git Security Hook
  hosts: all
  become: yes
  tasks:
    - name: Copy installer
      copy:
        src: linux/install-git-security.sh
        dest: /tmp/install-git-security.sh
        mode: '0755'

    - name: Run installer
      command: /tmp/install-git-security.sh
```

### Option 2: Manual Deployment

```bash
sudo bash linux/install-git-security.sh
```

### Option 3: Systemd Auto-Installer

Create `/etc/systemd/system/git-security-hook.service`:

```ini
[Unit]
Description=Medsavana Git Security Hook Installer
After=network.target
ConditionFileNotEmpty=/usr/local/bin/install-git-security.sh

[Service]
Type=oneshot
ExecStart=/usr/local/bin/install-git-security.sh
Restart=on-failure
RestartSec=300

[Install]
WantedBy=multi-user.target
```

Enable:
```bash
sudo cp /etc/systemd/system/git-security-hook.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now git-security-hook.service
```

---

## Monitoring and Troubleshooting

### Intune Compliance Dashboard

1. Navigate to **Intune** > **Devices** > **Overview**
2. Look for:
   - **Win32 App Installation Status**: Should show "Succeeded" for all target devices
   - **Proactive Remediation Status**: Should show "Compliant" (remediation working correctly)

### Investigate Non-Compliant Devices

**On a non-compliant Windows machine:**

```powershell
# 1. Check if Win32 App installed
Get-WmiObject Win32_Product | Where-Object { $_.Name -like "*Git*" }

# 2. Check detection script status
C:\Windows\System32\powershell.exe -ExecutionPolicy Bypass -NoProfile `
  -File "C:\Program Files\Microsoft Intune Management Extension\Content\Remediation\<UUID>\Detection\Detect-GitSecurity.ps1"
# Exit code 0 = compliant, 1 = needs remediation

# 3. Check Intune Management Extension logs
Get-Content "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneManagementExtension.log" -Tail 20
```

**On a non-compliant macOS machine:**

```bash
# Check MDM enrollment status
profiles show -type configuration

# Check script execution logs
log stream --predicate 'process == "bash"' --level debug

# Run detection manually
bash /path/to/macos/detect-git-security.sh
echo $?
```

### Common Issues

| Issue | Cause | Solution |
|-------|-------|----------|
| Hook not blocking | Git for Windows not installed | Deploy Git for Windows before this app |
| Win32 App fails to install | Insufficient permissions | Ensure Intune runs as SYSTEM |
| Proactive Remediation not running | Schedule not applied | Check Intune > Devices > Compliance assignments |
| macOS detection fails | Wrong file permissions | Re-run installer with `sudo` |

---

## Rollback Plan

If you need to uninstall:

### Windows (via Intune)

1. Navigate to **Intune** > **Apps** > **Windows** > Select the Git Security Hook app
2. Click **Uninstall** (if deployed as Win32 App)
3. Or manually on a machine:
   ```powershell
   & "C:\Program Files\Git\cmd\git.exe" config --system --unset core.hooksPath
   Remove-Item "C:\ProgramData\GitSecurityHook" -Recurse -Force
   ```

### macOS

```bash
sudo git config --system --unset core.hooksPath
sudo rm -rf /etc/git-security
```

### Linux

```bash
sudo git config --system --unset core.hooksPath
sudo rm -rf /etc/git-security
```

---

## Support

- **Issue:** Hook not enforcing
  - Check: `git config --system core.hooksPath`
  - Should point to the hook directory
  - Rerun detection/remediation scripts

- **Issue:** Audit logs not appearing
  - Check: Log directory exists and is writable
  - Check: Disk space available

- **Contact:** itsecurity@medsavana.com
