# Propuesta: Claude Code Enterprise Lockdown

> **Objetivo:** Bloquear el acceso a Claude Code mediante cuentas personales (OAuth) y forzar el uso exclusivo de API keys gestionadas por la organización, desplegado via la misma infraestructura Intune/MDM existente.

---

## 1. Contexto y Problema

Claude Code permite autenticarse de dos formas:

| Método | Descripción | Riesgo |
|--------|-------------|--------|
| **OAuth interactivo** | Login via navegador con cuenta personal (Claude.ai) | Exfiltración de código via prompts a cuentas no auditadas |
| **API Key (`ANTHROPIC_API_KEY`)** | Credencial estática org-managed | Control total sobre acceso y auditoría |

No existe un toggle nativo de "bloquear cuentas personales". El mecanismo de enforcement es forzar la presencia de `ANTHROPIC_API_KEY` en el entorno — cuando está presente, displacea completamente el flujo OAuth interactivo.

**Objetivo:** Que un empleado en entorno laboral solo pueda usar Claude Code con la API key de la organización, no con su cuenta personal.

---

## 2. Arquitectura

```
Intune MDM (Windows) / macOS plist / Linux Ansible
│
├─ C:\ProgramData\ClaudeCodeSecurity\managed-settings.json
│     ANTHROPIC_API_KEY=sk-ant-tu-org-key
│     ANTHROPIC_BASE_URL=https://api.anthropic.com/
│     allowPermissionBypass: false
│
├─ C:\ProgramData\ClaudeCodeSecurity\hooks\pre-run   (bash enforcement hook)
│     Valida ANTHROPIC_API_KEY presente + formato sk-ant-*
│     Bloquea ANTHROPIC_BASE_URL override
│     Bloquea --dangerously-skip-permissions
│     Audit logging → %LOCALAPPDATA%\ClaudeCodeSecurity\audit.log
│
└─ Intune Proactive Remediation (cada 1 hora):
      Detect-ClaudeCodeSecurity.ps1  → exit 0=compliant, 1=no-compliant
      Remediate-ClaudeCodeSecurity.ps1 → re-instala si no-compliant
```

**Pattern idéntico al Git Hook existente** — mismo flujo detection/remediation, mismo here-string embedding, mismo SHA256 tracking.

---

## 3. Componentes

### 3.1 Enforcement Hook (`pre-run`)

Script bash que se ejecuta **antes** de cada invocación de Claude Code.

```
check_api_key()
  ├─ ANTHROPIC_API_KEY esta seteada? → si no: BLOCK "NO API KEY DETECTED", exit 1
  ├─ Empieza con "sk-ant-"? → si no: BLOCK "INVALID KEY FORMAT", exit 1
  └─ Log: "API key validated"

check_base_url()
  └─ ANTHROPIC_BASE_URL override detectado? → si sí: BLOCK "BASE URL OVERRIDE", exit 1

check_permissions_bypass()
  └─ "$@" contiene --dangerously-skip-permissions? → si sí: BLOCK "PERMISSIONS BYPASS", exit 1

write_audit() → pipe-delimited log a ~/.claude-code-security/audit.log
exit 0 → allow
```

### 3.2 Managed Settings (`managed-settings.json`)

```json
{
  "version": "1.0.0",
  "strict": true,
  "apiKeyPolicy": {
    "enforceApiKeyEnvVar": true,
    "requiredEnvVars": {
      "ANTHROPIC_API_KEY": "",
      "ANTHROPIC_BASE_URL": "https://api.anthropic.com/"
    },
    "blockBaseUrlOverride": true,
    "allowKeyRotation": true,
    "vaultConnector": "apiKeyHelper"
  },
  "authPolicy": {
    "blockOAuthLogin": true,
    "allowedAuthModes": ["api-key"]
  },
  "permissionsPolicy": {
    "allowPermissionBypass": false
  },
  "audit": {
    "enabled": true,
    "logPath": "%LOCALAPPDATA%/ClaudeCodeSecurity/audit.log",
    "maxBytes": 10485760
  },
  "installedAt": "2026-04-20T00:00:00Z"
}
```

### 3.3 Detection Script (5-point compliance check)

Igual al Git Hook:

| # | Check | Fallo si |
|---|-------|----------|
| 1 | `install-manifest.json` existe | Manifest missing |
| 2 | `managed-settings.json` existe | Settings missing |
| 3 | Version marker `"version": "1.0.0"` presente | Version mismatch |
| 4 | SHA256(settings) == manifest.settingsSha256 | Tamper detected |
| 5 | Hook existe con `MEDSAVANA_SECURITY_HOOK_VERSION=1.0.0` | Hook missing/tampered |

**Adicional (Check 6 — ANTHROPIC_BASE_URL bypass):**
El detection script también escanea archivos de perfil del usuario buscando overrides:
- `~/.bashrc`, `~/.zshrc`, `~/.profile`
- `~/.claude/settings.json`

### 3.4 apiKeyHelper (opcional, post-deploy)

Companion script para rotación de keys desde vault (AWS Secrets Manager, 1Password, HashiCorp Vault).

```bash
apiKeyHelper get [--key-name=claude-org-key]
apiKeyHelper validate --key=$ANTHROPIC_API_KEY
apiKeyHelper rotate --key-name=claude-org-key
```

