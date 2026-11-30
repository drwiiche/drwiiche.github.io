# Design: Self-hosted one-liner Windows HWID activation

**Date:** 2026-11-13
**Repo:** `drwiiche/drwiiche.github.io` (GitHub Pages → `www.brahimelmouden.com`)
**Status:** Draft v2 — awaiting owner approval
**Owner:** brahimelmouden.com

---

## 1. Intent and why

Today the owner's activation entry point is a 36-byte redirect:

```
irm https://get.activated.win | iex
```

Served from `https://www.brahimelmouden.com/office.txt`. Three problems with it:

1. The actual logic lives on a third-party host (`get.activated.win`). The owner's domain
   is not the source of truth for the command the owner hands out.
2. It opens MAS's **interactive menu** — the operator has to pick an option by hand.
3. It never states an outcome. Whatever MAS prints scrolls past in a window that closes
   itself two seconds later.

**Intent:** one command, on the owner's own domain, that activates Windows via HWID with
no menu, no arguments, and a readable verdict at the end.

```
irm https://www.brahimelmouden.com/activate.txt | iex
```

**Why now:** the owner wants their domain to be the thing that serves the script, and wants
the command to be a single paste with a visible result — suitable for handing to someone
else to run on a machine being prepared for testing.

---

## 2. Goals / non-goals / anti-goals

### Goals

| # | Goal |
|---|------|
| G1 | `irm https://www.brahimelmouden.com/activate.txt \| iex` runs end-to-end with no further input. |
| G2 | HWID is selected automatically; no menu is ever shown. |
| G3 | The final state is reported as an explicit result block (see §6), in **both** the operator's original console and the elevated window. |
| G4 | The owner must work without being admin up front (elevation handled automatically). |
| G5 | The payload is served from the owner's own domain. **No upstream fallback.** |
| G6 | The payload is verified by SHA-256 before it is ever executed. |

### Non-goals

- **Office activation.** Out of scope. The existing `office.txt` and `office.bat` are
  untouched and keep working exactly as they do now.
- **Upstream fallback URLs.** Explicitly declined by the owner (option B over option C).
- **Re-implementing MAS.** We ship MAS's own `MAS_AIO.cmd` unmodified.
- Any change to the Jekyll site design, theme, or content.

### Anti-goals — what would make this a failure

- The served payload's bytes differ from the pinned hash (breaks both the integrity check
  and MAS's own line-ending check).
- The command hangs on a prompt nobody can answer, or waits forever on a blackholed
  firewall.
- The command requires the operator to have already opened an admin console.
- The command finishes without saying whether the machine is licensed.
- The command claims "permanent" activation for a licence MAS itself would call temporary.
- The change breaks the existing site build.

---

## 3. Constraints

| Constraint | Consequence |
|---|---|
| Repo has `core.autocrlf=true` and no `.gitattributes` | Git rewrites CRLF→LF on commit. A CRLF payload would be corrupted in the published blob. **Requires `.gitattributes` with `*.cmd -text`.** |
| `MAS_AIO.cmd` is pure CRLF (19,304 CRLF, 0 bare LF, no BOM, trailing CRLF) | MAS aborts with *"Script either has LF line ending issue…"* if line endings change. Byte-exact delivery is mandatory. |
| Jekyll copies static files verbatim; dot-directories are not published | `.cmd` and `.txt` are published as-is if they carry no front matter. The payload must not start with `---`. |
| HWID needs admin rights | The bootstrap must self-elevate. |
| HWID needs Windows 10/11 (build ≥ 10240), not Server | MAS prints its own message and exits; the result block still reports the true state. |
| HWID needs outbound internet to Microsoft's licensing endpoints | MAS probes `licensing.mp.microsoft.com`, `login.live.com`, `purchase.mp.microsoft.com` on its retry path (L1020–L1027). `activation.sls.microsoft.com` is the **BatchActivation** endpoint used by the KMS/TSforge path, *not* HWID. A firewalled machine cannot activate. |
| PowerShell floor is **3.0** | `irm`/`Invoke-RestMethod` and `Get-CimInstance` are both 3.0+. HWID requires build ≥ 10240, which ships Windows PowerShell 5.1 — so 5.1 is the real-world floor. The script must not use `Get-FileHash` (4.0+) or `$PSVersionTable.PSEdition` unguarded. |

### Verified upstream facts (source of truth)

Read from `MAS_AIO.cmd` at pinned commit `6cfd6f455ffb4983ce567231d800f08c44c39f00`,
whose SHA-256 is `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`
— byte-identical to the release hash published by `get.activated.win`.

