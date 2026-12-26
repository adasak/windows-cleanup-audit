#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Registry')]
param(
    [Parameter(ParameterSetName='Sample',Mandatory)][AllowEmptyString()][string]$SamplePath
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Read-PathEntries([string]$Scope,[string]$Value,[string]$Kind) {
    $known = @{}
    $index = 0
    foreach ($entry in $Value.Split(';')) {
        $index++
        $expanded = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
        $state = 'Review'
        $duplicate = $null
        if ([string]::IsNullOrWhiteSpace($expanded)) { $state = 'Empty' }
        elseif ($expanded -match '%[^%]+%') { $state = 'Unresolved' }
        elseif ($expanded -notmatch '^[a-zA-Z]:\\' -or $expanded.Substring(2) -match '[:*?]' -or
            $expanded -match '(^|\\)\.{1,2}(\\|$)') { $state = 'NotChecked' }
        else {
            try {
                $key = $entry.Trim().Trim('"').TrimEnd('\')
                if ($known.ContainsKey($key)) { $duplicate = $known[$key] } else { $known[$key] = $index }
                $root = [IO.Path]::GetPathRoot($expanded)
                if ([IO.DriveInfo]::new($root).DriveType -ne [IO.DriveType]::Fixed) { $state='NotChecked' }
                else {
                    $cursor = $root
                    $state = 'Directory'
                    foreach ($part in $expanded.Substring($root.Length).Split('\')) {
                        if (!$part) { continue }
                        $cursor = [IO.Path]::Combine($cursor,$part)
                        $a = [int][IO.File]::GetAttributes($cursor)
                        if ($a -band 0x441400) { $state='LinkOrOffline'; break }
                        if (!($a -band 16)) { $state='NotDirectory'; break }
                    }
                }
            } catch [IO.FileNotFoundException] { $state='Missing' }
              catch [IO.DirectoryNotFoundException] { $state='Missing' }
              catch { $state='Unknown' }
        }
        [pscustomobject]@{Scope=$Scope;Type=$Kind;Index=$index;Raw=$entry;State=$state;DuplicateOf=$duplicate}
    }
}
if ($PSCmdlet.ParameterSetName -eq 'Sample') { Read-PathEntries 'Sample' $SamplePath 'Sample'; return }
foreach ($scope in 'Machine','User') {
    $keyPath = if ($scope -eq 'Machine') {
        'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
    } else { 'HKCU:\Environment' }
    try {
        $key = Get-Item -LiteralPath $keyPath -ErrorAction Stop
        $raw = $key.GetValue('Path',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($null -eq $raw) { Write-Warning "$scope PATH is absent."; continue }
        Read-PathEntries $scope $raw ($key.GetValueKind('Path').ToString())
    } catch { Write-Warning "$scope PATH was not fully readable." }
}
