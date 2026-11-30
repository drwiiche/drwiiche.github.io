# Self-hosted HWID one-liner — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `irm https://www.brahimelmouden.com/activate.txt | iex` — a one-liner on the owner's own domain that auto-selects Windows HWID activation and prints a verified result block.

**Architecture:** A single self-contained PowerShell file (`activate.txt`) is served as static text by GitHub Pages. It downloads a byte-exact, SHA-256-pinned copy of upstream's `MAS_AIO.cmd` from the same domain, runs it unattended with `/HWID` in the current console under a deadline, then reports the machine's real licence state. The verdict logic is split into pure functions so it can be unit-tested without touching the machine.

**Tech Stack:** PowerShell 5.1 (Windows 10/11), Pester 3.4.0 (bundled with Windows), GitHub Pages + Jekyll, Git.

**Spec:** `.agents/specs/2026-11-13-hwid-activation-one-liner-design.md` — read it before starting; this plan implements it and does not restate it.

**Plan location note:** saved under `.agents/plans/` rather than `docs/superpowers/plans/` — this repo is a Jekyll site, so a `docs/` folder would be published to the live domain. `.agents/` is dot-prefixed and therefore not published, matching the repo's existing `.agents/skills/` convention.

---

## Global Constraints

These apply to every task. Values are verbatim from the spec.

- **Payload SHA-256:** `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`
- **Payload source:** `https://www.brahimelmouden.com/mas/MAS_AIO.cmd` — self-hosted only, **no upstream fallback**
- **Payload size:** 764,880 bytes. **Line endings:** 19,304 CRLF, 0 bare LF, no BOM, trailing CRLF.
- **Entry point:** `https://www.brahimelmouden.com/activate.txt` — must not start with `---` (Jekyll front matter) and must contain no `{{` or `{%` (Liquid).
- **MAS arguments:** exactly `/HWID -el`. **No `/S`** (it redirects stdout and silences the call). **No `-qedit`** (redundant — `/HWID` already forces unattended mode).
- **MAS deadline:** 600 seconds.
- **PowerShell floor:** 3.0. Do **not** use `Get-FileHash` (4.0+). Do **not** use `$PSVersionTable.PSEdition` without a guard.
- **Windows AppID:** `55c92734-d682-4d71-983e-d6ec3f16059f`
- **Permanent-activation predicate** (verbatim from MAS `:dk_checkperm`, L1291–L1292): `LicenseStatus -eq 1 AND GracePeriodRemaining -eq 0 AND PartialProductKey IS NOT NULL AND LicenseDependsOn IS NULL`, with `Name` containing `Windows`.
- **Row selection:** only rows with a non-null `PartialProductKey` and `Name` like `*Windows*` — of the 75 rows in that AppID, exactly one carries an installed key.
- **Product label:** registry `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProductName`, with `Windows 10` → `Windows 11` substituted when build ≥ 22000. **Never** use WMI's `Name` field for the label.
- **`ActivationID` must never be displayed** — it is empty on real HWID machines.
- **`PartialProductKey` must never be padded** — it is a 5-character token (`3V66T`).
- **Test framework:** Pester 3.4.0, **v3 assertion syntax** (`Should Be`, `Should Not BeNullOrEmpty`, `Should Match`, `Should Exist`) — not v4/5 syntax (`Should -Be`).
- **Never** commit `office.txt` or `office.bat` changes — existing Office flows are out of scope.

---

## Review Focus

Failure modes the spec implies that the obvious happy-path test would miss. Each line gets a test in the task that owns the code.

1. **Machine already activated before the run** → verdict must be `Permanent`, not `NotActivated`. The script must not mis-report a pre-activated machine.
2. **Grace-period / temporary licence** (`LicenseStatus=1`, `GracePeriodRemaining>0`) → must **not** be reported as permanent. This is the exact trap MAS's stricter predicate exists for.
3. **75 rows in the Windows AppID, only one with a partial key** → must select the row with the installed key, not `Select-Object -First 1` over an unordered result.
4. **Windows 11 build ≥ 22000 where the registry still reads "Windows 10 Pro"** → the label must read "Windows 11 Pro".
5. **Payload corrupted in transit (hash mismatch)** → must abort **without executing** anything, and must print both hashes.
6. **Payload committed with LF line endings** (what `core.autocrlf=true` does to a CRLF file) → hash mismatch → abort. Also caught pre-push by the repo check.
7. **Blackholed firewall, licensing endpoints unreachable** → must not hang forever; verdict must be "did not complete", distinct from "not activated".
8. **Non-interactive host (stdin redirected)** → must never block on a `Read-Host` prompt.
9. **`HKCU\Console\QuickEdit` absent before the run** → restore must **delete** the value, not write `1` back.
10. **`$env:MAS_ACTIVATE_PAYLOAD` pointed at a different host** → must still be hash-gated; the override can only ever supply the same pinned bytes.