| Fact | Location |
|---|---|
| `-el` marks the process as already elevated, suppressing MAS's self-elevation relaunch | L133, L226 |
| Any argument containing `/` switches MAS into unattended mode | L137 |
| Unattended dispatch table: `/HWID` → HWID activation, `/Ohook` → Office, `/Z-` → TSforge, `/K-` → KMS | L398–L401 |
| `/S` sets `_silent=1>nul`, which becomes a **stdout redirection on the `call` line** — it silences the whole HWID call | L396 |
| `/HWID` sets `_act=1` → `_unattended=1` → no prompts inside HWID activation | L674, L680 |
| **Unattended mode jumps straight to `:skipQE` (L328), so MAS never reaches its own QuickEdit-disable / `conhost.exe`-relaunch block (L335–L347)** — MAS therefore stays in the current console and leaves QuickEdit enabled | L328, L335–L347, L349 |
| `-qedit` also skips that block — with `/HWID` it is **redundant belt-and-braces**, not the mechanism | L329 |
| In unattended mode MAS exits via `timeout /t 2 & exit /b` — it does **not** pause | L2255 |
| If not elevated, MAS prints *"This script needs admin rights"* and exits | L225–L231 |
| MAS's permanent-activation predicate: `LicenseStatus=1 AND GracePeriodRemaining=0 AND PartialProductKey IS NOT NULL AND LicenseDependsOn IS NULL`, with `Name` containing `Windows` | `:dk_checkperm` L1291–L1292 |
| MAS's friendly product label comes from `BrandingFormatString('%%WINDOWS_LONG%%')` (winbrand.dll), falling back to registry `ProductName` with a `Windows 10`→`Windows 11` substitution at build ≥ 22000 | `:dk_product` L1473–L1502 |

### Verified live on a real Windows 10 22H2 machine (build 19045)

| Observation | Value |
|---|---|
| Rows under the Windows AppID `55c92734-d682-4d71-983e-d6ec3f16059f` | **75** |
| Rows with a non-null `PartialProductKey` | **exactly 1** — `Windows(R), Professional edition` |
| That row | `LicenseStatus=1`, `GracePeriodRemaining=0`, `PartialProductKey=3V66T`, `LicenseDependsOn` empty, `ExpirationDate` empty, **`ActivationID` empty** |
| Registry `ProductName` | `Windows 10 Pro` |

**Consequences for the result block:** `ActivationID` is *not* a usable field (it is empty
on real HWID machines) and must not be displayed. `PartialProductKey` is a 5-character
token (`3V66T`), not a dashed 15-character key — it must not be padded into one. The
label must come from the registry, not from WMI's `Name` (`Windows(R), Professional
edition`).

---

## 4. Approaches considered

| | Approach | Trade-off | Verdict |
|---|---|---|---|
| **A** | Bootstrap only; payload pulled from upstream's three mirrors | Smallest repo, zero update burden — but fails on machines that can't reach GitHub/Azure | Rejected |
| **B** | Bootstrap **and** payload self-hosted on the owner's domain; no upstream fallback | +764 KB in the repo, owner owns the update cycle — in exchange the domain is the single source of truth and works on restricted networks | **Chosen** |
| **C** | Hybrid: own domain first, upstream as fallback | Best availability, but two sources to keep aligned | Rejected by owner |

---

## 5. Design

### 5.1 Files

| Path | Action | Notes |
|---|---|---|
| `.gitattributes` | **new** | `*.cmd -text` (critical: protects the CRLF payload from `autocrlf`) and `activate.txt text eol=lf` |
| `activate.txt` | **new** | The bootstrap PowerShell script |
| `mas/MAS_AIO.cmd` | **new** | Byte-exact copy of upstream `MAS_AIO.cmd` |
| `office.txt`, `office.bat` | **unchanged** | Existing Office flows keep working |
| `.agents/specs/` | **new** | This document (dot-prefixed → not published by Jekyll) |

`activate.txt` is a new filename so the existing `office.txt` URL — whose name promises
Office — is not silently repurposed for Windows.

### 5.2 Bootstrap flow (`activate.txt`)

Constants at the top of the file:

```
$ScriptUrl    = 'https://www.brahimelmouden.com/activate.txt'
$PayloadUrl   = 'https://www.brahimelmouden.com/mas/MAS_AIO.cmd'
$PayloadHash  = 'FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01'
$MastDeadline = 600          # seconds
```

**Step 1 — Elevation.**
Check admin membership via `[Security.Principal.WindowsPrincipal]`. If **not** admin:
print *"Requesting administrator privileges…"*, re-download the bootstrap to
`%TEMP%\masact_<guid>.ps1`, then

```powershell
Start-Process -FilePath (Join-Path $PSHOME $exeName) -Verb RunAs -Wait `
    -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File', $tmpPath
```

where `$exeName` is `pwsh.exe` when `$PSVersionTable.PSEdition -eq 'Core'`, else
`powershell.exe`. The parent waits (`-Wait`) so it cannot delete the temp file out from
under the child. After the child exits, the parent prints the relayed result block
(Step 6), then deletes the temp `.ps1` and returns.

