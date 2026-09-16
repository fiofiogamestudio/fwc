param(
    [switch]$Release,

    [string]$ProjectRoot = "",

    [string]$CSharpProject = "",

    [string]$GeneratorProject = "",

    [string[]]$GenCommands,

    [string[]]$ReleaseGenCommands = @("config_pack"),

    [string]$Godot = "",

    [ValidateRange(1, 1800)]
    [int]$GodotImportTimeoutSeconds = 180
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot 'runtime.ps1')

function Get-FwTomlValue {
    param(
        [string]$ProjectRoot,
        [string]$Section,
        [string]$Key
    )

    $ConfigPath = Join-Path $ProjectRoot "fw.toml"
    if (-not (Test-Path $ConfigPath)) {
        return $null
    }

    $CurrentSection = ""
    foreach ($Line in Get-Content -Encoding UTF8 $ConfigPath) {
        $Trimmed = $Line.Trim()
        if ([string]::IsNullOrWhiteSpace($Trimmed) -or $Trimmed.StartsWith("#")) {
            continue
        }
        if ($Trimmed -match '^\[(.+)\]$') {
            $CurrentSection = $Matches[1]
            continue
        }
        if ($CurrentSection -ne $Section) {
            continue
        }
        if ($Trimmed -match '^([A-Za-z0-9_]+)\s*=\s*"(.*)"$' -and $Matches[1] -eq $Key) {
            return $Matches[2]
        }
    }

    return $null
}

. (Join-Path $PSScriptRoot 'project.ps1')
$ResolvedProjectRoot = Resolve-FwProjectRoot -RequestedRoot $ProjectRoot -FrameworkRoot (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

$ConfiguredCSharpProject = Get-FwTomlValue -ProjectRoot $ResolvedProjectRoot -Section "dotnet" -Key "game"
$ConfiguredGeneratorProject = Get-FwTomlValue -ProjectRoot $ResolvedProjectRoot -Section "dotnet" -Key "fwgen"
$ConfiguredProjectName = Get-FwTomlValue -ProjectRoot $ResolvedProjectRoot -Section "project" -Key "name"

$ResolvedCSharpProject = if ([string]::IsNullOrWhiteSpace($CSharpProject)) {
    if ([string]::IsNullOrWhiteSpace($ConfiguredCSharpProject)) {
        $DefaultProjectName = if ([string]::IsNullOrWhiteSpace($ConfiguredProjectName)) { "Game" } else { $ConfiguredProjectName }
        Join-Path $ResolvedProjectRoot "${DefaultProjectName}.csproj"
    } else {
        Join-Path $ResolvedProjectRoot $ConfiguredCSharpProject
    }
} else {
    $CSharpProject
}

$ResolvedGeneratorProject = if ([string]::IsNullOrWhiteSpace($GeneratorProject)) {
    if ([string]::IsNullOrWhiteSpace($ConfiguredGeneratorProject)) {
        Join-Path $ResolvedProjectRoot "fw/fwc/csharp/FwGen/FwGen.csproj"
    } else {
        Join-Path $ResolvedProjectRoot $ConfiguredGeneratorProject
    }
} else {
    $GeneratorProject
}

$Configuration = if ($Release) { "Release" } else { "Debug" }

Push-Location $ResolvedProjectRoot
try {
    # Build the development tool separately so its diagnostics cannot corrupt JSON.
    & dotnet build $ResolvedGeneratorProject --nologo --verbosity quiet
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $Runtime = Get-FwRuntime -ProjectRoot $ResolvedProjectRoot -GeneratorProject $ResolvedGeneratorProject
    if (-not $PSBoundParameters.ContainsKey('GenCommands')) { $GenCommands = @($Runtime.generationCommands) }
    if (-not $Runtime.gameUsesCSharp -and -not [string]::IsNullOrWhiteSpace($CSharpProject)) { throw '-CSharpProject is incompatible with the gdscript game runtime.' }
    $GenScript = Join-Path $PSScriptRoot "gen.ps1"
    foreach ($Command in $GenCommands) {
        & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $GenScript $Command `
            -ProjectRoot $ResolvedProjectRoot `
            -GeneratorProject $ResolvedGeneratorProject
        if ($LASTEXITCODE -ne 0) {
            exit $LASTEXITCODE
        }
    }

    if ($Release) {
        foreach ($Command in $ReleaseGenCommands) {
            & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $GenScript $Command `
                -ProjectRoot $ResolvedProjectRoot `
                -GeneratorProject $ResolvedGeneratorProject
            if ($LASTEXITCODE -ne 0) {
                exit $LASTEXITCODE
            }
        }
    }

    if ($Runtime.gameUsesCSharp) {
        & dotnet build $ResolvedCSharpProject -c $Configuration
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } else {
        $Editor = Resolve-FwGodot -GameUsesCSharp $false -Executable $Godot
        Invoke-FwGodotImport -Executable $Editor.Path -ProjectRoot $ResolvedProjectRoot -TimeoutSeconds $GodotImportTimeoutSeconds
    }
}
finally {
    Pop-Location
}