---

## File Structure

| Path | Responsibility | Published to the live site? |
|---|---|---|
| `.gitattributes` | Protects the CRLF payload from `core.autocrlf` normalisation | No (dot-prefixed) |
| `activate.txt` | The bootstrap: constants, pure helpers, main flow, guarded entry point | **Yes** — this is the entry point |
| `mas/MAS_AIO.cmd` | Byte-exact copy of upstream's payload | **Yes** — this is the payload |
| `.agents/tests/activate.Tests.ps1` | Pester 3.4 unit tests for `activate.txt`'s pure functions | No (dot-prefixed) |
| `.agents/tests/verify-repo.ps1` | Repo + payload integrity checklist (hash, line endings, git attributes) | No (dot-prefixed) |

`.agents/tests/` is dot-prefixed so Jekyll never publishes the test suite to the live domain.

---

## Task 1: Repository guards and pinned payload

**Files:**
- Create: `.gitattributes`
- Create: `mas/MAS_AIO.cmd`
- Create: `.agents/tests/verify-repo.ps1`
- Modify: none

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `mas/MAS_AIO.cmd` (the payload later tasks download and hash) and `.gitattributes`, whose effect later tasks' V3/V5 checks depend on.

- [ ] **Step 1: Write the failing repo-check script**

Create `.agents/tests/verify-repo.ps1` — a plain PowerShell script (no Pester) that prints one `PASS`/`FAIL` line per check and exits `1` if any check fails. It must resolve the repo root as the parent of its own `$PSScriptRoot`, so it works from any working directory.

Checks to implement, in this order:

| # | Check | Expected |
|---|---|---|
| R1 | `mas/MAS_AIO.cmd` exists | present |
| R2 | SHA-256 of `mas/MAS_AIO.cmd` | `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01` |
| R3 | Byte scan: CRLF count | 19304 |
| R4 | Byte scan: bare LF count | 0 |
| R5 | Byte scan: first 3 bytes | not a BOM (`64,58,58`) |
| R6 | Byte scan: last 2 bytes | `13,10` |
| R7 | File size | 764880 |
| R8 | `git check-attr text -- mas/MAS_AIO.cmd` | contains `text: unset` |
| R9 | `git check-attr eol -- mas/MAS_AIO.cmd` | contains `eol: unset` |
| R10 | `git ls-files --error-unmatch mas/MAS_AIO.cmd` | tracked (run only after staging) |

Read the file as raw bytes via `[IO.File]::ReadAllBytes` for R3–R7; count `0x0D 0x0A` pairs and lone `0x0A` bytes in one pass. Compute R2 with `[Security.Cryptography.SHA256]::Create()` over the same byte array (do **not** use `Get-FileHash`).

R10 must not fail the run when the file is not yet staged — report it as `SKIP` in that case and only fail on a genuine git error.

- [ ] **Step 2: Run the repo-check script and verify it fails**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File .agents\tests\verify-repo.ps1`
Expected: FAIL on R1/R2 (no payload yet) and PASS on nothing. Exit code `1`.

- [ ] **Step 3: Write `.gitattributes`**

```
*.cmd -text
activate.txt text eol=lf
```

- [ ] **Step 4: Add the payload**

Copy the pinned upstream file byte-for-byte into `mas/MAS_AIO.cmd`. Create `mas/` first.

If the upstream copy is not already on disk, fetch it from
`https://raw.githubusercontent.com/massgravel/Microsoft-Activation-Scripts/6cfd6f455ffb4983ce567231d800f08c44c39f00/MAS/All-In-One-Version-KL/MAS_AIO.cmd`
and confirm its SHA-256 equals the pinned value **before** saving it. Do not edit, re-save,
or re-encode it — every byte matters.

