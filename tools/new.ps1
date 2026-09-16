param(
    [string]$Name = "",

    [string]$ProjectRoot = "",

    [string]$GeneratorProject = "",

    [string]$FrameworkPath = "fw/fwc",

    [ValidateSet("csharp", "gdscript")]
    [string]$Runtime,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
$FrameworkPath = $FrameworkPath.Replace('\', '/')
foreach ($Part in $FrameworkPath.Split('/')) {
    if ($Part -in @('', '.', '..') -or $Part -notmatch '\A[A-Za-z0-9_. -]+\z' -or $Part.EndsWith(' ') -or $Part.EndsWith('.')) {
        throw 'FrameworkPath must be a project-relative path without traversal or shell metacharacters.'
    }
}

. (Join-Path $PSScriptRoot 'project.ps1')
$ResolvedProjectRoot = Resolve-FwProjectRoot -RequestedRoot $ProjectRoot -FrameworkRoot (Resolve-Path (Join-Path $PSScriptRoot '..')).Path -FrameworkPath $FrameworkPath

$ResolvedGeneratorProject = if ([string]::IsNullOrWhiteSpace($GeneratorProject)) {
    Join-Path $PSScriptRoot "../csharp/FwGen/FwGen.csproj"
} else {
    $GeneratorProject
}

Push-Location $ResolvedProjectRoot
try {
    $DotnetArgs = @(
        "run",
        "--project", $ResolvedGeneratorProject,
        "--",
        "--root", $ResolvedProjectRoot,
        "craft",
        "fw-new"
    )
    if ($PSBoundParameters.ContainsKey('FrameworkPath')) { $DotnetArgs += @('--framework-path', $FrameworkPath) }
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        $DotnetArgs += @("--name", $Name)
    }
    if ($PSBoundParameters.ContainsKey('Runtime')) {
        $DotnetArgs += @("--runtime", $Runtime)
    }
    if ($Force) {
        $DotnetArgs += "--force"
    }
    & dotnet @DotnetArgs
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
finally {
    Pop-Location
}