**Step 2 — Download payload.**
`Invoke-WebRequest -Uri $PayloadUrl -OutFile $tmpCmd -TimeoutSec 120` where
`$tmpCmd = "%TEMP%\MAS_<guid>.cmd"`. Set TLS 1.2 first when the runtime supports it.
Verified: `-OutFile` reproduces the payload's SHA-256 exactly (the file is pure ASCII,
so there is no encoding round-trip risk).

**Step 3 — Verify.**
Compute SHA-256 over the **file bytes** with `[Security.Cryptography.SHA256]` (not
`Get-FileHash`, which is 4.0+), formatted as uppercase hex without dashes. On mismatch:
print the expected and the actual hash in red, delete the temp file, and **abort without
executing anything**.

**Step 4 — Run MAS unattended, in this console, under a deadline.**

```powershell
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName  = $env:ComSpec
$psi.Arguments = '/c ""{0}" /HWID -el"' -f $tmpCmd
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$proc = [System.Diagnostics.Process]::Start($psi)
$finished = $proc.WaitForExit($MastDeadline * 1000)
```

- `/HWID` → unattended HWID activation, no menu (G2).
- `-el` → suppress MAS's self-elevation relaunch; we are already admin.
- `-qedit` is **omitted**: `/HWID` already forces unattended mode, which skips MAS's
  relaunch block on its own. (Passing it is harmless but would imply a mechanism that is
  not the one doing the work.)
- Deliberately **no** `/S` — that flag redirects stdout and silences the whole call.

`ProcessStartInfo` is used rather than `Start-Process` because it gives correct quoting
for paths containing spaces and a real deadline. `UseShellExecute=false` +
`CreateNoWindow=true` makes the child inherit the current console, so MAS's output
appears inline above our result block.

**Deadline.** If `WaitForExit` returns `$false`, kill the process and record the verdict
state *"did not complete"* (§6). Rationale: MAS's retry-path `irm` calls carry no timeout,
so a blackholed firewall can stall it for minutes. 600 s is far longer than a healthy
HWID activation (typically 10–60 s) and still bounds the command.

**QuickEdit.** Before the call, set `HKCU\Console\QuickEdit = 0`; restore in a `finally`.
Rationale (corrected): unattended mode jumps to `:skipQE` *before* MAS's own
QuickEdit handling, so **nothing disables QuickEdit** — a stray mouse click would freeze
the console mid-run. Restore means *deleting* the value if it was previously absent, not
writing `1`.

**Step 5 — Result report.** See §6.

**Step 6 — Output and relay.**
The child prints the result block in the elevated window, then writes the same block to
`%TEMP%\masact_result_<guid>.txt`. The parent reads that file after `-Wait` and prints the
block again, so the verdict is visible in the operator's **original** console even
though the work happened in the elevated one (G3).

Then the child holds the window open so MAS's own diagnostics stay readable:
`Read-Host 'Press Enter to close'` **only when the host is interactive**; otherwise sleep
10 s and exit. Interactive is detected as `[Environment]::UserInteractive` and, where the
API exists (PS 4+/.NET 4.5+), `-not [Console]::IsInputRedirected`. A non-interactive host
must never block on a prompt.

All temp files are deleted in `finally` blocks.

### 5.3 Update cycle (MAS ships new versions)

Because the owner runs the payload themselves, updating is a deliberate three-step
operation, documented in a comment header inside `activate.txt`:

1. Replace `mas/MAS_AIO.cmd` with the new upstream version (byte-exact).
2. Recompute the hash: `Get-FileHash mas\MAS_AIO.cmd -Algorithm SHA256`.
3. Update `$PayloadHash` in `activate.txt`, and commit both files in the same commit.

The payload version is otherwise not visible to the operator, so the commit is the record.

---

## 6. The result block

### 6.1 Data source

```powershell
$winAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
$rows = @(Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='$winAppId'" |
          Where-Object { $_.PartialProductKey -and $_.Name -like '*Windows*' })
```

Filtering on a non-null `PartialProductKey` is what makes the selection reliable: of the
75 rows in the Windows AppID, **exactly one** carries an installed key (verified live).
Rows for uninstalled SKUs have no key and no meaningful licence status.

### 6.2 Verdict predicate — adopt MAS's own

```powershell
$perm    = $rows | Where-Object { $_.LicenseStatus -eq 1 -and
                                  $_.GracePeriodRemaining -eq 0 -and
                                  -not $_.LicenseDependsOn }
$licensed= $rows | Where-Object { $_.LicenseStatus -eq 1 }
```

