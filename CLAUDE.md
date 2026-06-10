# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Medsavana Git Push Security Hook — a cross-platform system-level Git hook that blocks all push attempts except to `git@bitbucket.org:medsavana/*` and `https://bitbucket.org/medsavana/*`. Deployed via Microsoft Intune (Windows/macOS) and Ansible/manual (Linux). Every push (allowed or blocked) is audit-logged.

**This is not a dev/build project.** There are no build steps, no test suites, no package managers. Work consists of: the core hook (`hooks/pre-push`), platform installers, detection/remediation scripts, and documentation.

---

## Core Architecture

### The Hook (`hooks/pre-push`)

The single source of truth for enforcement logic. It is:
- A **bash script** (not PowerShell) — runs on Windows (Git Bash/msys), macOS, and Linux
- **Embedded as a here-string** in each platform's installer (Windows PS1, macOS/Linux bash) to make installers self-contained
- Called by Git via `core.hooksPath` on every `git push`

**Key functions:**
- `is_allowed_remote()` — validates remote URL against `PATTERN_SSH` and `PATTERN_HTTPS` anchored regexes
- `write_log()` — appends to audit log with pipe-delimited format; log failures are non-blocking (fail-safe)
- `chain_to_local_hook()` — executes the repo's own `.git/hooks/pre-push` if present and executable
- `rotate_log_if_needed()` — rotates log at 10 MB

**URL validation patterns** (defined as `readonly` constants at the top):
```
PATTERN_SSH='^git@bitbucket\.org:medsavana/[A-Za-z0-9_][A-Za-z0-9_.-]*(\.git)?$'
PATTERN_HTTPS='^https://([A-Za-z0-9._~%-]+@)?bitbucket\.org/medsavana/[A-Za-z0-9_][A-Za-z0-9_.-]*(\.git)?$'
```

**OS detection** — uses `MSYSTEM`/`OSTYPE` env vars to determine log path:
- Windows: `%LOCALAPPDATA%/GitSecurityHook/git-push-audit.log`
- macOS/Linux: `~/.git-security/git-push-audit.log`

**Version marker** — `MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0` in the first line; used by detection scripts to verify hook integrity.

### Deployment Model

```
System Git Config (core.hooksPath)
           ↓
   Hooks directory (per platform):
     Windows: C:\ProgramData\GitSecurityHook\hooks\
     macOS:   /etc/git-security/hooks/
     Linux:   /etc/git-security/hooks/
           ↓
   On git push → pre-push hook validates remote URL
```

### Installers

Each platform installer:
1. Creates the hooks directory with restrictive permissions/ACLs
2. Writes the hook (from embedded here-string)
3. Sets `git config --system core.hooksPath` for ALL git installations found (handles Xcode CLT, Homebrew, system git)
4. Writes `install-manifest.json` (version, SHA256, install timestamp)

**Important:** The Windows and macOS installers embed the hook as a here-string. When modifying the hook, you must update BOTH `hooks/pre-push` AND the embedded string in each installer.

### Detection / Compliance

Detection scripts verify 5 criteria (exit 0 = compliant, exit 1 = non-compliant):
1. `install-manifest.json` exists
2. `pre-push` hook file exists
3. Hook contains correct `MEDSAVANA_SECURITY_HOOK_VERSION` marker
4. Hook SHA256 matches manifest
5. `git config --system core.hooksPath` points to the correct directory

The **Windows detection script** (`windows/Detect-GitSecurity.ps1`) runs hourly via Intune Proactive Remediation. The **remediation script** (`windows/Remediate-GitSecurity.ps1`) re-runs the installer idempotently.

---

## File Responsibilities

| File | Purpose |
|------|---------|
| `hooks/pre-push` | **Core enforcement logic** — single source of truth |
| `windows/Install-GitSecurity.ps1` | Windows installer (SYSTEM context); embeds hook as here-string |
| `windows/Detect-GitSecurity.ps1` | Intune detection (exit 0/1); verifies 5 compliance criteria |
| `windows/Remediate-GitSecurity.ps1` | Intune remediation; re-runs installer idempotently |
| `windows/Uninstall-GitSecurity.ps1` | Windows uninstall; removes hook dir, unsets `core.hooksPath` |
| `macos/install-git-security.sh` | macOS installer (root); embeds hook as here-string |
| `macos/detect-git-security.sh` | macOS detection (exit 0/1) |
| `macos/uninstall-git-security.sh` | macOS uninstall |
| `linux/install-git-security.sh` | Linux installer (root) |
| `linux/uninstall-git-security.sh` | Linux uninstall |

---

## Common Tasks

### Test the hook locally (any platform)

