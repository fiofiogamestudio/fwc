$ErrorActionPreference = 'Stop'
$launchDirectory = (Get-Location).Path
$componentRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$projectArgument = $null
$godotArgument = $null
$checkOnly = $false
. (Join-Path $PSScriptRoot 'runtime.ps1')

function Resolve-LaunchPath([string]$Value) {
    $candidate = if ([IO.Path]::IsPathRooted($Value)) { $Value } else { Join-Path $launchDirectory $Value }
    return (Resolve-Path -LiteralPath $candidate).Path
}

try {
    for ($index = 0; $index -lt $args.Count; $index++) {
        $argument = $args[$index]
        switch ($argument) {
            '--help' {
                Write-Host 'Usage: start.bat [project directory or project.godot] [--godot executable] [--check]'
                Write-Host 'No project: open the FWC source folder. With a project: open it in the Godot editor.'
                Write-Host '--check validates runtime/editor compatibility without building FwGen, opening windows or importing a project.'
                Write-Host 'Relative paths are resolved from the directory where you invoked this command.'
                exit 0
            }
            '--check' { $checkOnly = $true }
            '--godot' {
                $index++
                if ($index -ge $args.Count -or [string]::IsNullOrWhiteSpace($args[$index])) { throw '--godot requires an executable path.' }
                $godotArgument = $args[$index]
            }
            default {
                if ($argument.StartsWith('-')) { throw "Unknown option: $argument. Use --help." }
                if ($null -ne $projectArgument) { throw 'Pass only one project directory or project.godot file.' }
                $projectArgument = $argument
            }
        }
    }
    foreach ($required in @('README.md', 'scripts', 'csharp', 'docs/use.md')) {
        if (-not (Test-Path -LiteralPath (Join-Path $componentRoot $required))) { throw "Incomplete FWC source: missing $required." }
    }
    Set-Location -LiteralPath $componentRoot
    if ($null -eq $projectArgument) {
        if ($godotArgument) { throw '--godot requires an explicit project directory or project.godot.' }
        Write-Host "FWC source: $componentRoot"
        Write-Host 'FWC supports csharp and gdscript game runtimes. Its development-time generator uses .NET. Read README.md or docs/use.md to integrate it.'
        Write-Host 'To edit an existing game: start.bat "D:\Games\My Game\project.godot"'
        if ($checkOnly) { Write-Host 'FWC_CHECK_OK: source paths exist.' }
        else { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $componentRoot + '"') -ErrorAction Stop | Out-Null }
        exit 0
    }
    $projectPath = Resolve-LaunchPath $projectArgument
    if (Test-Path -LiteralPath $projectPath -PathType Container) { $projectPath = Join-Path $projectPath 'project.godot' }
    if (-not (Test-Path -LiteralPath $projectPath -PathType Leaf) -or [IO.Path]::GetFileName($projectPath) -ne 'project.godot') {
        throw "Expected an existing project.godot: $projectPath"
    }
    $projectRoot = Split-Path -Parent $projectPath
    $runtime = Get-FwRuntime -ProjectRoot $projectRoot -GeneratorProject (Join-Path $componentRoot 'csharp/FwGen/FwGen.csproj')
    $editorInfo = Resolve-FwGodot -GameUsesCSharp $runtime.gameUsesCSharp -Executable $godotArgument -LaunchDirectory $launchDirectory
    $godotExecutable = $editorInfo.Path
    Write-Host "Game runtime: $($runtime.game); generator: .NET; editor: $($editorInfo.Version)"
    Write-Host "Godot: $godotExecutable"
    Write-Host "Project: $projectPath"
    if ($checkOnly) { Write-Host 'FWC_CHECK_OK: project runtime and editor are compatible.'; exit 0 }
    $editor = Start-Process -FilePath $godotExecutable -ArgumentList @('--editor', '--path', ('"' + $projectRoot.Replace('\', '/') + '"')) -WorkingDirectory $projectRoot -PassThru -ErrorAction Stop
    # Detect an immediate launch failure while leaving a working editor open.
    if ($editor.WaitForExit(1500) -and $editor.ExitCode -ne 0) {
        [Console]::Error.WriteLine("Godot exited with code $($editor.ExitCode). Check the selected editor and project.")
        exit $editor.ExitCode
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine("FWC launch failed: $($_.Exception.Message)")
    exit 1
}
