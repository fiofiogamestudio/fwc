param(
    [string]$GodotBin = $env:GODOT_GDSCRIPT_BIN,
    # Use the matching Godot 4.6.2 web_nothreads_release.zip for this single-thread preset.
    [string]$WebTemplate = "",
    [switch]$KeepFixture
)

$ErrorActionPreference = 'Stop'
$FwRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$GeneratorFile = @('Debug', 'Release') | ForEach-Object {
    Get-Item -LiteralPath (Join-Path $FwRoot "csharp/FwGen/bin/$_/net8.0/FwGen.dll") -ErrorAction SilentlyContinue
} | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
if ($null -eq $GeneratorFile) { throw 'Build csharp/FwGen/FwGen.csproj before running this integration test.' }
$Generator = $GeneratorFile.FullName
if ([string]::IsNullOrWhiteSpace($GodotBin) -or -not (Test-Path -LiteralPath $GodotBin -PathType Leaf)) {
    throw 'Pass -GodotBin with standard Godot 4.6.2, or set GODOT_GDSCRIPT_BIN.'
}
$GodotBin = (Resolve-Path -LiteralPath $GodotBin).Path
if ($WebTemplate) {
    $WebTemplate = (Resolve-Path -LiteralPath $WebTemplate).Path
    if ([IO.Path]::GetFileName($WebTemplate) -ne 'web_nothreads_release.zip') {
        throw '-WebTemplate must be the official web_nothreads_release.zip; a custom threaded template overrides the single-thread preset.'
    }
}
$Dotnet = (Get-Command dotnet -CommandType Application -ErrorAction Stop).Source
$TempBase = [IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) 'fw gdscript tests'))
$Fixture = [IO.Path]::GetFullPath((Join-Path $TempBase ([Guid]::NewGuid().ToString('N'))))
$ProjectName = 'GdProbe' + [Guid]::NewGuid().ToString('N')
$Utf8 = [Text.UTF8Encoding]::new($false)
$Report = [ordered]@{ passed = $false; fixture = $Fixture; editorProbe = 'not_run'; binaryReader = 'not_run'; webExport = 'not_requested'; browser = 'not_run' }

function Write-Text([string]$Path, [string]$Content) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)) | Out-Null
    [IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"), $Utf8)
}