- [ ] **Step 5: Run the repo-check script and verify it passes**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File .agents\tests\verify-repo.ps1`
Expected: R1–R9 PASS, R10 SKIP. Exit code `0`.

- [ ] **Step 6: Stage and confirm the blob is byte-identical**

Run:
```
git add .gitattributes mas/MAS_AIO.cmd
git show :mas/MAS_AIO.cmd > $env:TEMP\staged_payload.cmd
powershell -NoProfile -Command "(Get-FileHash $env:TEMP\staged_payload.cmd -Algorithm SHA256).Hash"
```
Expected: `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`.

This is the check that proves `.gitattributes` worked. If it fails, the payload was
normalised on the way into the index — fix `.gitattributes` before continuing.

- [ ] **Step 7: Re-run the repo-check script**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File .agents\tests\verify-repo.ps1`
Expected: all checks PASS including R10 (now tracked). Exit code `0`.

- [ ] **Step 8: Commit**

```
git add .gitattributes mas/MAS_AIO.cmd .agents/tests/verify-repo.ps1
git commit -m "chore(repo): pin MAS payload and protect it from CRLF normalisation"
```

---

## Task 2: Verdict and product-label logic

**Files:**
- Create: `activate.txt` (functions only for now — the entry point comes in Task 4)
- Create: `.agents/tests/activate.Tests.ps1`

**Interfaces:**
- Consumes: nothing from earlier tasks (pure logic, no file I/O).
- Produces:
  - `Get-ActivationVerdict([object[]]$Rows) : [hashtable]` — returns `@{ State = 'Permanent'|'Temporary'|'NotActivated'; Reason = <string>; Row = <row or $null> }`
  - `Get-ProductLabel([string]$ProductName, [int]$Build) : [string]`
  - Both are consumed by `Format-ResultBlock` in Task 3.

- [ ] **Step 1: Write the failing tests**

Create `.agents/tests/activate.Tests.ps1`. Dot-source the script under test at the top of
the file:

```powershell
$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptUnderTest = Join-Path $repoRoot 'activate.txt'
. $scriptUnderTest
```

> **Note for the implementer:** dot-sourcing `activate.txt` must NOT execute the
> activation flow. That is guaranteed by the guarded entry point added in Task 4. Until
> Task 4 lands, `activate.txt` in this task contains function definitions only — no
> top-level executable statements.

Use Pester **v3** syntax. Build a helper that fabricates a CIM-shaped row:

```powershell
function New-LicRow {
    param($Name = 'Windows(R), Professional edition',
          $LicenseStatus = 1,
          $GracePeriodRemaining = 0,
          $PartialProductKey = '3V66T',
          $LicenseDependsOn = $null,
          $ExpirationDate = $null)
    [pscustomobject]@{
        Name = $Name; LicenseStatus = $LicenseStatus
        GracePeriodRemaining = $GracePeriodRemaining
        PartialProductKey = $PartialProductKey
        LicenseDependsOn = $LicenseDependsOn; ExpirationDate = $ExpirationDate
    }
}
```

Tests, each asserting one thing:

| # | Test name | Input | Assertion |
|---|---|---|---|
| T1 | `reports permanent activation for a hardware-locked licence` | one row: status 1, grace 0, key `3V66T`, dependsOn `$null` | `State` `Should Be 'Permanent'` |
| T2 | `does not report a grace-period licence as permanent` | one row: status 1, grace 120, key set | `State` `Should Be 'Temporary'` |
| T3 | `reports not activated when no row is licensed` | one row: status 0, key set | `State` `Should Be 'NotActivated'` |
| T4 | `ignores rows without an installed product key` | 2 rows — one with key and status 1, one without a key and status 1 | `State` `Should Be 'Permanent'`, and `Row.PartialProductKey` `Should Be '3V66T'` |
| T5 | `selects the row that carries the key when many rows are present` | 3 rows, only the 3rd has a key | `Row.PartialProductKey` `Should Be '3V66T'` |
| T6 | `ignores non-Windows products` | 2 rows, one named `Office 16, ...` with key + status 1, one Windows row with key + status 0 | `State` `Should Be 'NotActivated'` |
| T7 | `treats a licence that depends on another as temporary` | one row: status 1, grace 0, key set, `LicenseDependsOn` = `('SOMETHING')` | `State` `Should Be 'Temporary'` |
| T8 | `labels a build-22000 machine as Windows 11` | `Get-ProductLabel 'Windows 10 Pro' 22631` | `Should Be 'Windows 11 Pro'` |
| T9 | `labels a build-19045 machine as Windows 10` | `Get-ProductLabel 'Windows 10 Pro' 19045` | `Should Be 'Windows 10 Pro'` |
| T10 | `leaves other product names untouched` | `Get-ProductLabel 'Windows Server 2022 Standard' 20348` | `Should Be 'Windows Server 2022 Standard'` |
| T11 | `falls back to a placeholder when the registry name is missing` | `Get-ProductLabel '' 19045` | `Should Not BeNullOrEmpty` |