This is MAS's `:dk_checkperm` test (L1291–L1292) verbatim. It matters: `LicenseStatus=1`
alone would let the block claim "permanent" for a temporary or grace-period licence that
MAS itself would not call permanent. Three states:

| State | Condition | Reported as |
|---|---|---|
| Permanent | `$perm` non-empty | `ACTIVATED - permanent digital license` |
| Temporary | `$licensed` non-empty, `$perm` empty | `ACTIVATED - temporary licence (grace period)` + expiry |
| Not activated | neither | `NOT ACTIVATED` |

A fourth state, `ACTIVATION DID NOT COMPLETE`, is reported when the Step 4 deadline was
hit — distinct from a genuine failure, so the operator can tell "blocked" from "failed".

### 6.3 Fields

| Field | Source | Note |
|---|---|---|
| Product label | registry `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProductName`, with `Windows 10` → `Windows 11` substituted at build ≥ 22000 | mirrors MAS `:dk_product` fallback; WMI's `Name` is *not* used |
| Status | §6.2 | |
| Partial key | `$row.PartialProductKey` | 5 characters, e.g. `3V66T` — displayed verbatim, never padded |
| Expiry | `$row.ExpirationDate` | empty → `None (permanent)` |
| Machine | `$env:COMPUTERNAME` | so a relayed block identifies which host it describes |
| MAS outcome | from Step 4 | `completed` / `did not complete` |

`ActivationID` is **not** displayed — it is empty on real HWID machines.

### 6.4 Format

```
============================================================
  ACTIVATION RESULT
============================================================
  Product       : Windows 11 Pro
  Status        : ACTIVATED - permanent digital license
  Partial key   : 3V66T
  Expiry        : None (permanent)
  Machine       : DESKTOP-ABC123
============================================================
```

On failure the `Status` line reads `NOT ACTIVATED` in red, with a reason line beneath it
(unlicensed / grace period / licensing servers unreachable), and MAS's own diagnostics
remain visible above the block.

---

## 7. Verification

**Pre-push, local.** The payload URL is overridable for exactly this purpose:

```
$env:MAS_ACTIVATE_PAYLOAD = 'http://localhost/brahimelmouden.com/mas/MAS_AIO.cmd'
```

The override is safe by construction: the SHA-256 check still gates execution, so the
override can only ever supply the same pinned bytes from a different location.

| # | Check | Expected |
|---|---|---|
| V1 | `Get-FileHash mas\MAS_AIO.cmd -Algorithm SHA256` | `FDB7D70A…6B9F01` |
| V2 | Byte scan of `mas\MAS_AIO.cmd` | 19,304 CRLF, 0 bare LF, no BOM, trailing CRLF |
| V3 | `git check-attr text -- mas/MAS_AIO.cmd` | `text: unset` (i.e. `-text` is in effect) |
| V4 | Hash the **staged blob**, not the working tree | equals V1 |
| V5 | `git status` after `git add` | no "LF will be replaced by CRLF" warning for the payload |
| V6 | Serve the repo through WAMP and run the one-liner with `MAS_ACTIVATE_PAYLOAD` pointed at the local copy | elevation prompt → MAS HWID flow → result block in the elevated window **and** relayed into the original console |
| V7 | Result block on a machine already activated | `ACTIVATED - permanent digital license`, partial key shown as 5 chars, no `ActivationID` line |
| V8 | Same run on a machine that is *not* activated | `NOT ACTIVATED`, MAS's diagnostics still on screen |
| V9 | A GitHub Pages build check | site builds; `/mas/MAS_AIO.cmd` and `/activate.txt` reachable |

**Post-push, live**

| # | Check | Expected |
|---|---|---|
| V10 | Download `https://www.brahimelmouden.com/mas/MAS_AIO.cmd` and hash the bytes | equals V1 — proves GitHub Pages served it byte-exact and `.gitattributes` worked |
| V11 | `irm https://www.brahimelmouden.com/activate.txt` | returns the bootstrap |
| V12 | End-to-end on a test VM | menu never appears; result block reports the true state |

V10 is the one that matters most — it is the check that would catch CRLF corruption
before a user hit it.

---

## 8. What's left to the builder

1. `git pull --ff-only` in `C:\wamp64\www\brahimelmouden.com` (done for this design;
   re-check for new upstream commits before implementing).
2. Write `.gitattributes`.
3. Write `activate.txt` per §5.2 / §6.
4. Copy the pinned `MAS_AIO.cmd` into `mas/`.
5. Run V1–V9.
6. Commit and push; run V10–V12.

**Open questions: none.** Scope (Windows only), payload source (self-hosted only),
filename (`activate.txt`) and elevation model were decided with the owner. The remaining
mechanical decisions (verdict predicate, field mapping, deadline, pause behaviour,
QuickEdit handling, pre-push test hook) were resolved against the pinned MAS source and
a live licensing store, and are recorded above.