function Copy-SourceTree([string]$Source, [string]$Target) {
    [IO.Directory]::CreateDirectory($Target) | Out-Null
    foreach ($Entry in Get-ChildItem -LiteralPath $Source -Force) {
        if ($Entry.Name -eq '.git') { continue }
        if (($Entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($Entry.PSIsContainer) {
            if ($Entry.Name -in @('.git', '.local', '.godot', 'bin', 'obj', 'node_modules', '.cache')) { continue }
            Copy-SourceTree $Entry.FullName (Join-Path $Target $Entry.Name)
        } else { Copy-Item -LiteralPath $Entry.FullName -Destination (Join-Path $Target $Entry.Name) }
    }
}

function Quote-Argument([string]$Value) {
    # Native process quoting only; no shell or command interpolation.
    return '"' + [regex]::Replace([regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
}

function Invoke-Checked([string]$Executable, [string[]]$Arguments, [string]$Label, [int]$Timeout = 90) {
    $Info = [Diagnostics.ProcessStartInfo]::new()
    $Info.FileName = $Executable
    $Info.Arguments = ($Arguments | ForEach-Object { Quote-Argument $_ }) -join ' '
    $Info.WorkingDirectory = $Fixture
    $Info.UseShellExecute = $false
    $Info.CreateNoWindow = $true
    $Info.RedirectStandardOutput = $true
    $Info.RedirectStandardError = $true
    $Process = [Diagnostics.Process]::Start($Info)
    $OutputTask = $Process.StandardOutput.ReadToEndAsync()
    $ErrorTask = $Process.StandardError.ReadToEndAsync()
    if (-not $Process.WaitForExit($Timeout * 1000)) {
        Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
        $Process.WaitForExit()
        throw "$Label timed out after $Timeout seconds."
    }
    $Output = $OutputTask.Result + $ErrorTask.Result
    Write-Text (Join-Path $Fixture "logs/$Label.log") $Output
    if ($Process.ExitCode -ne 0 -or $Output -match '(?im)(SCRIPT ERROR|Parse Error|Compile Error|Can''t run project|^ERROR:)') {
        throw "$Label failed (exit $($Process.ExitCode)):`n$Output"
    }
    Write-Host "$Label passed"
    return $Output
}

function Invoke-Gen([string[]]$Arguments, [string]$Label) {
    Invoke-Checked $Dotnet (@($Generator, '--root', $Fixture) + $Arguments) $Label | Out-Null
}

function Snapshot-Generated {
    $Files = foreach ($Directory in @('src/scripts/_gen', 'src/scripts/_fw', 'assets/config')) {
        $Path = Join-Path $Fixture $Directory
        if (Test-Path -LiteralPath $Path) {
            foreach ($File in Get-ChildItem -LiteralPath $Path -File -Recurse) {
                $File.FullName.Substring($Fixture.Length) + '=' + (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
            }
        }
    }
    return ($Files | Sort-Object) -join "`n"
}

[IO.Directory]::CreateDirectory($Fixture) | Out-Null
try {
    $Version = Invoke-Checked $GodotBin @('--version') 'godot-version'
    if ($Version.Trim() -notmatch '^4\.6\.2\.' -or $Version -match '(?i)mono') {
        throw "Expected standard Godot 4.6.2; got $Version"
    }
    Copy-SourceTree $FwRoot (Join-Path $Fixture 'fw/fwc')
    Write-Text (Join-Path $Fixture 'fw/fwc/.gdignore') "# Development framework sources are not Godot resources.`n"
    Invoke-Gen @('craft', 'fw-new', '--name', $ProjectName, '--runtime', 'gdscript') 'new'
    $CsvPath = Join-Path $Fixture 'src/config/game.csv.txt'
    Write-Text $CsvPath "key,title,increment_amount`ndefault,$ProjectName,3`n"
    Invoke-Gen @('config_pack') 'pack-three'
    $Before = Snapshot-Generated
    foreach ($Command in @('sync', 'system', 'config')) { Invoke-Gen @($Command) "regenerate-$Command" }
    Invoke-Gen @('config_pack') 'repack'
    if ((Snapshot-Generated) -cne $Before) { throw 'Repeated generation changed generated content.' }
    $Report.idempotence = 'passed'
    # Separate source and pack values to make the actual read branch observable.
    Write-Text $CsvPath "key,title,increment_amount`ndefault,$ProjectName,7`n"
    [IO.Directory]::CreateDirectory((Join-Path $Fixture 'src/tests')) | Out-Null
    Write-Text (Join-Path $Fixture 'src/tests/gdscript_runtime.gd') ([IO.File]::ReadAllText((Join-Path $FwRoot 'tests/gdscript_runtime.gd')).Replace('res://scripts/', 'res://src/scripts/'))
    Copy-Item -LiteralPath (Join-Path $FwRoot 'tests/gdscript_runtime.gd.uid') -Destination (Join-Path $Fixture 'src/tests/gdscript_runtime.gd.uid') -Force
    Invoke-Checked $GodotBin @('--headless', '--path', $Fixture, '--editor', '--import') 'editor-import' | Out-Null
    Invoke-Gen @('check') 'check-after-import'
    $Probe = Invoke-Checked $GodotBin @('--headless', '--path', $Fixture, '--script', 'res://src/tests/gdscript_runtime.gd') 'runtime-probe' 30
    if ($Probe -notmatch 'GDSCRIPT_RUNTIME_OK' -or $Probe -notmatch 'GDSCRIPT_FEATURE editor=true active_amount=7 packed_amount=3') {
        throw 'Probe did not report its successful assertions and actual editor configuration branch.'
    }
    $Report.editorProbe = 'passed: editor=true, source amount=7, gameplay/UI/events/save restore'
    $Report.binaryReader = 'passed: generated binary reader returned packed amount=3; exported feature branch not exercised here'
    if ($WebTemplate) {
        $Presets = Join-Path $Fixture 'export_presets.cfg'
        $Text = [IO.File]::ReadAllText($Presets).Replace('custom_template/release=""', 'custom_template/release="' + $WebTemplate.Replace('\', '/') + '"')
        Write-Text $Presets $Text
        [IO.Directory]::CreateDirectory((Join-Path $Fixture 'output/web')) | Out-Null
        Invoke-Checked $GodotBin @('--headless', '--path', $Fixture, '--export-release', 'Web', 'output/web/index.html') 'web-export' 120 | Out-Null
        $Artifacts = foreach ($Extension in @('html', 'js', 'wasm', 'pck')) {
            $Path = Join-Path $Fixture "output/web/index.$Extension"
            if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Item -LiteralPath $Path).Length -eq 0) { throw "Missing Web output: $Path" }
            [ordered]@{ path = $Path; bytes = (Get-Item -LiteralPath $Path).Length; sha256 = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
        }
        $Report.webExport = 'passed; source amount=7, packed amount=3, tests/tools excluded by preset'
        $Report.webArtifacts = @($Artifacts)
    }
    $Report.passed = $true
} catch {
    $Report.error = $_.Exception.Message
    throw
} finally {
    Write-Text (Join-Path $Fixture 'gdscript-report.json') ($Report | ConvertTo-Json -Depth 6)
    if ($KeepFixture -or -not $Report.passed) {
        Write-Host "Retained fixture and report: $Fixture"
    } else {
        $ResolvedFixture = (Resolve-Path -LiteralPath $Fixture).Path
        if (-not $ResolvedFixture.StartsWith($TempBase + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or (Get-Item -LiteralPath $Fixture).LinkType) {
            throw "Refusing cleanup outside isolated test workspace: $ResolvedFixture"
        }
        Write-Host ($Report | ConvertTo-Json -Depth 6)
        Remove-Item -LiteralPath $ResolvedFixture -Recurse -Force
    }
}