- [ ] **Step 2: Run the tests and verify they fail**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: FAIL — `Get-ActivationVerdict` / `Get-ProductLabel` are not defined.

- [ ] **Step 3: Implement the two functions in `activate.txt`**

`activate.txt` starts with a comment header stating the command, the update procedure
(§5.3 of the spec: replace the payload, recompute the SHA-256, update the constant,
commit both), and that the script is pinned to a specific upstream MAS version.

`Get-ActivationVerdict([object[]]$Rows) : [hashtable]`
- Filter to rows where `PartialProductKey` is non-empty **and** `Name` matches `*Windows*`.
- `Permanent` when a filtered row has `LicenseStatus -eq 1`, `GracePeriodRemaining -eq 0`, and `LicenseDependsOn` empty/null.
- `Temporary` when no permanent row exists but a filtered row has `LicenseStatus -eq 1`.
- `NotActivated` otherwise.
- `Row` is the first row matching the chosen state, in input order.
- `Reason` is a short human phrase per state.
- Compare `LicenseDependsOn` for emptiness in a way that treats `$null`, `''` and an empty collection alike, but a non-empty collection as present.
- Treat `GracePeriodRemaining` of `$null` as `0`.

`Get-ProductLabel([string]$ProductName, [int]$Build) : [string]`
- Empty/null input → a non-empty placeholder.
- Build ≥ 22000 → replace `Windows 10` with `Windows 11`; otherwise return the input unchanged.

- [ ] **Step 4: Run the tests and verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 11 tests PASS.

- [ ] **Step 5: Commit**

```
git add activate.txt .agents/tests/activate.Tests.ps1
git commit -m "feat(activate): add licence verdict and product label logic"
```

---

## Task 3: Result block formatting

**Files:**
- Modify: `activate.txt`
- Modify: `.agents/tests/activate.Tests.ps1`

**Interfaces:**
- Consumes: `Get-ActivationVerdict` and `Get-ProductLabel` from Task 2.
- Produces: `Format-ResultBlock([hashtable]$Result) : [string]` — consumed by Task 4 to print and to relay.

- [ ] **Step 1: Write the failing tests**

Append a new `Describe` block. `Format-ResultBlock` takes a hashtable with keys
`State`, `Reason`, `ProductLabel`, `PartialKey`, `Expiry`, `Machine`, `MasOutcome`.

| # | Test name | Assertion |
|---|---|---|
| T12 | `renders the product and status lines` | output `Should Match 'Windows 11 Pro'` and `Should Match 'ACTIVATED'` |
| T13 | `renders the partial key verbatim` | output `Should Match '3V66T'`; and `Should Not Match '3V66T-00000'` (proves no padding) |
| T14 | `never renders an activation id` | output `Should Not Match 'Activation ID'` |
| T15 | `renders permanent expiry` | with `Expiry = $null` → output `Should Match 'None \(permanent\)'` |
| T16 | `renders a concrete expiry` | with `Expiry = '2026-01-01 00:00:00'` → output `Should Match '2026-01-01'` |
| T17 | `renders the not-activated state` | `State='NotActivated'` → output `Should Match 'NOT ACTIVATED'` |
| T18 | `renders the did-not-complete state distinctly` | `MasOutcome='did not complete'` → output `Should Match 'DID NOT COMPLETE'` and `Should Not Match 'NOT ACTIVATED'` |
| T19 | `includes the machine name` | `Machine='DESKTOP-TEST'` → output `Should Match 'DESKTOP-TEST'` |

- [ ] **Step 2: Run the tests and verify they fail**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: FAIL — `Format-ResultBlock` is not defined. T1–T11 still PASS.

