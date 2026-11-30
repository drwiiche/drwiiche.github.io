<#
.SYNOPSIS
    Repository and payload integrity checks for the HWID activation one-liner.

.DESCRIPTION
    Verifies that the MAS payload is present and byte-identical to the pinned
    upstream release, that its CRLF line endings survived, and that git is
    configured not to normalise them. A failure here means the payload that
    GitHub Pages will serve is corrupt.

    Run:  powershell -NoProfile -ExecutionPolicy Bypass -File .agents\tests\verify-repo.ps1
    Exit: 0 = all checks passed, 1 = at least one check failed.

.NOTES
    Deliberately plain PowerShell with no Pester dependency: this script is
    also runnable by hand on a machine that has no test framework installed.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# .agents/tests -> .agents -> repo root
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$payloadRel  = 'mas/MAS_AIO.cmd'
$payloadPath = Join-Path $repoRoot ($payloadRel -replace '/', '\')

$expectedHash  = 'FDB7D70AE8A9577C5C6B0B2947ED93E664AC4E2C7A58BBF3DB9ABE9D2F6B9F01'
$expectedSize  = 764880
$expectedCrlf  = 19304
$expectedBom   = @(0x40, 0x3A, 0x3A)   # '@::' - not a UTF-8 BOM
$expectedTail  = @(0x0D, 0x0A)         # trailing CRLF

$script:failures = 0

function Write-Result {
    param(
        [Parameter(Mandatory)][string] $Id,
        [Parameter(Mandatory)][string] $Name,
        [Parameter(Mandatory)][AllowEmptyString()][string] $Detail,
        [ValidateSet('PASS', 'FAIL', 'SKIP')][string] $Status
    )
    $colour = switch ($Status) { 'PASS' { 'Green' } 'FAIL' { 'Red' } default { 'Yellow' } }
    Write-Host ('{0,-4} {1,-46} {2}' -f $Id, $Name, $Detail) -ForegroundColor $colour
    if ($Status -eq 'FAIL') { $script:failures++ }
}

function Get-GitOutput {
    param([string[]] $Arguments)
    # git writes failures to stderr; under $ErrorActionPreference = 'Stop' that
    # becomes a terminating error, so soften it for the call and judge success
    # by the exit code instead.
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & git -C $repoRoot @Arguments 2>$null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    if ($code -ne 0) { return $null }
    return (($out | Out-String).Trim())
}

Write-Host "Repo root: $repoRoot" -ForegroundColor DarkGray
Write-Host ''

# R1 - payload present
if (-not (Test-Path -LiteralPath $payloadPath)) {
    Write-Result 'R1' 'payload present' "missing: $payloadRel" 'FAIL'
    Write-Result 'R2' 'payload SHA-256'      'skipped - no payload' 'SKIP'
    Write-Result 'R3' 'payload CRLF count'   'skipped - no payload' 'SKIP'
    Write-Result 'R4' 'payload bare LF count' 'skipped - no payload' 'SKIP'
    Write-Result 'R5' 'payload has no BOM'   'skipped - no payload' 'SKIP'
    Write-Result 'R6' 'payload trailing CRLF' 'skipped - no payload' 'SKIP'
    Write-Result 'R7' 'payload size'         'skipped - no payload' 'SKIP'
} else {
    Write-Result 'R1' 'payload present' $payloadRel 'PASS'

    $bytes = [IO.File]::ReadAllBytes($payloadPath)

    # R2 - SHA-256 over the raw bytes
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $actualHash = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '')
    } finally {
        $sha.Dispose()
    }
    if ($actualHash -eq $expectedHash) {
        Write-Result 'R2' 'payload SHA-256' $actualHash 'PASS'
    } else {
        Write-Result 'R2' 'payload SHA-256' "expected $expectedHash got $actualHash" 'FAIL'
    }

    # R3 / R4 - CRLF pairs and lone LF bytes in one pass
    $crlf = 0
    $bareLf = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 0x0A) {
            if ($i -gt 0 -and $bytes[$i - 1] -eq 0x0D) { $crlf++ } else { $bareLf++ }
        }
    }
    if ($crlf -eq $expectedCrlf) {
        Write-Result 'R3' 'payload CRLF count' "$crlf" 'PASS'
    } else {
        Write-Result 'R3' 'payload CRLF count' "expected $expectedCrlf got $crlf" 'FAIL'
    }
    if ($bareLf -eq 0) {
        Write-Result 'R4' 'payload bare LF count' "$bareLf" 'PASS'
    } else {
        Write-Result 'R4' 'payload bare LF count' "expected 0 got $bareLf" 'FAIL'
    }

    # R5 - first three bytes are not a UTF-8 BOM
    $first3 = @($bytes[0], $bytes[1], $bytes[2])
    $first3Text = ($first3 | ForEach-Object { '{0:X2}' -f $_ }) -join ','
    if (($first3 -join ',') -eq ($expectedBom -join ',')) {
        Write-Result 'R5' 'payload has no BOM' "first bytes $first3Text" 'PASS'
    } else {
        Write-Result 'R5' 'payload has no BOM' "expected $($expectedBom -join ',') got $first3Text" 'FAIL'
    }

    # R6 - trailing CRLF
    $last2 = @($bytes[$bytes.Length - 2], $bytes[$bytes.Length - 1])
    $last2Text = ($last2 | ForEach-Object { '{0:X2}' -f $_ }) -join ','
    if (($last2 -join ',') -eq ($expectedTail -join ',')) {
        Write-Result 'R6' 'payload trailing CRLF' "last bytes $last2Text" 'PASS'
    } else {
        Write-Result 'R6' 'payload trailing CRLF' "expected 0D,0A got $last2Text" 'FAIL'
    }

    # R7 - byte size
    if ($bytes.Length -eq $expectedSize) {
        Write-Result 'R7' 'payload size' "$($bytes.Length)" 'PASS'
    } else {
        Write-Result 'R7' 'payload size' "expected $expectedSize got $($bytes.Length)" 'FAIL'
    }
}

