# Medsavana Git Push Security Hook

Prevents code exfiltration by blocking Git pushes to unauthorized repositories. Developers can only push to the company's Bitbucket organization (`medsavana`). All attempts (blocked and allowed) are logged.

## Features

- ✅ Enforces push-only to `git@bitbucket.org:medsavana/*` and `https://bitbucket.org/medsavana/*`
- ✅ Blocks all other destinations (GitHub, GitLab, personal repos, self-hosted)
- ✅ Cross-platform: Windows, macOS, Linux
- ✅ Audit logging with timestamp, user, remote URL, repo path
- ✅ Deployable via Microsoft Intune
- ✅ Automatic compliance detection and remediation

## Architecture

The security hook is installed at the **system level** via Git's `core.hooksPath` configuration,
ensuring it applies to all users on a machine regardless of personal `.gitconfig` settings.

```
System Git Config (core.hooksPath)
           ↓
    Git Hook installed at:
  - Windows: C:\ProgramData\GitSecurityHook\hooks\
  - macOS: /etc/git-security/hooks/
  - Linux: /etc/git-security/hooks/
           ↓
  On every `git push` → validate remote URL
           ↓
  Allowed? Log and permit. Blocked? Log and deny.
```

### Allowed URL Patterns

**SSH format:**
```
git@bitbucket.org:medsavana/<repo>[.git]
```

**HTTPS format:**
```
https://[username@]bitbucket.org/medsavana/<repo>[.git]
```

Any other destination is blocked and logged.

## Log Locations

- **Windows:** `%LOCALAPPDATA%\GitSecurityHook\git-push-audit.log`
- **macOS/Linux:** `~/.git-security/git-push-audit.log`

### Log Format

```
TIMESTAMP | USER | ACTION | REMOTE_NAME | REMOTE_URL | REPO_PATH | refs:N
```

Example:
```
2026-04-15T10:30:00+00:00 | jsmith | ALLOWED | origin | git@bitbucket.org:medsavana/api.git | /home/jsmith/projects/api | 2
2026-04-15T10:31:05+00:00 | jsmith | BLOCKED | upstream | https://github.com/jsmith/notes.git | /home/jsmith/personal/notes | 1
```

Logs rotate automatically at 10 MB (new file: `.log.1`).

## Deployment

### Windows via Intune

#### 1. Win32 App (Initial Installation)

**Prerequisites:**
- Git for Windows must be installed on all target machines
- IntuneWinAppUtil.exe available for packaging

**Package preparation:**
```powershell
IntuneWinAppUtil.exe -c "C:\Deploy\GitSecurity" -s Install-GitSecurity.ps1 -o "C:\Deploy\Output"
```

**Intune Configuration:**
| Setting | Value |
|---------|-------|
| Name | `Medsavana Git Push Security Hook v1.0.0` |
| Publisher | `Medsavana IT Security` |
| Install command | `powershell.exe -ExecutionPolicy Bypass -NoProfile -File Install-GitSecurity.ps1` |
| Uninstall command | `powershell.exe -ExecutionPolicy Bypass -NoProfile -Command "& { Remove-Item 'C:\ProgramData\GitSecurityHook' -Recurse -Force -ErrorAction SilentlyContinue; & 'C:\Program Files\Git\cmd\git.exe' config --system --unset core.hooksPath }"` |
| Install behavior | **System** |
| Device restart behavior | No specific action |
| Detection rule | Custom script → `Detect-GitSecurity.ps1` (exit 0 = compliant) |
| Assignment | All Devices or security group |

#### 2. Proactive Remediation (Ongoing Compliance)

**Intune Configuration:**
- **Name:** `Git Push Security Hook - Compliance`
- **Detection script:** `Detect-GitSecurity.ps1`
- **Remediation script:** `Remediate-GitSecurity.ps1`
- **Run as:** SYSTEM (64-bit PowerShell)
- **Schedule:** Every 1 hour
- **Assignment:** Same as Win32 App

This runs hourly to:
- Detect if the hook is missing or tampered with
- Automatically fix non-compliant installations
- Ensure users cannot bypass by modifying their `.gitconfig`

### macOS via Intune

**Configuration:**
- **Name:** `Medsavana Git Push Security Hook - macOS`
- **Script:** `macos/install-git-security.sh`
- **Run as:** Root
- **Frequency:** Daily (idempotent)
- **Detection:** Custom Attribute shell script running `macos/detect-git-security.sh`
- **Assignment:** All macOS devices

The installer handles both Xcode Command Line Tools and Homebrew git installations.

### Linux via MDM / Manual

**Deployment options:**
1. **Ansible playbook:**
   ```yaml
   - name: Install Medsavana Git security hook
     script: linux/install-git-security.sh
     become: yes
   ```

2. **Manual deployment:**
   ```bash
   sudo bash linux/install-git-security.sh
   ```

3. **Systemd unit (auto-remediation):**
   Create `/etc/systemd/system/git-security-hook.service`:
   ```ini
   [Unit]
   Description=Medsavana Git Security Hook Installer
   After=network.target

   [Service]
   Type=oneshot
   ExecStart=/usr/local/bin/install-git-security.sh
   User=root

   [Install]
   WantedBy=multi-user.target
   ```

## Testing

### Windows Test