- [ ] **Step 3: Implement `Format-ResultBlock`**

Signature: `Format-ResultBlock([hashtable]$Result) : [string]`

- Render the block exactly as in spec §6.4:

```
============================================================
  ACTIVATION RESULT
============================================================
  Product       : <ProductLabel>
  Status        : <status text>
  Partial key   : <PartialKey>
  Expiry        : <Expiry>
  Machine       : <Machine>
============================================================
```

- Status text per state: `Permanent` → `ACTIVATED - permanent digital license`; `Temporary` → `ACTIVATED - temporary licence (grace period)`; `NotActivated` → `NOT ACTIVATED`.
- When `MasOutcome` is `did not complete`, append a distinct line — `ACTIVATION DID NOT COMPLETE - licensing servers may be unreachable` — and do **not** render `NOT ACTIVATED` in that case.
- Join lines with the two-character escape sequence `` "`r`n" `` so the stored file stays LF-only.
- Never emit a line containing `Activation ID`.
- Omit the `Partial key` line entirely when the value is empty.

- [ ] **Step 4: Run the tests and verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 19 tests PASS.

- [ ] **Step 5: Commit**

```
git add activate.txt .agents/tests/activate.Tests.ps1
git commit -m "feat(activate): add activation result block formatting"
```

---

## Task 4: Payload integrity gate

**Files:**
- Modify: `activate.txt`
- Modify: `.agents/tests/activate.Tests.ps1`

**Interfaces:**
- Consumes: the pinned hash constant defined in Task 2.
- Produces:
  - `Get-PayloadHash([string]$Path) : [string]` — uppercase hex SHA-256 of the file's bytes.
  - `Test-PayloadIntegrity([string]$Path, [string]$ExpectedHash) : [bool]` — `True` only when the file exists and its hash equals the expected value.
  - `Get-PayloadUrl() : [string]` — the configured payload URL (honouring the override; see below).
  - `Get-PayloadHashConstant() : [string]` — the pinned hash.
  - Consumed by Task 5's main flow.

- [ ] **Step 1: Write the failing tests**

| # | Test name | Assertion |
|---|---|---|
| T20 | `hashes the real payload to the pinned value` | `Get-PayloadHash (Join-Path $repoRoot 'mas\MAS_AIO.cmd')` `Should Be 'FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01'` |
| T21 | `rejects a corrupted payload` | write a temp file with altered bytes → `Test-PayloadIntegrity $tmp $expected` `Should Be $false` |
| T22 | `accepts the unmodified payload` | `Test-PayloadIntegrity (Join-Path $repoRoot 'mas\MAS_AIO.cmd') $expected` `Should Be $true` |
| T23 | `rejects a payload whose line endings were converted` | write a copy of the payload with every CRLF replaced by LF → `Test-PayloadIntegrity` `Should Be $false` |
| T24 | `rejects a missing payload` | non-existent path → `Should Be $false` |
| T25 | `honours the payload url override` | set `$env:MAS_ACTIVATE_PAYLOAD = 'http://example.invalid/x.cmd'` → `Get-PayloadUrl` `Should Be 'http://example.invalid/x.cmd'`; clear it in `afterEach` |
| T26 | `falls back to the self-hosted url` | override cleared → `Get-PayloadUrl` `Should Be 'https://www.brahimelmouden.com/mas/MAS_AIO.cmd'` |

T23 is the CRLF-corruption regression test: it proves the hash gate catches the exact
damage `core.autocrlf=true` would do.

- [ ] **Step 2: Run the tests and verify they fail**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: FAIL — `Get-PayloadHash` / `Test-PayloadIntegrity` are not defined. T1–T19 still PASS.

- [ ] **Step 3: Implement the functions**

- `Get-PayloadHash` — read the file with `[IO.File]::ReadAllBytes`, hash with `[Security.Cryptography.SHA256]::Create()`, format as uppercase hex with no dashes. Throw a clear message if the file does not exist.
- `Test-PayloadIntegrity` — return `$false` for a missing file; otherwise compare `Get-PayloadHash` to the expected value, case-insensitively.
- `Get-PayloadHashConstant` — return the pinned literal `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`.
- `Get-PayloadUrl` — return `$env:MAS_ACTIVATE_PAYLOAD` when it is non-empty, else `https://www.brahimelmouden.com/mas/MAS_AIO.cmd`.

  **The override is only a URL override.** The hash constant is not overridable, so the
  override can only ever cause the *same pinned bytes* to be fetched from a different
  location. This is what makes the override safe enough to ship.

