#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateLength(2,120)][string]$Product,
    [switch]$SkipRegistry,
    [switch]$Network
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$needle = $Product.Trim()
if ($needle.Length -lt 2) { throw 'Please provide a distinctive literal product name.' }
function Add-Evidence([string]$Label,[string]$Identity,[string]$Location,[string]$State,[string]$Hint='') {
    $combined = @($Label,$Identity,$Location,$Hint) -join [Environment]::NewLine
    if ($combined.IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0) {
        [pscustomobject]@{
            Kind=$category; Name=$Label; Id=$Identity; Location=$Location; State=$State
        }
    }
}
function Read-Category([string]$category,[scriptblock]$Query) {
    $status = 'Queried'
    try { & $Query } catch { $status = 'Incomplete' }
    [pscustomobject]@{Kind='Coverage'; Name=$category; Id=''; Location=''; State=$status}
}
# Never echo a service command line, task arguments or uninstall string.
if (!$SkipRegistry) {
    $views = @('Registry32')
    if ([Environment]::Is64BitOperatingSystem) { $views += 'Registry64' }
    foreach ($hive in 'CurrentUser','LocalMachine') {
        foreach ($view in $views) {
            foreach ($group in 'Uninstall','Run','RunOnce') {
                Read-Category "$hive $view $group" {
                    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive,$view)
                    $path = 'Software\Microsoft\Windows\CurrentVersion\'+$group
                    $branch = $null
                    try {
                        $branch = $base.OpenSubKey($path)
                        if ($null -eq $branch) { return }
                        if ($group -eq 'Uninstall') {
                            foreach ($id in $branch.GetSubKeyNames()) {
                                $key = $branch.OpenSubKey($id)
                                if (!$key) { continue }
                                try {
                                    Add-Evidence ($key.GetValue('DisplayName','')) $id ($key.GetValue('InstallLocation','')) 'Registered' ($key.GetValue('Publisher',''))
                                } finally { $key.Close() }
                            }
                        } else {
                            foreach ($name in $branch.GetValueNames()) {
                                Add-Evidence $name $name $path 'Registered' ($branch.GetValue($name,''))
                            }
                        }
                    } finally {
                        if ($branch) { $branch.Close() }
                        $base.Close()
                    }
                }
            }
        }
    }
}
Read-Category 'Process' {
    Get-CimInstance -ClassName Win32_Process | ForEach-Object {
        Add-Evidence $_.Name $_.ProcessId $_.ExecutablePath 'Snapshot'
    }
}
foreach ($kind in 'Win32_Service','Win32_SystemDriver') {
    Read-Category $kind {
        Get-CimInstance -ClassName $kind | ForEach-Object {
            Add-Evidence $_.DisplayName $_.Name '' $_.State $_.PathName
        }
    }
}
Read-Category 'ScheduledTask' {
    Get-ScheduledTask | ForEach-Object {
        $executables = @($_.Actions | ForEach-Object {
            if ($_.PSObject.Properties['Execute']) { $_.Execute }
        })
        Add-Evidence $_.TaskName ($_.TaskPath+$_.TaskName) '' $_.State ($executables -join ' ')
    }
}
if ($Network) {
    Read-Category 'FirewallApplication' {
        Get-NetFirewallApplicationFilter -PolicyStore ActiveStore | ForEach-Object {
            Add-Evidence 'Program' $_.InstanceID $_.Program 'ActiveStore'
        }
    }
    foreach ($root in 'Cert:\LocalMachine\Root','Cert:\CurrentUser\Root') {
        Read-Category $root {
            Get-ChildItem -LiteralPath $root | ForEach-Object {
                Add-Evidence $_.Subject $_.Thumbprint $root 'Visible' $_.Issuer
            }
        }
    }
}
