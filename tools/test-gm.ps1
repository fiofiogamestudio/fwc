param(
    [string]$GodotBin = $env:GODOT_GDSCRIPT_BIN,
    [ValidateSet('gdscript', 'csharp')][string]$Runtime = 'gdscript',
    [switch]$Capture,
    [string]$FixtureRoot = ''
)

$ErrorActionPreference = 'Stop'
$FwRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$GodotBin = (Resolve-Path -LiteralPath $GodotBin -ErrorAction Stop).Path
$Generator = Join-Path $FwRoot 'csharp/FwGen/bin/Release/net8.0/FwGen.dll'
if (-not (Test-Path -LiteralPath $Generator)) { throw 'Build csharp/FwGen/FwGen.csproj -c Release first.' }
if (-not $FixtureRoot) { $FixtureRoot = Join-Path $FwRoot ('.local/gm/' + [Guid]::NewGuid().ToString('N')) }
$Fixture = [IO.Path]::GetFullPath($FixtureRoot)
if (Test-Path -LiteralPath $Fixture) { throw "Use a new empty fixture path: $Fixture" }
$Utf8 = [Text.UTF8Encoding]::new($false)

function Copy-Source([string]$Source, [string]$Target) {
    [IO.Directory]::CreateDirectory($Target) | Out-Null
    foreach ($Item in Get-ChildItem -LiteralPath $Source -Force) {
        if ($Item.Name -in @('.git', '.local', '.godot', 'bin', 'obj', 'node_modules', '.cache')) { continue }
        if (($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($Item.PSIsContainer) { Copy-Source $Item.FullName (Join-Path $Target $Item.Name) }
        else { Copy-Item -LiteralPath $Item.FullName -Destination (Join-Path $Target $Item.Name) }
    }
}

function Invoke-Check([string]$Executable, [string[]]$Arguments, [string]$Name, [int]$Timeout = 90) {
    # Quote native process arguments without invoking a second shell.
    $Quoted = $Arguments | ForEach-Object {
        '"' + [regex]::Replace([regex]::Replace($_, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
    }
    $Stdout = Join-Path $Fixture "$Name.out.log"
    $Stderr = Join-Path $Fixture "$Name.err.log"
    $Process = Start-Process -FilePath $Executable -ArgumentList $Quoted -WorkingDirectory $Fixture -WindowStyle Hidden -RedirectStandardOutput $Stdout -RedirectStandardError $Stderr -PassThru
    $null = $Process.Handle
    if (-not $Process.WaitForExit($Timeout * 1000)) {
        Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
        throw "$Name timed out. Fixture retained at $Fixture"
    }
    $Process.WaitForExit()
    $Text = [IO.File]::ReadAllText($Stdout) + [IO.File]::ReadAllText($Stderr)
    if ($Process.ExitCode -ne 0 -or $Text -match '(?im)(SCRIPT ERROR|Parse Error|Compile Error|^ERROR:)') {
        throw "$Name failed:`n$Text"
    }
    Write-Host "$Name passed"
    return $Text
}

[IO.Directory]::CreateDirectory($Fixture) | Out-Null
Write-Host "GM fixture: $Fixture"
Copy-Source $FwRoot (Join-Path $Fixture 'fwc')
[IO.File]::WriteAllText((Join-Path $Fixture 'fwc/.gdignore'), '', $Utf8)
$Dotnet = (Get-Command dotnet -CommandType Application).Source
Invoke-Check $Dotnet @($Generator, '--root', $Fixture, 'craft', 'fw-new', '--name', 'GMProbe', '--runtime', $Runtime) 'generate' | Out-Null
[IO.Directory]::CreateDirectory((Join-Path $Fixture 'tests')) | Out-Null
foreach ($Name in @('gm_service_test.gd', 'gm_service_test.gd.uid', 'gm_runtime.gd', 'gm_runtime.gd.uid')) {
    Copy-Item -LiteralPath (Join-Path $FwRoot "tests/$Name") -Destination (Join-Path $Fixture "tests/$Name")
}
if ($Runtime -eq 'csharp') {
    Invoke-Check $Dotnet @('build', (Join-Path $Fixture 'GMProbe.csproj'), '-c', 'Debug', '--nologo') 'build' | Out-Null
}
Invoke-Check $GodotBin @('--headless', '--path', $Fixture, '--editor', '--import') 'import' | Out-Null
Invoke-Check $Dotnet @($Generator, '--root', $Fixture, 'check') 'check-after-import' | Out-Null
$RunArgs = @('--path', $Fixture, '--script', 'res://tests/gm_runtime.gd', '--audio-driver', 'Dummy')
if (-not $Capture) { $RunArgs = @('--headless') + $RunArgs }
else { $RunArgs += @('--resolution', '1280x800', '--position', '-1800,-1000', '--rendering-method', 'gl_compatibility') }
$Output = Invoke-Check $GodotBin $RunArgs 'gm-runtime' 60
if ($Output -notmatch 'GM_RUNTIME_OK') { throw "Missing GM success marker:`n$Output" }
Write-Host $Output.Trim()
Write-Host "Retained GM fixture, logs and captures: $Fixture"
