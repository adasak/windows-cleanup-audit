#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$LiteralPath,
    [ValidateRange(1,10000000)][int]$MaxEntries = 100000
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Reparse, offline, recall-on-open and recall-on-data-access flags.
$skipMask = 0x441400
function Get-LocalCandidate([string]$Name) {
    if ($Name -notmatch '^[A-Za-z]:\\' -or $Name.Substring(2) -match '[:*?\/]' -or
        $Name -match '(^|\\)(\.{1,2}|[^\\]*[. ])(\\|$)') { throw 'Use a full local literal path without dot segments.' }
    $path = [IO.Path]::GetFullPath($Name).TrimEnd('\')
    if ($path.Length -lt 4) { throw 'Volume roots are outside this scan.' }
    $root = [IO.Path]::GetPathRoot($path)
    if ([IO.DriveInfo]::new($root).DriveType -ne [IO.DriveType]::Fixed) { throw 'Only local fixed drives are supported.' }
    $current = $root
    foreach ($segment in $path.Substring($root.Length).Split('\')) {
        $current = [IO.Path]::Combine($current,$segment)
        $attributes = [IO.File]::GetAttributes($current)
        if (([int]$attributes -band $skipMask) -ne 0) { throw 'Skipped a link or offline entry.' }
    }
    $path
}
# Validate every root before scanning. Do not count overlapping roots twice.
$paths = @($LiteralPath | ForEach-Object { Get-LocalCandidate $_ } | Sort-Object Length)
$selected = [Collections.Generic.List[string]]::new()
foreach ($path in $paths) {
    $covered = $false
    foreach ($parent in $selected) {
        if ($path -ieq $parent -or $path.StartsWith($parent+'\',[StringComparison]::OrdinalIgnoreCase)) {
            $covered = $true
            Write-Warning 'An overlapping path was excluded.'
            break
        }
    }
    if ($covered) { continue }
    $selected.Add($path)
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($path)
    [long]$bytes = 0
    $files = 0; $skipped = 0; $errors = 0; $seen = 0; $limited = $false
    while ($pending.Count -gt 0 -and !$limited) {
        $current = $pending.Pop()
        try {
            $attr = [int][IO.File]::GetAttributes($current)
            if ($attr -band $skipMask) { $skipped++; continue }
            if (!($attr -band 16)) {
                $bytes += [IO.FileInfo]::new($current).Length
                $files++
                continue
            }
            foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
                if ($seen -ge $MaxEntries) { $limited = $true; break }
                $seen++
                $pending.Push($entry)
            }
        } catch { $errors++ }
    }
    [pscustomobject]@{
        Path=$path; Files=$files; LogicalBytes=$bytes; Skipped=$skipped
        Errors=$errors; LimitReached=$limited; Partial=($limited -or $errors -gt 0 -or $skipped -gt 0)
    }
}