- [ ] **Step 4: Run the tests and verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 26 tests PASS.

- [ ] **Step 5: Commit**

```
git add activate.txt .agents/tests/activate.Tests.ps1
git commit -m "feat(activate): add sha256 payload integrity gate"
```

---

## Task 5: Main flow — elevation, execution, relay

**Files:**
- Modify: `activate.txt`
- Modify: `.agents/tests/activate.Tests.ps1`

**Interfaces:**
- Consumes: `Get-PayloadUrl`, `Get-PayloadHashConstant`, `Test-PayloadIntegrity`, `Get-ActivationVerdict`, `Get-ProductLabel`, `Format-ResultBlock` from Tasks 2–4.
- Produces:
  - `Test-InteractiveHost([bool]$UserInteractive, [bool]$InputRedirected) : [bool]`
  - `Disable-QuickEdit() : [hashtable]` / `Restore-QuickEdit([hashtable]$Token) : [void]`
  - `Invoke-MasWithDeadline([string]$CmdPath, [int]$TimeoutSeconds, [string]$MasArgs) : [hashtable]` returning `@{ Completed = [bool]; ExitCode = [int] }`
  - `Get-LicenceSnapshot() : [hashtable]` — reads the live licensing store and returns the inputs `Format-ResultBlock` needs.
  - `Invoke-Main()` — orchestration.

- [ ] **Step 1: Write the failing tests**

| # | Test name | Assertion |
|---|---|---|
| T27 | `treats a redirected stdin as non-interactive` | `Test-InteractiveHost $true $true` `Should Be $false` |
| T28 | `treats an interactive console as interactive` | `Test-InteractiveHost $true $false` `Should Be $true` |
| T29 | `treats a non-interactive session as non-interactive` | `Test-InteractiveHost $false $false` `Should Be $false` |
| T30 | `restores quickedit by deleting the value when it was absent` | record whether `HKCU:\Console\QuickEdit` exists, delete it, call `Disable-QuickEdit`, assert it is `0`, call `Restore-QuickEdit`, assert it no longer exists |
| T31 | `restores quickedit to its previous value when it was present` | set the value to `1`, disable, assert `0`, restore, assert `1` |
| T32 | `reports a timeout as not completed` | write a temp `.cmd` that sleeps ~30 s; call `Invoke-MasWithDeadline $tmp 3` → `Completed` `Should Be $false` |
| T33 | `reports a quick command as completed` | write a temp `.cmd` that exits immediately → `Completed` `Should Be $true` |
| T34 | `does not execute the payload when the hash does not match` | point the payload URL at a temp file with wrong bytes and confirm the flow aborts before the payload runs — assert via a marker file the fake payload would have created; the marker must **not** exist |

T30/T31 touch the real `HKCU:\Console\QuickEdit` key. Each test must record the original
state and restore it in an `afterEach`, even on failure.

T32 uses a deliberately short deadline so the test stays fast — do not use the production
600-second value here.

- [ ] **Step 2: Run the tests and verify they fail**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: FAIL — the new functions are not defined. T1–T26 still PASS.

- [ ] **Step 3: Implement the helpers**

`Test-InteractiveHost([bool]$UserInteractive = [Environment]::UserInteractive, [bool]$InputRedirected = $null) : [bool]`
- When `$InputRedirected` is `$null`, resolve it from `[Console]::IsInputRedirected` if that API exists (PS 4+/.NET 4.5+); otherwise treat it as `$false`.
- Return `$UserInteractive -and -not $InputRedirected`.

`Disable-QuickEdit() : [hashtable]`
- Read `HKCU:\Console\QuickEdit`. Return `@{ Existed = <bool>; Value = <string> }` and set the value to `0`.
- Return the token even when the read fails, so `Restore-QuickEdit` is always safe to call.

`Restore-QuickEdit([hashtable]$Token) : [void]`
- If `Existed` → write `Value` back.
- If not `Existed` → **delete** the value (`Remove-ItemProperty`), not write `1`.