```powershell
# Run installer as admin
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\windows\Install-GitSecurity.ps1

# Verify installation
git config --system core.hooksPath

# Test with allowed remote (should succeed)
cd C:\repos\myproject
git remote add origin git@bitbucket.org:medsavana/test.git
git push -u origin main  # Should succeed

# Test with blocked remote (should fail)
git remote add evil https://github.com/attacker/stolen.git
git push -u evil main
# Expected: "GIT PUSH BLOCKED BY SECURITY POLICY"

# Check log
type %LOCALAPPDATA%\GitSecurityHook\git-push-audit.log
```

### macOS Test

```bash
# Run installer as root
sudo bash ./macos/install-git-security.sh

# Verify installation
git config --system core.hooksPath

# Test with allowed/blocked remotes (same as Windows)
cd ~/projects/myproject
git remote add bitbucket git@bitbucket.org:medsavana/test.git
git push -u bitbucket main  # Should succeed

git remote add github https://github.com/attacker/stolen.git
git push -u github main  # Should fail

# Check log
tail ~/.git-security/git-push-audit.log
```

### Linux Test

```bash
# Run installer as root
sudo bash ./linux/install-git-security.sh

# Same verification steps as macOS
```

## Uninstallation / Rollback

If you need to remove the Git Security Hook from a machine:

### macOS

```bash
# Manual uninstall
sudo bash ./macos/uninstall-git-security.sh

# Via Intune: Create a shell script deployment with this command
# Run as: Root
# Execution frequency: Once (on demand)
```

### Windows

```powershell
# Manual uninstall
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\windows\Uninstall-GitSecurity.ps1

# Via Intune: Add to existing Win32 App
# Uninstall command: powershell.exe -ExecutionPolicy Bypass -NoProfile -File Uninstall-GitSecurity.ps1
# Install behavior: System
```

### Linux

```bash
# Manual uninstall
sudo bash ./linux/uninstall-git-security.sh

# Via Ansible:
# - name: Uninstall Medsavana Git security hook
#   script: linux/uninstall-git-security.sh
#   become: yes
```

**Note:** Uninstall scripts are idempotent — running them multiple times is safe. User audit logs in `~/.git-security/` are preserved for forensic purposes.

---

## File Structure

```
ScriptWrapper/
├── hooks/
│   └── pre-push                          # Core bash hook (cross-platform)
├── windows/
│   ├── Install-GitSecurity.ps1           # Win32 App installer (SYSTEM)
│   ├── Detect-GitSecurity.ps1            # Detection script (Intune)
│   ├── Remediate-GitSecurity.ps1         # Remediation script (Intune)
│   └── Uninstall-GitSecurity.ps1         # Uninstall script (SYSTEM)
├── macos/
│   ├── install-git-security.sh           # macOS installer (root)
│   ├── detect-git-security.sh            # Detection script
│   └── uninstall-git-security.sh         # Uninstall script (root)
├── linux/
│   ├── install-git-security.sh           # Linux installer (root)
│   └── uninstall-git-security.sh         # Uninstall script (root)
└── README.md                             # This file
```

## Security Considerations

### Override Vectors

1. **User `.gitconfig`:** Users can set `core.hooksPath` in their personal `~/.gitconfig` to bypass the system hook.
   - **Mitigation:** Proactive Remediation runs hourly and also forces `git config --global` for all users.

2. **`GIT_HOOKS_PATH` environment variable:** Git respects this env var and will override `core.hooksPath`.
   - **Mitigation:** This is detectable in the audit log (absence of ALLOWED entries). Enforce via shell profile restrictions or document as acceptable risk.

3. **Multiple git installations:** VS Code, Scoop, Chocolatey, Homebrew may each have their own git binary.
   - **Mitigation:** Installer detects and configures all common git paths.

4. **Direct git binary replacement:** A user could replace `git.exe` or `/usr/bin/git` with a version that doesn't use the hook.
   - **Mitigation:** File integrity monitoring and DLP policies on executables.

### Audit and Compliance

All push attempts are logged with:
- Exact timestamp
- OS username
- Remote URL (helps identify unauthorized destinations)
- Repository path
- Action taken (ALLOWED/BLOCKED)

Use logs for:
- Compliance audits
- Forensic investigation of data exfiltration attempts
- Identifying patterns of policy violations

## Troubleshooting

### Hook not enforcing on Windows

1. Verify Git for Windows is installed: `where git`
2. Check hook file exists: `dir C:\ProgramData\GitSecurityHook\hooks\pre-push`
3. Check system git config: `git config --system core.hooksPath`
   - Should return: `C:/ProgramData/GitSecurityHook/hooks`
4. Run detection script manually:
   ```powershell
   powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\windows\Detect-GitSecurity.ps1
   # Exit code 0 = compliant, 1 = non-compliant
   ```

### Log file not created

The hook creates the log directory on first use. If the log is still missing after a push attempt:
1. Check file system permissions: user should have write access to `~/.git-security` (macOS/Linux) or `%LOCALAPPDATA%` (Windows)
2. Check disk space
3. Verify hook file has execute permissions

### Hook blocks legitimate repo

Verify the remote URL matches the allowed patterns exactly:
- `git remote -v` shows exact URL
- Compare against patterns in this README

If legitimate use case: contact `itsecurity@medsavana.com` to discuss whitelisting.

## Support

For issues or questions:
- **Email:** itsecurity@medsavana.com
- **Intune detection:** Check the compliance dashboard for non-compliant devices
- **Logs:** Analyze `*-audit.log` files for push attempts

## Version History

- **1.0.0** (2026-04-15) — Initial release
  - Windows, macOS, Linux support
  - Intune deployment with Proactive Remediation
  - Full audit logging
  - Automatic compliance detection/remediation
