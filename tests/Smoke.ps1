#requires -Version 5.1
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptsDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'skills\windows-cleanup-audit\scripts'
$measure = Join-Path $scriptsDir 'Measure-CleanupCandidate.ps1'
$inspect = Join-Path $scriptsDir 'Get-PathAudit.ps1'
$find = Join-Path $scriptsDir 'Find-ResidueEvidence.ps1'
function Assert-Case([bool]$Check,[string]$Case) {
    if (!$Check) { throw "FAILED $Case" }
    Write-Output "PASS $Case"
}
$tempDir = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).ProviderPath.TrimEnd('\')
$testDir = [IO.Path]::Combine($tempDir,('cleanup-fixture-'+[guid]::NewGuid().ToString('N')))
if (Test-Path -LiteralPath $testDir) { throw 'Fixture already exists.' }
$nested = [IO.Path]::Combine($testDir,'nested [test]')
$one = [IO.Path]::Combine($nested,'one.bin')
$two = [IO.Path]::Combine($testDir,'two.bin')
[void][IO.Directory]::CreateDirectory($testDir)
try {
    [void][IO.Directory]::CreateDirectory($nested)
    [IO.File]::WriteAllBytes($one,[byte[]](4,8,7))
    [IO.File]::WriteAllBytes($two,[byte[]](5,9))
    $rows = @(& $measure -LiteralPath @($nested,$testDir,$testDir) -WarningAction SilentlyContinue)
    Assert-Case ($rows.Count -eq 1 -and $rows[0].LogicalBytes -eq 5 -and $rows[0].Files -eq 2 -and !$rows[0].Partial) 'overlap and literal brackets'
    $limited = & $measure -LiteralPath $testDir -MaxEntries 1
    Assert-Case ($limited.Partial -and $limited.LimitReached) 'bounded scan reports partial results'
    $r = & $measure -LiteralPath $one
    Assert-Case ($r.LogicalBytes -eq 3 -and $r.Files -eq 1) 'single file'
    $refused = 0
    foreach ($bad in @([IO.Path]::GetPathRoot($testDir),'.\unknown','\\invalid.example\share',($testDir+'\..\elsewhere'),($one+':unexpected'))) {
        try { & $measure -LiteralPath $bad | Out-Null } catch { $refused++ }
    }
    Assert-Case ($refused -eq 5) 'reject broad or nonlocal targets'
    $sample = @($testDir,$nested,($testDir+'\'),($testDir+'\missing'),'%EXAMPLE_UNUSED_VAR_70005%\some','\\invalid.example\share','') -join ';'
    $entries = @(& $inspect -SamplePath $sample)
    Assert-Case ($entries.Count -eq 7 -and $entries[0].State -eq 'Directory' -and $entries[2].DuplicateOf -eq 1 -and $entries[3].State -eq 'Missing') 'duplicate and missing entries'
    Assert-Case ($entries[4].State -eq 'Unresolved' -and $entries[5].State -eq 'NotChecked' -and $entries[6].State -eq 'Empty') 'uncertain and trailing entries'
    Assert-Case (($entries.Raw -join ';') -ceq $sample) 'preserve raw order'
    # Scope test doubles to this block. No inventory of the host is needed.
    & {
        function Get-CimInstance {
            param($ClassName)
            if ($ClassName -eq 'Win32_Process') {
                [pscustomobject]@{Name='Sample[Box]'; ProcessId=10; ExecutablePath=$null}
                [pscustomobject]@{Name='SampleB'; ProcessId=11; ExecutablePath=$null}
            } elseif ($ClassName -eq 'Win32_Service') {
                [pscustomobject]@{Name='example';DisplayName='Demo';PathName='Sample[Box] /private=never-print';State='Stopped'}
            } else { throw 'simulated access denied' }
        }
        function Get-ScheduledTask {
            [pscustomobject]@{TaskName='Demo';TaskPath='\';State='Ready';Actions=@([pscustomobject]@{Execute='Sample[Box]'})}
        }
        function Get-NetFirewallApplicationFilter { throw 'Unexpected network inspection' }
        $inventory = @(& $find -Product 'Sample[Box]' -SkipRegistry)
        $hits = @($inventory | Where-Object Kind -ne 'Coverage')
        $failures = @($inventory | Where-Object State -eq 'Incomplete')
        Assert-Case ($hits.Count -eq 3 -and ($hits.Kind -contains 'ScheduledTask')) 'literal identity and opt-in network'
        Assert-Case ($failures.Count -eq 1 -and $failures[0].Name -eq 'Win32_SystemDriver') 'unavailable provider is not a clean bill of health'
        Assert-Case (($inventory | ConvertTo-Json -Compress) -notmatch 'never-print') 'no command arguments in output'
    }
    Assert-Case (([IO.File]::ReadAllBytes($one) -join ',') -eq '4,8,7' -and ([IO.File]::ReadAllBytes($two) -join ',') -eq '5,9') 'fixtures unchanged'
} finally {
    # Only remove the two generated files and their empty test directories.
    $resolved = (Resolve-Path -LiteralPath $testDir).ProviderPath
    if ($resolved -ine $testDir -or [IO.Path]::GetDirectoryName($resolved) -ine $tempDir -or
        [IO.Path]::GetFileName($resolved) -notmatch '^cleanup-fixture-[0-9a-f]{32}$') { throw 'Unexpected test directory.' }
    foreach ($dir in @($testDir,$nested)) {
        if ([IO.Directory]::Exists($dir) -and ([IO.File]::GetAttributes($dir) -band 1024)) { throw 'Unexpected link.' }
    }
    foreach ($file in @($one,$two)) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force } }
    if ([IO.Directory]::Exists($nested)) { [IO.Directory]::Delete($nested,$false) }
    [IO.Directory]::Delete($testDir,$false)
}