`Invoke-MasWithDeadline([string]$CmdPath, [int]$TimeoutSeconds, [string]$MasArgs = '/HWID -el') : [hashtable]`
- Build a `System.Diagnostics.ProcessStartInfo` for `$env:ComSpec` with arguments
  `/c ""<CmdPath>" <MasArgs>"`, `UseShellExecute = $false`, `CreateNoWindow = $true`
  (the child then inherits the current console and its output appears inline).
- Start the process, then `WaitForExit($TimeoutSeconds * 1000)`.
- On timeout → `Kill()` the process and return `Completed = $false`.
- Otherwise return `Completed = $true` and the process exit code.

`Get-LicenceSnapshot() : [hashtable]`
- Query `Get-CimInstance SoftwareLicensingProduct` for the Windows AppID, filter to rows with a partial key and `Name` like `*Windows*`, and pass them to `Get-ActivationVerdict`.
- Read the product label from the registry `ProductName`, substituting `Windows 10` → `Windows 11` at build ≥ 22000 (use `[Environment]::OSVersion.Version.Build`).
- Build the hashtable `Format-ResultBlock` consumes: `State`, `Reason`, `ProductLabel`, `PartialKey`, `Expiry`, `Machine`, `MasOutcome`.
- `Expiry` is the row's `ExpirationDate` rendered as a string, or `$null` when empty.
- `Machine` is `$env:COMPUTERNAME`.

- [ ] **Step 4: Run the tests and verify they pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 34 tests PASS.

- [ ] **Step 5: Implement `Invoke-Main` and the guarded entry point**

`Invoke-Main` in order:

1. **Elevation.** If not admin → print *"Requesting administrator privileges…"*,
   re-download the bootstrap to `%TEMP%\masact_<guid>.ps1`, launch it with
   `Start-Process -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',<path>`
   (use `pwsh.exe` when `$PSVersionTable.PSEdition` is `Core`, else `powershell.exe`),
   then read the relayed result file (if any) and print it, delete the temp files, and
   return.
2. **Download.** `Invoke-WebRequest -Uri (Get-PayloadUrl) -OutFile <temp> -TimeoutSec 120`,
   with TLS 1.2 enabled first when the runtime supports it.
3. **Verify.** If `Test-PayloadIntegrity` is `$false` → print the expected and actual
   hashes in red, delete the temp file, and **return without executing anything**.
4. **Run.** Set `HKCU\Console\QuickEdit = 0` via `Disable-QuickEdit`, call
   `Invoke-MasWithDeadline` with the payload path and a 600-second deadline, then
   `Restore-QuickEdit` in a `finally`.
5. **Report.** Build the snapshot with `MasOutcome` = `completed` or `did not complete`,
   format the block with `Format-ResultBlock`, print it, and write the same text to
   `%TEMP%\masact_result_<guid>.txt` for the parent to relay.
6. **Hold.** If `Test-InteractiveHost` → `Read-Host 'Press Enter to close'`. Otherwise
   `Start-Sleep -Seconds 10`.
7. **Clean up.** Delete every temp file in a `finally`.

**Guarded entry point** — the last statement in the file:

```powershell
if ($MyInvocation.InvocationName -ne '.') { Invoke-Main }
```

`$MyInvocation.InvocationName` is `&` under `Invoke-Expression` and `.` when dot-sourced
(verified). The guard is what lets the test suite dot-source the file without triggering
elevation or a network download.

- [ ] **Step 6: Run the tests and verify they still pass**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 34 tests PASS — and **no** UAC prompt appears, proving the guard works.

- [ ] **Step 7: Verify the file is safe for Jekyll**

Run:
```
powershell -NoProfile -Command "$c = Get-Content activate.txt -Raw; if ($c -match '\{\{|\{%' -or $c.StartsWith('---')) { 'FAIL' } else { 'OK' }"
```
Expected: `OK`.

- [ ] **Step 8: Commit**

```
git add activate.txt .agents/tests/activate.Tests.ps1
git commit -m "feat(activate): add elevation, execution deadline and result relay"
```

---

## Task 6: End-to-end verification and publish

**Files:**
- Modify: none (verification and publishing only)
- Create: `.agents/specs/` — update the design doc's status if anything changed

**Interfaces:**
- Consumes: everything from Tasks 1–5.
- Produces: the live endpoint.

- [ ] **Step 1: Run the full local test suite**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .agents\tests\activate.Tests.ps1"`
Expected: all 34 PASS.

