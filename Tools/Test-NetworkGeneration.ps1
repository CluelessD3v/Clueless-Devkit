#Requires -Version 7.0
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$projectRoot = Split-Path $PSScriptRoot -Parent
$fixture = Join-Path ([IO.Path]::GetTempPath()) ("devkit-zap-test-" + [guid]::NewGuid().ToString("N"))
$passed = 0

function Assert-That([bool] $condition, [string] $message) {
	if (-not $condition) { throw $message }
}

function Write-Fixture([string] $relative, [string] $content) {
	$path = Join-Path $fixture $relative
	$null = New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent)
	[IO.File]::WriteAllText($path, $content)
}

function Invoke-Generator([bool] $success, [string] $message, [switch] $Check) {
	# Catch in the child so terminal width and ANSI formatting cannot split error messages.
	$scriptPath = (Join-Path $fixture "Tools/Generate-Network.ps1").Replace("'", "''")
	$checkArgument = if ($Check) { "-Check" } else { "" }
	$command = 'try {{ & ''{0}'' {1}; exit $LASTEXITCODE }} catch {{ [Console]::Error.WriteLine($_.Exception.Message); exit 1 }}' -f $scriptPath, $checkArgument
	$result = (& pwsh -NoProfile -Command $command 2>&1 | Out-String)
	$exitCode = $LASTEXITCODE
	Assert-That (($exitCode -eq 0) -eq $success) "Unexpected exit $exitCode for '$message':`n$result"
	Assert-That ($result.Contains($message)) "Missing '$message':`n$result"
	$script:passed += 1
	Write-Host "PASS: $message"
}

