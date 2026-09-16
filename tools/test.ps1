param(
    [switch]$SkipGodot,
    [string]$FrameworkPath = "fw/fwc"
)

$ErrorActionPreference = "Stop"
$GodotEditorTimeoutSeconds = if ($env:FW_GODOT_EDITOR_TIMEOUT_SECONDS) {
    [int]$env:FW_GODOT_EDITOR_TIMEOUT_SECONDS
} else {
    90
}
$GodotRunTimeoutSeconds = if ($env:FW_GODOT_RUN_TIMEOUT_SECONDS) {
    [int]$env:FW_GODOT_RUN_TIMEOUT_SECONDS
} else {
    30
}
if ($GodotEditorTimeoutSeconds -le 0 -or $GodotRunTimeoutSeconds -le 0) {
    throw "Godot test timeouts must be positive seconds."
}
$FwRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TempBase = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) "fw template tests"))
$TestRoot = [IO.Path]::GetFullPath((Join-Path $TempBase ([Guid]::NewGuid().ToString("N"))))
$FrameworkPath = $FrameworkPath.Replace('\', '/')
foreach ($Part in $FrameworkPath.Split('/')) {
    if ($Part -in @('', '.', '..') -or $Part -notmatch '\A[A-Za-z0-9_. -]+\z' -or $Part.EndsWith(' ') -or $Part.EndsWith('.')) {
        throw 'FrameworkPath must be a project-relative path without traversal or shell metacharacters.'
    }
}
$FwLink = Join-Path $TestRoot $FrameworkPath
$Succeeded = $false
$PreviousGodotBin = $env:GODOT_BIN

if (-not $TestRoot.StartsWith($TempBase + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw "unsafe test root: $TestRoot"
}

function Assert-GodotLog {
    param(
        [string]$Path,
        [string]$Label,
        [switch]$AllowFaultInjection
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "$Label did not create a Godot log."
    }
    $Content = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ($AllowFaultInjection) {
        $Content = $Content.Replace("ERROR: System 'second' init must return true; initialization failed.", "EXPECTED: system init failure")
        $Content = $Content.Replace("ERROR: System manager tick cannot be reentered.", "EXPECTED: recursive tick rejection")
        $Content = $Content.Replace("ERROR: FUI can only open scenes whose root extends FForm.", "EXPECTED: invalid form rejection")
        $Content = $Content.Replace("ERROR: FUI form id cannot be empty.", "EXPECTED: empty form id rejection")
    }
    $ProjectErrorPattern = '(?im)(SCRIPT ERROR|Parse Error|Compile Error|Can''t run project|^ERROR:)'
    if ($Content -match $ProjectErrorPattern) {
        throw "$Label reported a Godot error:`n$Content"
    }
}

function Resolve-GodotDotNet {
    $Candidates = @()
    foreach ($Variable in @("GODOT_BIN", "GODOT", "GODOT4")) {
        $Value = [Environment]::GetEnvironmentVariable($Variable)
        if (-not [string]::IsNullOrWhiteSpace($Value)) {
            $Candidates += $Value
        }
    }
    foreach ($Name in @("godot_mono", "godot4_mono", "godot_console", "godot", "godot4")) {
        $Command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
        if ($null -ne $Command) {
            $Candidates += $Command.Source
        }
    }

    foreach ($Candidate in $Candidates | Select-Object -Unique) {
        if (-not (Test-Path -LiteralPath $Candidate -PathType Leaf)) {
            continue
        }
        $Executable = Get-Item -LiteralPath $Candidate
        if ($null -ne $Executable.LinkType -and $null -ne $Executable.Target) {
            $TargetPath = @($Executable.Target)[0]
            if (-not [IO.Path]::IsPathRooted($TargetPath)) {
                $TargetPath = Join-Path $Executable.DirectoryName $TargetPath
            }
            if (Test-Path -LiteralPath $TargetPath -PathType Leaf) {
                $Executable = Get-Item -LiteralPath $TargetPath
            }
        }
        $GodotSharp = Join-Path $Executable.DirectoryName "GodotSharp"
        if ($Executable.Name -match '(?i)mono' -or (Test-Path -LiteralPath $GodotSharp -PathType Container)) {
            return $Executable.FullName
        }
    }
    return $null
}

function Invoke-Godot {
    param(
        [string]$Executable,
        [string[]]$Arguments,
        [string]$Label,
        [int]$TimeoutSeconds
    )

    $ArgumentLine = ($Arguments | ForEach-Object { ConvertTo-NativeArgument $_ }) -join " "
    $StartInfo = [Diagnostics.ProcessStartInfo]::new()
    $StartInfo.FileName = $Executable
    $StartInfo.Arguments = $ArgumentLine
    $StartInfo.UseShellExecute = $false
    $StartInfo.CreateNoWindow = $true
    $Process = [Diagnostics.Process]::Start($StartInfo)
    if ($null -eq $Process) {
        throw "$Label could not start."
    }
    if (-not $Process.WaitForExit($TimeoutSeconds * 1000)) {
        Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
        $Process.WaitForExit()
        throw "$Label timed out after $TimeoutSeconds seconds."
    }
    if ($Process.ExitCode -ne 0) {
        throw "$Label exited with code $($Process.ExitCode)."
    }
}

function ConvertTo-NativeArgument {
    param([string]$Value)

    if ($Value -notmatch '[\s"]') {
        return $Value
    }

    $Builder = [Text.StringBuilder]::new()
    [void]$Builder.Append('"')
    $Backslashes = 0
    foreach ($Character in $Value.ToCharArray()) {
        if ($Character -eq '\') {
            $Backslashes++
            continue
        }
        if ($Character -eq '"') {
            for ($Index = 0; $Index -lt ($Backslashes * 2 + 1); $Index++) {
                [void]$Builder.Append('\')
            }
            [void]$Builder.Append('"')
            $Backslashes = 0
            continue
        }
        for ($Index = 0; $Index -lt $Backslashes; $Index++) {
            [void]$Builder.Append('\')
        }
        $Backslashes = 0
        [void]$Builder.Append($Character)
    }
    for ($Index = 0; $Index -lt ($Backslashes * 2); $Index++) {
        [void]$Builder.Append('\')
    }
    [void]$Builder.Append('"')
    return $Builder.ToString()
}

function Get-TreeSnapshot {
    param(
        [string]$Root,
        [string[]]$RelativeRoots
    )

    $RootPath = [IO.Path]::GetFullPath($Root).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $Entries = foreach ($RelativeRoot in $RelativeRoots) {
        $Path = Join-Path $Root $RelativeRoot
        if (-not (Test-Path -LiteralPath $Path)) {
            continue
        }
        foreach ($File in Get-ChildItem -LiteralPath $Path -Recurse -File) {
            $Relative = $File.FullName.Substring($RootPath.Length).TrimStart('\', '/').Replace('\', '/')
            "$Relative=$((Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash)"
        }
    }
    return ($Entries | Sort-Object) -join "`n"
}

function Assert-FrameworkClean {
    param([string]$Label)

    $Status = & git -C $FwLink status --porcelain --untracked-files=all
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect the framework fixture after $Label." }
    if ($Status) { throw "The framework fixture became dirty after ${Label}:`n$($Status -join "`n")" }
    Write-Host "Framework Git worktree stayed clean after $Label."
}

try {
    Get-Command git -CommandType Application -ErrorAction Stop | Out-Null
    $Godot = if ($SkipGodot) { $null } else { Resolve-GodotDotNet }
    if ($env:CI -eq "true" -and $null -eq $Godot) {
        throw "CI requires Godot .NET; headless checks cannot be skipped."
    }
    # Generated-code tests must use the same resolved engine as the template tests.
    [Environment]::SetEnvironmentVariable("GODOT_BIN", $Godot, "Process")
    foreach ($Pair in @(
        @{ Source = "docs\rule.md"; Mirror = "templates\fw_new\default\docs\fw\rule.md.tpl" },
        @{ Source = "docs\spec.md"; Mirror = "templates\fw_new\default\docs\fw\spec.md.tpl" },
        @{ Source = "docs\use.md"; Mirror = "templates\fw_new\default\docs\fw\use.md.tpl" }
    )) {
        $Source = Join-Path $FwRoot $Pair.Source
        $Mirror = Join-Path $FwRoot $Pair.Mirror
        if (-not (Test-Path -LiteralPath $Source) -or -not (Test-Path -LiteralPath $Mirror)) {
            throw "framework mirror is missing: $($Pair.Source) -> $($Pair.Mirror)"
        }
        if ((Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $Mirror -Algorithm SHA256).Hash) {
            throw "framework mirror is stale: $($Pair.Source) -> $($Pair.Mirror)"
        }
    }

    & dotnet build (Join-Path $FwRoot "csharp\FwGen\FwGen.csproj") -c Release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet run --project (Join-Path $FwRoot "csharp\FwGenTests\FwGenTests.csproj") -c Release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet run --project (Join-Path $FwRoot "csharp\Fw.Verify\Fw.Verify.csproj") -c Release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    New-Item -ItemType Directory -Path $TestRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $FwLink -Force | Out-Null
    foreach ($Item in Get-ChildItem -LiteralPath $FwRoot -Force) {
        if ($Item.Name -in @(".git", ".local")) {
            continue
        }
        Copy-Item -LiteralPath $Item.FullName -Destination $FwLink -Recurse -Force
    }
    Get-ChildItem -LiteralPath $FwLink -Directory -Recurse -Force |
        Where-Object { $_.Name -in @("bin", "obj", ".godot") } |
        Sort-Object { $_.FullName.Length } -Descending |
        Remove-Item -Recurse -Force
    if (-not (Test-Path -LiteralPath (Join-Path $FwLink 'csharp/.gdignore') -PathType Leaf)) {
        throw 'FWC must exclude its C# CLI and verification tooling from Godot resource imports.'
    }
    # Commit only the disposable copy, so imports must preserve a real component worktree.
    & git -C $FwLink init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the framework fixture repository.' }
    & git -C $FwLink add --all
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the framework fixture.' }
    & git -C $FwLink -c user.name=FWC-Test -c user.email=fwc-test@example.invalid -c commit.gpgSign=false -c "core.hooksPath=$TestRoot/no-hooks" commit --quiet -m 'Framework test fixture'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the framework fixture.' }
    & git -C $FwLink ls-files --error-unmatch csharp/.gdignore | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'The Godot tooling boundary must be part of the component commit.' }
    $Generator = Join-Path $FwRoot "csharp\FwGen\FwGen.csproj"
    & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $FwRoot 'tools/new.ps1') -ProjectRoot $TestRoot -Name fw_audit -FrameworkPath $FrameworkPath -GeneratorProject $Generator
    if ($LASTEXITCODE -ne 0) { throw 'Template creation failed.' }
    & (Join-Path $TestRoot 'start.bat') -Action check
    if ($LASTEXITCODE -ne 0) { throw 'The root start.bat check entrypoint failed.' }
    if (Test-Path -LiteralPath (Join-Path $TestRoot ".codex\skills")) {
        throw "The default FWC template must not install agent skills; FWS is optional and separate."
    }
    $HostProject = Join-Path $TestRoot "host_audit.csproj"
    [IO.File]::WriteAllText(
        $HostProject,
        "<Project Sdk=`"Microsoft.NET.Sdk`">`n  <PropertyGroup>`n    <EnableDefaultCompileItems>false</EnableDefaultCompileItems>`n  </PropertyGroup>`n  <Import Project=`"src/csharp/_gen/_fw_host.props`" />`n</Project>`n",
        [Text.UTF8Encoding]::new($false)
    )
    & dotnet run --project $Generator -c Release -- --root $TestRoot check
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $GeneratedBefore = Get-TreeSnapshot -Root $TestRoot -RelativeRoots @(
        "src\scripts\_gen",
        "src\scripts\_fw",
        "src\csharp\_gen",
        "$FrameworkPath/scripts/.gdignore"
    )
    foreach ($Command in @("sync", "system", "bridge", "config")) {
        & dotnet run --project $Generator -c Release -- --root $TestRoot $Command
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $GeneratedAfter = Get-TreeSnapshot -Root $TestRoot -RelativeRoots @(
        "src\scripts\_gen",
        "src\scripts\_fw",
        "src\csharp\_gen",
        "$FrameworkPath/scripts/.gdignore"
    )
    if ($GeneratedBefore -ne $GeneratedAfter) {
        throw "repeated generation is not deterministic."
    }
    Add-Content -LiteralPath (Join-Path $TestRoot "src\csharp\_gen\_core_systems.cs") -Value "// tampered"
    & dotnet run --project $Generator -c Release -- --root $TestRoot check
    if ($LASTEXITCODE -eq 0) { throw "fw check accepted a modified generated file." }
    & dotnet run --project $Generator -c Release -- --root $TestRoot system
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet run --project $Generator -c Release -- --root $TestRoot check
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Add-Content -LiteralPath (Join-Path $TestRoot "src\scripts\_fw\fw\rt\system\_app_root.gd") -Value "# tampered"
    & dotnet run --project $Generator -c Release -- --root $TestRoot check
    if ($LASTEXITCODE -eq 0) { throw "fw check accepted a modified kit projection." }
    & dotnet run --project $Generator -c Release -- --root $TestRoot sync
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet run --project $Generator -c Release -- --root $TestRoot check
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet run --project $Generator -c Release -- --root $TestRoot config_pack
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $PackBefore = Get-TreeSnapshot -Root $TestRoot -RelativeRoots @("assets\config")
    & dotnet run --project $Generator -c Release -- --root $TestRoot config_pack
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $PackAfter = Get-TreeSnapshot -Root $TestRoot -RelativeRoots @("assets\config")
    if ($PackBefore -ne $PackAfter) {
        throw "repeated config packing is not deterministic."
    }
    & dotnet build (Join-Path $TestRoot "fw_audit.sln") -c ExportRelease
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet build (Join-Path $TestRoot "fw_audit.sln") -c Release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & dotnet build $HostProject -c Release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Assert-FrameworkClean -Label 'scaffold, generation and Release builds'

    if (-not $SkipGodot) {
        if ($null -ne $Godot) {
            & dotnet build (Join-Path $TestRoot "fw_audit.csproj") -c Debug
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            $EditorLog = Join-Path $TestRoot "godot_editor.log"
            Invoke-Godot `
                -Executable $Godot `
                -Arguments @("--headless", "--path", $TestRoot, "--log-file", $EditorLog, "--import") `
                -Label "Godot editor check" `
                -TimeoutSeconds $GodotEditorTimeoutSeconds
            Assert-GodotLog -Path $EditorLog -Label "Godot editor check"
            Assert-FrameworkClean -Label 'Godot resource import'
            & dotnet run --project $Generator -c Release -- --root $TestRoot check
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            & dotnet build (Join-Path $TestRoot "fw_audit.csproj") -c Debug
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            $ClassCache = Join-Path $TestRoot ".godot\global_script_class_cache.cfg"
            if (-not (Test-Path -LiteralPath $ClassCache)) {
                throw "Godot headless check did not create the script class cache."
            }
            $ProbeDir = Join-Path $TestRoot "src\scripts\_fw_probe"
            New-Item -ItemType Directory -Path $ProbeDir -Force | Out-Null
            $RuntimeProbe = Join-Path $ProbeDir "_runtime_test.gd"
            $ServicesProbe = Join-Path $ProbeDir "_verify_runtime.gd"
            $Utf8NoBom = [Text.UTF8Encoding]::new($false)
            $GMTestDir = Join-Path $TestRoot 'src/tests'
            New-Item -ItemType Directory -Path $GMTestDir -Force | Out-Null
            foreach ($Name in @('gm_runtime.gd', 'gm_runtime.gd.uid', 'gm_service_test.gd', 'gm_service_test.gd.uid')) {
                [IO.File]::WriteAllText((Join-Path $GMTestDir $Name), [IO.File]::ReadAllText((Join-Path $FwLink "tests/$Name")).Replace("res://scripts/", "res://src/scripts/").Replace("res://tests/", "res://src/tests/"), $Utf8NoBom)
            }
            [IO.File]::WriteAllText(
                $RuntimeProbe,
                [IO.File]::ReadAllText((Join-Path $FwLink "tests\runtime_test.gd"), [Text.Encoding]::UTF8).Replace(
                    "res://fw/scripts/fw",
                    "res://src/scripts/_fw/fw"
                ).Replace("res://fw/tests/gm_service_test.gd", "res://src/tests/gm_service_test.gd").Replace("res://fw/tests/", "res://$FrameworkPath/tests/"),
                $Utf8NoBom
            )
            [IO.File]::WriteAllText(
                $ServicesProbe,
                [IO.File]::ReadAllText((Join-Path $FwLink "tools\verify_runtime.gd"), [Text.Encoding]::UTF8).Replace(
                    "res://fw/scripts/fw",
                    "res://src/scripts/_fw/fw"
                ).Replace("res:fw/scripts/fw", "res:src/scripts/_fw/fw"),
                $Utf8NoBom
            )
            $RuntimeLog = Join-Path $TestRoot "godot_runtime.log"
            Invoke-Godot `
                -Executable $Godot `
                -Arguments @("--headless", "--path", $TestRoot, "--log-file", $RuntimeLog, "--script", "res://src/scripts/_fw_probe/_runtime_test.gd") `
                -Label "Godot runtime check" `
                -TimeoutSeconds $GodotRunTimeoutSeconds
            Assert-GodotLog -Path $RuntimeLog -Label "Godot runtime check" -AllowFaultInjection
            $GMLog = Join-Path $TestRoot 'godot_gm.log'
            Invoke-Godot `
                -Executable $Godot `
                -Arguments @('--headless', '--path', $TestRoot, '--log-file', $GMLog, '--script', 'res://src/tests/gm_runtime.gd') `
                -Label 'Godot GM interaction check' `
                -TimeoutSeconds $GodotRunTimeoutSeconds
            Assert-GodotLog -Path $GMLog -Label 'Godot GM interaction check'
            if ((Get-Content -LiteralPath $GMLog -Raw) -notmatch 'GM_RUNTIME_OK') {
                throw 'GM interaction test did not reach its success marker.'
            }
            $ServicesLog = Join-Path $TestRoot "godot_services.log"
            Invoke-Godot `
                -Executable $Godot `
                -Arguments @("--headless", "--path", $TestRoot, "--log-file", $ServicesLog, "--script", "res://src/scripts/_fw_probe/_verify_runtime.gd") `
                -Label "Godot services check" `
                -TimeoutSeconds $GodotRunTimeoutSeconds
            Assert-GodotLog -Path $ServicesLog -Label "Godot services check"
            & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $FwLink 'tools/verify_runtime.ps1') -ProjectRoot $TestRoot
            if ($LASTEXITCODE -ne 0) { throw 'The installed runtime verification entrypoint failed.' }
            $GameLog = Join-Path $TestRoot "godot_game.log"
            Invoke-Godot `
                -Executable $Godot `
                -Arguments @("--headless", "--path", $TestRoot, "--log-file", $GameLog, "--quit-after", "3") `
                -Label "Godot game check" `
                -TimeoutSeconds $GodotRunTimeoutSeconds
            Assert-GodotLog -Path $GameLog -Label "Godot game check"
            Assert-FrameworkClean -Label 'Godot runtime, services and main-scene checks'
        }
        else {
            Write-Host "Godot .NET not found; headless C# template check skipped. Set GODOT_BIN to enable it."
        }
    }

    $Succeeded = $true
}
finally {
    [Environment]::SetEnvironmentVariable("GODOT_BIN", $PreviousGodotBin, "Process")
    if (-not $Succeeded -and (Test-Path -LiteralPath $TestRoot)) {
        foreach ($Log in Get-ChildItem -LiteralPath $TestRoot -Filter "godot_*.log" -File -ErrorAction SilentlyContinue) {
            Write-Host "--- $($Log.Name) ---"
            Get-Content -LiteralPath $Log.FullName -Encoding UTF8
        }
    }
    if (Test-Path -LiteralPath $TestRoot) {
        Remove-Item -LiteralPath $TestRoot -Recurse -Force
    }
    if ((Test-Path -LiteralPath $TempBase) -and -not (Get-ChildItem -LiteralPath $TempBase -Force | Select-Object -First 1)) {
        Remove-Item -LiteralPath $TempBase -Force
    }
}

if ($Succeeded) {
    Write-Host "fw tests passed."
}
