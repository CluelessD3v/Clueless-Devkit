#Requires -Version 5.1
<#
.SYNOPSIS
    PostToolUse hook entry point. Reads tool input from stdin (JSON), extracts
    file_path, and delegates to check-luau.ps1.
#>

$json = $input | Out-String
if (-not $json.Trim()) { exit 0 }

try {
    $data = $json | ConvertFrom-Json
} catch {
    exit 0
}

$filePath = $data.tool_input.file_path
if (-not $filePath) { exit 0 }

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& powershell -NonInteractive -File "$scriptDir\check-luau.ps1" $filePath