try {
	$null = New-Item -ItemType Directory -Path (Join-Path $fixture "Tools") -Force
	$null = New-Item -ItemType Directory -Path (Join-Path $fixture "src/Game") -Force
	Copy-Item -LiteralPath (Join-Path $PSScriptRoot "Generate-Network.ps1") -Destination (Join-Path $fixture "Tools/Generate-Network.ps1")
	Copy-Item -LiteralPath (Join-Path $projectRoot "rokit.toml") -Destination (Join-Path $fixture "rokit.toml")
	Invoke-Generator $true "compiled 0 schema(s)" -Check
	$schema = @'
-- opt server_output = "ignored comment"
--[[ opt remote_scope = "also only a comment" ]]
type Status = struct { Count: u16 }
event Collect = { from: Client, type: Reliable, call: SingleAsync }
event Changed = { from: Server, type: Reliable, call: ManyAsync, data: Status }
'@
	foreach ($path in "Coins", "Places/Lobby/Queue") {
		Write-Fixture "src/Game/$path/Network.zap" $schema
		Write-Fixture "src/Game/$path/Service/init.luau" "return {}"
		Write-Fixture "src/Game/$path/Controller/init.luau" "return {}"
	}
	Invoke-Generator $true "updated 4 file(s)"
	$serverPath = Join-Path $fixture "src/Game/Coins/Service/Network.luau"
	$original = [IO.File]::ReadAllText($serverPath)
	$modified = [IO.File]::GetLastWriteTimeUtc($serverPath)
	Invoke-Generator $true "updated 0 file(s)"
	Assert-That ([IO.File]::GetLastWriteTimeUtc($serverPath) -eq $modified) "Unchanged generation rewrote the server output."
	Invoke-Generator $true "checked" -Check
	Assert-That ([IO.File]::GetLastWriteTimeUtc($serverPath) -eq $modified) "Check rewrote an output."

	Write-Fixture "src/Game/Coins/Service/Network.luau" ($original + "-- edited")
	Invoke-Generator $false "missing or stale" -Check
	Assert-That ([IO.File]::ReadAllText($serverPath) -ceq ($original + "-- edited")) "Check changed a modified output."
	Invoke-Generator $true "updated 1 file(s)"
	Assert-That ([IO.File]::ReadAllText($serverPath) -ceq $original) "Regeneration did not restore compiler output."
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Coins/Controller/Network.luau")
	Invoke-Generator $false "missing or stale" -Check
	Invoke-Generator $true "updated 1 file(s)"

	$changedSchema = $schema + "`nevent Extra = { from: Server, call: ManyAsync, data: u8 }"
	Write-Fixture "src/Game/Coins/Network.zap" $changedSchema
	Invoke-Generator $false "missing or stale" -Check
	Write-Fixture "src/Game/Places/Lobby/Queue/Network.zap" "this is invalid Zap"
	Invoke-Generator $false "Zap failed for src/Game/Places/Lobby/Queue/Network.zap"
	Assert-That ([IO.File]::ReadAllText($serverPath) -ceq $original) "A failed run published partial outputs."
	Write-Fixture "src/Game/Places/Lobby/Queue/Network.zap" $schema
	Invoke-Generator $true "updated 2 file(s)"
	Write-Fixture "src/Game/Coins/Network.zap" $schema
	Invoke-Generator $true "updated 2 file(s)"
	Assert-That ([IO.File]::ReadAllText($serverPath) -ceq $original) "Returning to an older schema did not restore its output."

	Write-Fixture "src/Game/Coins/Network.zap" ('opt server_output = "outside.luau"' + "`n" + $schema)
	Invoke-Generator $false "options belong to Generate-Network.ps1"
	Write-Fixture "src/Game/Coins/Network.zap" $schema
	Write-Fixture "src/Game/Coins/Extra.zap" $schema
	Invoke-Generator $false "Name feature schemas Network.zap"
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Coins/Extra.zap")
	Write-Fixture "src/Game/Collision/A/Service/init.luau" "return {}"
	Write-Fixture "src/Game/Collision/A/Controller/init.luau" "return {}"
	Write-Fixture "src/Game/Collision_A/Service/init.luau" "return {}"
	Write-Fixture "src/Game/Collision_A/Controller/init.luau" "return {}"
	Write-Fixture "src/Game/Collision_A/Network.zap" $schema
	Write-Fixture "src/Game/Collision/A/Network.zap" $schema
	Invoke-Generator $false "Duplicate remote scope"
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Collision_A/Network.zap")
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Collision/A/Network.zap")

	# Renaming/deleting schemas must never leave live stale modules unnoticed.
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Coins/Network.zap")
	Invoke-Generator $false "Obsolete Zap output" -Check
	Invoke-Generator $false "Obsolete Zap output"
	Assert-That (Test-Path -LiteralPath $serverPath) "Generator silently deleted an obsolete file."
	Write-Fixture "src/Game/Coins/Network.zap" $schema
	Invoke-Generator $true "checked" -Check
	Write-Fixture "src/Game/Parent/Network.zap" $schema
	Write-Fixture "src/Game/Parent/Service.luau" "return {}"
	Invoke-Generator $false "Service/init.luau"
	Assert-That (-not (Test-Path (Join-Path $fixture "src/Game/Parent/Service"))) "Created a folder beside a flat module."
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Parent/Service.luau")

	foreach ($feature in "Parent", "Parent/Child") {
		Write-Fixture "src/Game/$feature/Network.zap" $schema
		Write-Fixture "src/Game/$feature/Service/init.luau" "return {}"
		Write-Fixture "src/Game/$feature/Controller/init.luau" "return {}"
	}
	$manual = "src/Game/Parent/Child/Controller/Network.luau"
	Write-Fixture $manual "return 'mine'"
	Invoke-Generator $false "Refusing to overwrite"
	Assert-That ([IO.File]::ReadAllText((Join-Path $fixture $manual)) -ceq "return 'mine'") "Overwrote a hand-written module."
	Remove-Item -LiteralPath (Join-Path $fixture $manual)
	Invoke-Generator $true "updated 4 file(s)"
	foreach ($entry in "Service", "Controller") {
		$parent = [IO.File]::ReadAllText((Join-Path $fixture "src/Game/Parent/$entry/Network.luau"))
		$child = [IO.File]::ReadAllText((Join-Path $fixture "src/Game/Parent/Child/$entry/Network.luau"))
		Assert-That ($parent.Contains("Game_Parent_RELIABLE")) "Wrong parent scope."
		Assert-That ($child.Contains("Game_Parent_Child_RELIABLE")) "Wrong child scope."
	}
	Write-Fixture "src/Game/Parent/Service/Other/Network.zap" $schema
	Invoke-Generator $false "beside Service and Controller"
	Remove-Item -LiteralPath (Join-Path $fixture "src/Game/Parent/Service/Other/Network.zap")
	Invoke-Generator $true "checked" -Check
	$manifest = Join-Path $fixture "rokit.toml"
	[IO.File]::WriteAllText($manifest, ([IO.File]::ReadAllText($manifest) -replace '(?m)^zap\s*=.*$', '# missing Zap pin'))
	Invoke-Generator $false "Pin zap"
	Write-Host "$passed generation checks passed with the real compiler."
}
finally {
	$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
	$resolvedFixture = [IO.Path]::GetFullPath($fixture)
	if (-not $resolvedFixture.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path $resolvedFixture -Leaf) -notmatch '^devkit-zap-test-[a-f0-9]{32}$') {
		throw "Refusing to remove unexpected fixture directory: $fixture"
	}
	if (Test-Path -LiteralPath $resolvedFixture) { Remove-Item -LiteralPath $resolvedFixture -Recurse -Force }
}

# Expected compiler failures leave LASTEXITCODE nonzero; a completed suite succeeds.
exit 0