```bash
# After running the installer, test allowed remote
git remote add bitbucket git@bitbucket.org:medsavana/test.git
git push -u bitbucket main        # Should succeed

# Test blocked remote (should exit 1 and print block message)
git remote add github https://github.com/attacker/stolen.git
git push -u github main           # Should print "GIT PUSH BLOCKED BY SECURITY POLICY"

# Check audit log
# Windows:
type %LOCALAPPDATA%\GitSecurityHook\git-push-audit.log
# macOS/Linux:
cat ~/.git-security/git-push-audit.log
```

### Run detection manually

```powershell
# Windows
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\windows\Detect-GitSecurity.ps1
echo $LASTEXITCODE   # 0 = compliant, 1 = non-compliant

# macOS
sudo bash ./macos/detect-git-security.sh
echo $?
```

### Package for Intune (Windows)

```powershell
# On a Windows machine with Win32 Content Prep Tool
IntuneWinAppUtil.exe -c "C:\Packaging\GitSecurity" -s Install-GitSecurity.ps1 -o "C:\Packaging\Output"
# Output: GitSecurity.intunewin
```

### Modify the hook

1. Edit `hooks/pre-push` — this is the canonical source
2. Update the embedded hook string in `windows/Install-GitSecurity.ps1` (here-string `$HOOK_CONTENT`)
3. Update the embedded hook string in `macos/install-git-security.sh` (heredoc `HOOK_CONTENT`)
4. Update version constant `HOOK_VERSION` in all files if applicable
5. Update `MEDSAVANA_SECURITY_HOOK_VERSION` in all files

---

## Key Design Decisions

- **System-level enforcement** via `core.hooksPath` — not per-user `.gitconfig`
- **Log failures are non-blocking** — enforcement never blocked by a full disk
- **Hook embedded in installers** — installers are self-contained (no file copies needed during deploy)
- **SHA256 + version marker** — detection uses both for tamper evidence
- **ACLs on Windows** — `SYSTEM`/`BUILTIN\Administrators` = FullControl, `BUILTIN\Users` = ReadAndExecute only; users cannot modify the hook
- **Idempotent everything** — all installers and uninstallers can be run multiple times safely

## Override Vectors (documented risks)

1. `GIT_HOOKS_PATH` env var — Git respects it; hook won't fire; detectable via missing log entries
2. Per-user `core.hooksPath` in `~/.gitconfig` — mitigated by hourly Intune Proactive Remediation
3. Multiple git installations — installer configures all found (Xcode CLT, Homebrew, system)

---

## Contact

- **Email:** itsecurity@medsavana.com
- **Version:** 1.0.0 (2026-04-15)

---

---

## Workflow

### Para tareas simples
Sé directo: "Añade validación al form" — no necesitas explicar contexto.

### Para tareas complejas (>3 pasos)
1. Agent propone plan primero
2. Usuario confirma
3. Agent ejecuta
4. Agent verifica con tests

### Para cada tarea
1. **Plan** → Si son >3 pasos, escribir en `tasks/todo.md`
2. **Verify** → Confirmar antes de cambios grandes
3. **Execute** → Cambio más pequeño posible
4. **Test** → Ejecutar tests, verificar regression
5. **Document** → Actualizar si es necesario

---

## Code Quality

### SIEMPRE
- Código legible y mantenible
- Seguir convenciones del proyecto
- DRY — no duplicar lógica
- Validar input antes de procesar

### NUNCA
- Hardcodear credenciales o tokens
- "Hacky fixes" sin justificación
- Duplicar código sin razón
- Commits sin mensaje descriptivo

---

## Security

- **NUNCA hardcodear** credenciales — usar environment variables
- **NUNCA exponer** tokens en logs o errores
- **Validar input** antes de procesar
- Si hay secrets, usar `.env` y nunca commitearlo

---

## Self-Improvement

### Si cometes un error
1. Documentar en `lessons.md` — qué salió mal, por qué, cómo evitarlo
2. Actualizar este archivo si la convención no estaba clara
3. No repetir

### Si descubres algo útil
- Documentar en notas del proyecto
- Compartir con Jose si es relevante

---

## Token Optimization

### Hacer
- Agrupar múltiples requests en uno
- Editar en vez de reply (menos historial)
- Nuevo tema = nueva conversación
- Planificar en chat, construir en workspace

### Evitar
- Subir carpetas enteras — solo archivos necesarios
- Múltiples prompts cortos seguidos
- Usar Opus para tareas simples
- Mantener contexto irrelevante

**Budget:** ~88% de tokens en conversaciones largas = solo historial. Mantenerlo limpio.

---

## Resources

**Obsidian Vault:** `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/Saraiba/`

| Recurso | Ubicación en Vault |
|---------|---------------------|
| Best practices | `shared/coding-best-practices.md` |
| Optimization tips | `shared/claude-optimization-tips.md` |
| Skills docs | `shared/openclw-skills.md` |
| Guía coding agents | `shared/guia-coding-agents.md` |

---

## Contact

**Jose Maudisio** — @polidisio
**Issues:** Abrir en GitHub o preguntar en Telegram