- [ ] **Step 2: Run the repo integrity check**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File .agents\tests\verify-repo.ps1`
Expected: all checks PASS, exit code `0`.

- [ ] **Step 3: Verify the staged blob one more time**

Run: `git show :mas/MAS_AIO.cmd > $env:TEMP\staged2.cmd` then hash it.
Expected: `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`.

- [ ] **Step 4: Commit the plan and design docs**

```
git add .agents/plans .agents/specs
git commit -m "docs: add HWID activation design and implementation plan"
```

- [ ] **Step 5: Push to GitHub Pages**

```
git push origin master
```

Wait for the Pages build to finish (GitHub Actions / the Pages status API).

- [ ] **Step 6: Verify the live payload is byte-exact**

Run:
```
powershell -NoProfile -Command "Invoke-WebRequest 'https://www.brahimelmouden.com/mas/MAS_AIO.cmd' -OutFile $env:TEMP\live.cmd; (Get-FileHash $env:TEMP\live.cmd -Algorithm SHA256).Hash"
```
Expected: `FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01`.

**This is the single most important check in the plan.** If it fails, `.gitattributes` did
not take effect and the published payload is corrupted — fix that before telling anyone
to use the command.

- [ ] **Step 7: Verify the live entry point**

Run: `irm https://www.brahimelmouden.com/activate.txt`
Expected: the bootstrap source is returned.

- [ ] **Step 8: Run the command end-to-end**

Run in a test machine or VM:
```
irm https://www.brahimelmouden.com/activate.txt | iex
```
Expected:
- A UAC prompt appears; an elevated window opens.
- The MAS HWID flow runs — **no interactive menu**.
- The result block prints in the elevated window.
- The same result block appears in the **original** console afterwards.
- The window stays open until Enter is pressed.

- [ ] **Step 9: Confirm the existing Office flow is untouched**

Run: `irm https://www.brahimelmouden.com/office.txt`
Expected: still `irm https://get.activated.win | iex`.

---

## Self-Review

**1. Spec coverage**

| Spec section | Covered by |
|---|---|
| §5.1 files | Task 1 (`.gitattributes`, `mas/MAS_AIO.cmd`), Task 2–5 (`activate.txt`) |
| §5.2 Step 1 elevation | Task 5 Step 5.1 |
| §5.2 Step 2 download | Task 5 Step 5.2 |
| §5.2 Step 3 verify | Task 4 (gate) + Task 5 Step 5.3 |
| §5.2 Step 4 run + deadline | Task 5 (`Invoke-MasWithDeadline`, T32/T33) |
| §5.2 QuickEdit | Task 5 (`Disable-QuickEdit` / `Restore-QuickEdit`, T30/T31) |
| §5.2 Step 6 relay + pause | Task 5 Step 5.5–5.6 |
| §5.3 update cycle | Task 2 Step 3 (header comment) |
| §6 verdict + fields | Task 2 (T1–T7) |
| §6.4 format | Task 3 (T12–T19) |
| §7 V1–V12 | Task 1 R1–R10, Task 6 Steps 1–9 |

**2. Step scan** — every step names a file, a command, and an expected output. No step
says "handle errors" or "write tests for the above". The one place a body is shown is the
guarded entry point, which is a single exact line the spec fixes.

**3. Type consistency** — `Get-ActivationVerdict` returns `@{State; Reason; Row}`;
`Get-LicenceSnapshot` returns the keys `Format-ResultBlock` consumes (`State`, `Reason`,
`ProductLabel`, `PartialKey`, `Expiry`, `Machine`, `MasOutcome`);
`Invoke-MasWithDeadline` returns `@{Completed; ExitCode}`; `Disable-QuickEdit` returns the
token `Restore-QuickEdit` consumes. The `State` values `Permanent` / `Temporary` /
`NotActivated` are used identically in Task 2's tests and Task 3's formatter.

**4. Review Focus** — all ten lines are covered: 1→T1, 2→T2/T7, 3→T4/T5, 4→T8/T9/T10,
5→T21/T22, 6→T23, 7→T32, 8→T27–T29, 9→T30, 10→T25.

**5. Proportion** — the plan is roughly the length of the spec. It fixes the interface
(eight function signatures), the test names and their assertions (34 of them), and the
exact constants — not the function bodies.