# R8 - git must treat the payload as binary (no text normalisation)
$textAttr = Get-GitOutput @('check-attr', 'text', '--', $payloadRel)
if ($null -eq $textAttr) {
    Write-Result 'R8' 'git text attribute unset' 'git check-attr failed' 'FAIL'
} elseif ($textAttr -match 'text:\s*unset') {
    Write-Result 'R8' 'git text attribute unset' $textAttr 'PASS'
} else {
    Write-Result 'R8' 'git text attribute unset' "expected 'text: unset' got '$textAttr'" 'FAIL'
}

# R9 - git must not apply an eol conversion to the payload.
# With `*.cmd -text` git reports the eol attribute as unspecified; the eol
# attribute is only meaningful when text is set. What matters here is that the
# payload is not subject to any eol conversion.
$eolAttr = Get-GitOutput @('check-attr', 'eol', '--', $payloadRel)
if ($null -eq $eolAttr) {
    Write-Result 'R9' 'git eol conversion absent' 'git check-attr failed' 'FAIL'
} elseif ($eolAttr -match 'eol:\s*(lf|crlf)') {
    Write-Result 'R9' 'git eol conversion absent' "payload is subject to '$($Matches[1])' conversion" 'FAIL'
} else {
    Write-Result 'R9' 'git eol conversion absent' $eolAttr 'PASS'
}

# R10 - payload is tracked by git (SKIP until it has been staged)
$tracked = Get-GitOutput @('ls-files', '--error-unmatch', $payloadRel)
if ($null -eq $tracked) {
    Write-Result 'R10' 'payload tracked by git' 'not staged yet' 'SKIP'
} else {
    Write-Result 'R10' 'payload tracked by git' $tracked 'PASS'
}

Write-Host ''
if ($script:failures -gt 0) {
    Write-Host "FAILED: $script:failures check(s) did not pass." -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed.' -ForegroundColor Green
exit 0
