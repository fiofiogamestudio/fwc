# Find the host without assuming the framework is installed one directory deep.
function Resolve-FwProjectRoot {
    param([string]$RequestedRoot, [string]$FrameworkRoot, [string]$FrameworkPath = 'fw/fwc')
    if (-not [string]::IsNullOrWhiteSpace($RequestedRoot)) {
        return (Resolve-Path -LiteralPath $RequestedRoot).Path
    }
    $Ancestor = [IO.DirectoryInfo]::new($FrameworkRoot).Parent
    while ($null -ne $Ancestor) {
        if ((Test-Path -LiteralPath (Join-Path $Ancestor.FullName 'fw.toml')) -or
            (Test-Path -LiteralPath (Join-Path $Ancestor.FullName 'project.godot'))) {
            return $Ancestor.FullName
        }
        $Ancestor = $Ancestor.Parent
    }
    $CandidateRoot = [IO.DirectoryInfo]::new($FrameworkRoot)
    foreach ($Part in $FrameworkPath.Replace('\', '/').Split('/')) { $CandidateRoot = $CandidateRoot.Parent }
    if ($null -eq $CandidateRoot) { throw 'Cannot find project root. Pass -ProjectRoot explicitly.' }
    return $CandidateRoot.FullName
}
