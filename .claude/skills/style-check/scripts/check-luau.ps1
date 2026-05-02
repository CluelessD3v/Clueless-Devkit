#Requires -Version 5.1
<#
.SYNOPSIS
    Mechanical style checks for a single Luau file.
    Prints warnings for violations; exits 0 regardless so the hook never blocks edits.

.PARAMETER FilePath
    Absolute or relative path to the .luau file to check.
#>
param([string]$FilePath)

if (-not $FilePath -or $FilePath -notmatch '\.luau$') { exit 0 }
if (-not (Test-Path $FilePath))                        { exit 0 }

$raw   = Get-Content $FilePath -Raw   -Encoding UTF8 -ErrorAction SilentlyContinue
$lines = Get-Content $FilePath        -Encoding UTF8 -ErrorAction SilentlyContinue
if (-not $raw -or $lines.Count -eq 0) { exit 0 }

$rel    = $FilePath.Replace((Get-Location).Path + '\', '').Replace((Get-Location).Path + '/', '')
$issues = [System.Collections.Generic.List[string]]::new()

# ── 1. --!strict on line 1 ────────────────────────────────────────────────────
if ($lines[0].Trim() -ne '--!strict') {
    $issues.Add("line 1  : missing '--!strict'")
}

# ── 2. Module header block ────────────────────────────────────────────────────
if ($raw -notmatch '(?s)--\[\[.*?Author:') {
    $issues.Add("header  : missing module header with Author field")
}
if ($raw -notmatch '(?s)--\[\[.*?Updated:') {
    $issues.Add("header  : module header missing 'Updated:' field")
}

# ── 3. pairs() / ipairs() ─────────────────────────────────────────────────────
for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($line.TrimStart().StartsWith('--')) { continue }
    if ($line -match '\b(pairs|ipairs)\s*\(') {
        $issues.Add("line $($i+1)  : use generic 'for k, v in t' instead of $($Matches[1])()")
    }
}

# ── 4. String concatenation (..) ──────────────────────────────────────────────
for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($line.TrimStart().StartsWith('--')) { continue }
    # Match .. but not ... (vararg). Ignore lines inside backtick strings (best-effort).
    if ($line -match '[^.`]\.\.(?!\.)') {
        $issues.Add("line $($i+1)  : use backtick interpolation instead of '..' concatenation")
    }
}

# ── 5. local where const should be used ──────────────────────────────────────
for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($line.TrimStart().StartsWith('--')) { continue }
    # local PascalCase = ... (services, requires, constants)
    if ($line -match '^\s*local\s+([A-Z][A-Za-z0-9]*)\s*=') {
        $issues.Add("line $($i+1)  : 'local $($Matches[1])' — PascalCase binding should use 'const'")
    }
    # local function Name (module-level named functions)
    if ($line -match '^\s*local\s+function\s+\w') {
        $issues.Add("line $($i+1)  : 'local function' at module level should be 'const function'")
    }
}

# ── Report ────────────────────────────────────────────────────────────────────
if ($issues.Count -gt 0) {
    Write-Host ""
    Write-Host "[style-check] $rel" -ForegroundColor Yellow
    foreach ($issue in $issues) {
        Write-Host "  ! $issue" -ForegroundColor Red
    }
    Write-Host ""
}

exit 0
