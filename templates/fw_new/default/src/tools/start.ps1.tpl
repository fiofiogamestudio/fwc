param(
    [ValidateSet('menu', 'run', 'editor', 'check', 'build')]
    [string]$Action = 'menu'
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$FrameworkRoot = Join-Path $ProjectRoot '__FW_PATH__'
$GeneratorProject = Join-Path $FrameworkRoot 'csharp/FwGen/FwGen.csproj'
. (Join-Path $FrameworkRoot 'tools/runtime.ps1')

Push-Location $ProjectRoot
try {
    # Local paths are data, never PowerShell expressions. Do not commit .env.
    $EnvironmentFile = Join-Path $ProjectRoot '.env'
    if (Test-Path -LiteralPath $EnvironmentFile -PathType Leaf) {
        foreach ($Line in Get-Content -LiteralPath $EnvironmentFile) {
            if ($Line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
                $EnvironmentValue = $Matches[2].Trim('"', "'")
                [Environment]::SetEnvironmentVariable($Matches[1], $EnvironmentValue, 'Process')
            }
        }
    }
    if ($Action -eq 'menu') {
        Write-Host '1. Run game'
        Write-Host '2. Open Godot editor'
        Write-Host '3. Check project'
        Write-Host '4. Build project'
        Write-Host '0. Exit'
        $Actions = @{ '1' = 'run'; '2' = 'editor'; '3' = 'check'; '4' = 'build' }
        $Choice = Read-Host 'Select an action'
        if ($Choice -eq '0') { exit 0 }
        if (-not $Actions.ContainsKey($Choice)) { throw 'Unknown action.' }
        $Action = $Actions[$Choice]
    }
    if ($Action -eq 'check') {
        & (Join-Path $FrameworkRoot 'tools/gen.ps1') check -ProjectRoot $ProjectRoot
        exit $LASTEXITCODE
    }
    & (Join-Path $FrameworkRoot 'tools/build.ps1') -ProjectRoot $ProjectRoot
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($Action -eq 'build') { exit 0 }
    # Running the sample requires its current configuration package in both modes.
    & (Join-Path $FrameworkRoot 'tools/gen.ps1') config_pack -ProjectRoot $ProjectRoot
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $Runtime = Get-FwRuntime -ProjectRoot $ProjectRoot -GeneratorProject $GeneratorProject
    $Godot = Resolve-FwGodot -GameUsesCSharp $Runtime.gameUsesCSharp -LaunchDirectory $ProjectRoot
    $GodotArguments = @('--path', $ProjectRoot)
    if ($Action -eq 'editor') { $GodotArguments += '--editor' }
    & $Godot.Path @GodotArguments
    exit $LASTEXITCODE
} catch {
    Write-Error $_
    exit 1
} finally {
    Pop-Location
}