---

## 4. Estructura de archivos

```
ScriptWrapper/
├── CLAUDE.md                                      # Update con nueva sección
│
├── windows/
│   ├── Install-ClaudeCodeSecurity.ps1            # NEW
│   ├── Detect-ClaudeCodeSecurity.ps1             # NEW
│   ├── Remediate-ClaudeCodeSecurity.ps1          # NEW
│   └── Uninstall-ClaudeCodeSecurity.ps1          # NEW
│
├── macos/
│   ├── install-claude-code-security.sh           # NEW
│   ├── detect-claude-code-security.sh            # NEW
│   └── uninstall-claude-code-security.sh          # NEW
│
├── linux/
│   ├── install-claude-code-security.sh            # NEW
│   ├── detect-claude-code-security.sh             # NEW
│   └── uninstall-claude-code-security.sh           # NEW
│
└── claude-code-security/
    └── managed-settings.json                      # Reference canonical policy
```

---

## 5. Vector de bypass y mitigaciones

| Vector | Descripción | Mitigación |
|--------|-------------|------------|
| `ANTHROPIC_API_KEY` no seteado | Usuario inicia sin key, cae a OAuth | Intune: environment policy fuerza la key |
| `ANTHROPIC_BASE_URL` override | Usuario routing a proxy propio | Hook blocks + detection script scannea perfiles |
| `--dangerously-skip-permissions` | Usuario evade prompts | Hook blocks + `allowPermissionBypass: false` |
| Hook replaced/modified | Usuario modifica el hook | SHA256 check en detection + ACLs NTFS |
| User-level `.claude.json` | Config local con credenciales OAuth | `core.hooksPath` a nivel sistema, no per-user |

---

## 6. Limitaciones conocidas

1. **`ANTHROPIC_BASE_URL` con server-managed settings:** Las server-managed settings (desde admin.claude.ai) no aplican cuando el usuario usa `ANTHROPIC_BASE_URL` pointing a un third-party provider. Las settings de MDM (Intune) ofrecen protección más fuerte.

2. **No hay "allowlist de cuentas":** No existe mecanismo nativo para especificar qué cuentas están permitidas. Lo que se hace es forzar que solo la API key org esté disponible — el usuario sin esa key no tiene cómo autenticarse.

3. **Si el usuario tiene root/admin local:** Puede modificar archivos de sistema. Mitigado por: SHA256 detection + Intune remediación hourly + ACLs (Windows: SYSTEM/Admin FullControl, Users ReadOnly).

---

## 7. Orden de implementación sugerido

```
Fase 1 — Windows (4-8h)
  1. Install-ClaudeCodeSecurity.ps1
  2. Detect-ClaudeCodeSecurity.ps1
  3. Remediate-ClaudeCodeSecurity.ps1
  4. Uninstall-ClaudeCodeSecurity.ps1
  5. Package .intunewin para Intune

Fase 2 — macOS (2-4h)
  6. install-claude-code-security.sh
  7. detect-claude-code-security.sh
  8. uninstall-claude-code-security.sh

Fase 3 — Linux (1-2h)
  9. install-claude-code-security.sh
  10. detect-claude-code-security.sh
  11. uninstall-claude-code-security.sh

Fase 4 — Docs (1h)
  12. Update CLAUDE.md con nueva sección
  13. Agregar a FILE_MANIFEST.txt

Fase 5 — apiKeyHelper (opcional, post-initial deploy)
  14. apiKeyHelper para AWS Secrets Manager / 1Password
```

---

## 8. Prueba de enforcement

```bash
# Test 1: Con API key org → debe pasar
$ env:ANTHROPIC_API_KEY = "sk-ant-api03xxx..."
bash C:\ProgramData\ClaudeCodeSecurity\hooks\pre-run
# Expected: exit 0, "Claude Code invocation allowed"

# Test 2: Sin API key → debe bloquear
bash C:\ProgramData\ClaudeCodeSecurity\hooks\pre-run
# Expected: exit 1, "CLAUDE CODE BLOCKED — NO API KEY DETECTED"

# Test 3: Con key personal (no sk-ant-) → debe bloquear
$ env:ANTHROPIC_API_KEY = "sk-proj-xxxx..."
bash C:\ProgramData\ClaudeCodeSecurity\hooks\pre-run
# Expected: exit 1, "CLAUDE CODE BLOCKED — INVALID API KEY FORMAT"

# Test 4: Detection script
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\Detect-ClaudeCodeSecurity.ps1
echo $LASTEXITCODE   # 0 = compliant, 1 = non-compliant
```

---

## 9. Consideraciones legales / compliance

- **Auditoría:** Todo evento (allow o block) se loguea con timestamp + usuario + acción. Compatible con requisitos de SOC2/ISO27001.
- **Notificación:** El mensaje de bloqueo incluye `itsecurity@medsavana.com` para que el empleado sepa cómo solicitar acceso legítimo.
- **Gobernanza:** La API key org puede revocarse inmediatamente desde el dashboard de Anthropic si hay incidente.

---

## Contacto

- **IT Security:** itsecurity@medsavana.com
- **Versión propuesta:** 1.0.0
- **Fecha:** 2026-04-20
