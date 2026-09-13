# Shared launch/build helpers. Runtime configuration is parsed only by FwGen.
function Get-FwRuntime {
    param([string]$ProjectRoot, [string]$GeneratorProject)
    $output = & dotnet run --no-build --project $GeneratorProject -- --root $ProjectRoot runtime
    if ($LASTEXITCODE -ne 0) {
        throw 'FWC runtime query failed. Prepare FwGen with new/gen/build and resolve its configuration errors. This query never builds the generator.'
    }
    $runtime = ($output -join "`n") | ConvertFrom-Json
    if ($runtime.game -notin @('csharp', 'gdscript') -or $runtime.gameUsesCSharp -isnot [bool] -or $runtime.gameUsesCSharp -ne ($runtime.game -eq 'csharp')) {
        throw 'FWC returned an invalid runtime report.'
    }
    return $runtime
}

function Resolve-FwGodot {
    param([bool]$GameUsesCSharp, [string]$Executable = '', [string]$LaunchDirectory = (Get-Location).Path)
    $candidates = @()
    if ($Executable) { $candidates = @($Executable) }
    else {
        foreach ($variable in @('GODOT_BIN', 'GODOT', 'GODOT4')) {
            $value = [Environment]::GetEnvironmentVariable($variable)
            if ($value) { $candidates += $value }
        }
        $names = if ($GameUsesCSharp) { @('godot_mono', 'godot4_mono', 'godot_console', 'godot', 'godot4') } else { @('godot', 'godot4', 'godot_console', 'godot_mono', 'godot4_mono') }
        foreach ($name in $names) {
            $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
            if ($command) { $candidates += $command.Source }
        }
    }
    foreach ($candidate in $candidates | Select-Object -Unique) {
        $candidatePath = if ([IO.Path]::IsPathRooted($candidate)) { $candidate } else { Join-Path $LaunchDirectory $candidate }
        if (-not (Test-Path -LiteralPath $candidatePath -PathType Leaf)) { continue }
        $version = (& $candidatePath --version) -join "`n"
        if ($LASTEXITCODE -ne 0) { continue }
        if ($GameUsesCSharp -and $version -notmatch '(?i)(^|[.\s-])mono([.\s-]|$)') {
            if ($Executable -or $candidate -eq $env:GODOT_BIN) { throw 'The csharp game runtime requires Godot .NET; the selected editor is a standard build.' }
            continue
        }
        return [PSCustomObject]@{ Path = (Resolve-Path -LiteralPath $candidatePath).Path; Version = $version }
    }
    $kind = if ($GameUsesCSharp) { 'Godot .NET' } else { 'Godot' }
    throw "$kind was not found. Set GODOT_BIN or pass an explicit Godot executable."
}

function ConvertTo-FwNativeArgument {
    param([string]$Value)
    # Windows native command-line quoting, also accepted by ProcessStartInfo on Unix.
    if ($Value -notmatch '[\s"]' -and $Value.Length -gt 0) { return $Value }
    return '"' + ([regex]::Replace([regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1')) + '"'
}

function Invoke-FwGodotImport {
    param([string]$Executable, [string]$ProjectRoot, [int]$TimeoutSeconds = 180)
    $reportDirectory = Join-Path $ProjectRoot '.local/reports'
    [IO.Directory]::CreateDirectory($reportDirectory) | Out-Null
    $logPath = Join-Path $reportDirectory ('godot_import_' + [Guid]::NewGuid().ToString('N') + '.log')
    $arguments = @('--headless', '--path', $ProjectRoot, '--log-file', $logPath, '--import')
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $Executable
    $startInfo.Arguments = ($arguments | ForEach-Object { ConvertTo-FwNativeArgument $_ }) -join ' '
    $startInfo.WorkingDirectory = $ProjectRoot
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($startInfo)
    try {
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
            $process.WaitForExit()
            throw "Godot import timed out after $TimeoutSeconds seconds. Log: $logPath"
        }
        if ($process.ExitCode -ne 0) { throw "Godot import exited with code $($process.ExitCode). Log: $logPath" }
        if (-not (Test-Path -LiteralPath $logPath -PathType Leaf)) { throw 'Godot import produced no log.' }
        $content = Get-Content -LiteralPath $logPath -Raw -Encoding UTF8
        if ($content -match '(?im)(SCRIPT ERROR|Parse Error|Compile Error|Can''t run project|^ERROR:)') {
            throw "Godot import reported errors. Log: $logPath`n$content"
        }
        if (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot '.godot/global_script_class_cache.cfg'))) { throw "Godot import produced no script class cache. Log: $logPath" }
        Write-Host "FW_GDSCRIPT_BUILD_OK: imported project; log: $logPath"
    }
    finally { $process.Dispose() }
}
