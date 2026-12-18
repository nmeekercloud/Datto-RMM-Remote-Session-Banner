param([ValidateRange(1,30)][int]$UdfSlot = 21)
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitProcess) { throw 'Run this installer using 64-bit Windows PowerShell.' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator or SYSTEM required.' }
$install = Join-Path $env:ProgramFiles 'Remote Session Monitor'
$data = Join-Path $env:ProgramData 'RemoteSessionMonitor'
$names = @('RemoteSessionMonitor','RemoteSessionBanner')
$files = @('Monitor.ps1','Banner.ps1','LaunchBanner.vbs','Logging.ps1')
foreach ($file in $files) {
    $source = Join-Path $PSScriptRoot $file
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing payload: $file" }
    if ($file.EndsWith('.ps1')) {
        $t=$null; $e=$null
        $null=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$t,[ref]$e)
        if ($e.Count) { throw "Invalid PowerShell payload: $file" }
    }
}
if (!(Test-Path 'HKLM:\SOFTWARE\CentraStage')) { throw 'Datto RMM registry key missing.' }
# Increment for every payload release.
$ComponentVersion = [version]'1.0.7'
$versionKey = 'HKLM:\SOFTWARE\RemoteSessionMonitor'
$appKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RemoteSessionMonitor'
$existingSlot = Get-ItemPropertyValue -Path $versionKey -Name UdfSlot -ErrorAction SilentlyContinue
if ($null -ne $existingSlot -and [int]$existingSlot -ne $UdfSlot) { throw 'Uninstall the existing public version before changing its UDF slot.' }
$installedVersion = $null
try { $installedVersion = [version](Get-ItemPropertyValue -Path $versionKey -Name InstalledVersion -ErrorAction Stop) } catch {}
if ($installedVersion -and $installedVersion -gt $ComponentVersion) {
    Write-Output "Skipping downgrade: installed $installedVersion, target $ComponentVersion."
    exit 0
}
$healthy = $true
foreach ($file in ($files + @('Uninstall.ps1'))) {
    $dest = Join-Path $install $file
    $source = Join-Path $PSScriptRoot $file
    if (!(Test-Path -LiteralPath $dest -PathType Leaf) -or !(Test-Path -LiteralPath $source -PathType Leaf)) { $healthy = $false; continue }
    if ((Get-FileHash -LiteralPath $dest).Hash -ne (Get-FileHash -LiteralPath $source).Hash) { $healthy = $false }
}
foreach ($name in $names) {
    $task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
    if (!$task -or $task.State -eq 'Disabled' -or ($name -eq $names[0] -and $task.State -ne 'Running')) { $healthy = $false }
}
$liveState = $null
try {
    $liveState = Get-Content -LiteralPath (Join-Path $data 'state.json') -Raw -ErrorAction Stop | ConvertFrom-Json
    if ([math]::Abs(([datetime]::UtcNow - ([datetime]$liveState.Updated).ToUniversalTime()).TotalSeconds) -gt 30) { $liveState = $null; $healthy = $false }
} catch { $healthy = $false }
if ((Get-ItemPropertyValue -Path $appKey -Name DisplayVersion -ErrorAction SilentlyContinue) -ne $ComponentVersion.ToString()) { $healthy = $false }
if ($installedVersion -eq $ComponentVersion -and $healthy) {
    . (Join-Path $install 'Logging.ps1')
    Set-WebRemoteIdentityLogging -AllowUnavailable
    Write-Output "Already current and healthy: $ComponentVersion."
    exit 0
}
# Avoid interrupting known sessions. A stale/missing state is not proof of inactivity.
$remoteProcesses = @(Get-CimInstance Win32_Process -Filter "Name='RMM.WebRemote.exe'" | Where-Object { $_.CommandLine -match '\s--(?:web-remote|video)(?:\s|$)' })
if (($liveState -and $liveState.Active) -or $remoteProcesses.Count) {
    Write-Output 'Deployment deferred: active remote session detected. Retry on next scheduled run.'
    exit 0
}
if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Uninstall.ps1') -PathType Leaf)) { throw 'Missing payload: Uninstall.ps1' }
function Protect-Directory([string]$Path) {
    $null=New-Item -ItemType Directory -Path $Path -Force
    $item=Get-Item -LiteralPath $Path -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point not supported: $Path" }
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-32-544')
    foreach ($entry in @(@('S-1-5-18','FullControl'),@('S-1-5-32-544','FullControl'),@('S-1-5-32-545','ReadAndExecute'))) {
        $rule=New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.SecurityIdentifier]$entry[0],$entry[1],'ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
    foreach($child in Get-ChildItem -LiteralPath $Path -Force) {
        if($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected reparse point: $($child.FullName)" }
    }
}
# Parent directory is created by New-Item; unrelated ACLs are not changed.
Protect-Directory $install
Protect-Directory $data
foreach($name in $names) {
    if(Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $name }
}
Start-Sleep -Seconds 2
# Stop only orphaned processes running these exact installed scripts.
Get-CimInstance Win32_Process | Where-Object {
    $_.Name -in @('powershell.exe','wscript.exe') -and $_.CommandLine -and
    ($_.CommandLine.Contains((Join-Path $install 'Banner.ps1')) -or $_.CommandLine.Contains((Join-Path $install 'Monitor.ps1')) -or $_.CommandLine.Contains((Join-Path $install 'LaunchBanner.vbs')))
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
foreach($file in ($files + @('Uninstall.ps1'))) {
    $dest=Join-Path $install $file
    if(Test-Path -LiteralPath $dest){Remove-Item -LiteralPath $dest -Force}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $dest
    # Reset any copied explicit ACLs to inherit the protected directory permissions.
    $null = & icacls.exe $dest /reset
    if($LASTEXITCODE -ne 0){throw "ACL reset failed: $dest"}
}
. (Join-Path $install 'Logging.ps1')
Set-WebRemoteIdentityLogging -AllowUnavailable
$ps=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$monitorAction=New-ScheduledTaskAction -Execute $ps -Argument ('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+(Join-Path $install 'Monitor.ps1')+'"')
$bannerAction=New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\wscript.exe') -Argument ('"'+(Join-Path $install 'LaunchBanner.vbs')+'"')
$monitorSettings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$bannerSettings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances Parallel -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $names[0] -Action $monitorAction -Trigger (New-ScheduledTaskTrigger -AtStartup) -Principal (New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest) -Settings $monitorSettings -Force | Out-Null
Register-ScheduledTask -TaskName $names[1] -Action $bannerAction -Trigger (New-ScheduledTaskTrigger -AtLogOn) -Principal (New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited) -Settings $bannerSettings -Force | Out-Null
$null = New-Item -Path $versionKey -Force
$null = New-ItemProperty -Path $versionKey -Name UdfSlot -Value $UdfSlot -PropertyType DWord -Force
# Submit one start request. A queued task is already scheduled to run.
$startRequestedUtc = [datetime]::UtcNow
$timer = [Diagnostics.Stopwatch]::StartNew()
Start-ScheduledTask -TaskName $names[0]
try { Start-ScheduledTask -TaskName $names[1] } catch { Write-Warning 'Banner immediate start unavailable; it will start at next interactive logon.' }
$timeoutSeconds = 1200
$pollSeconds = 5
$nextProgress = 0
$runningPid = $null
$runningSince = 0
$firstHeartbeat = $null
$readySince = $null
$readyRetried = $false
$verified = $false
$lastDetail = 'Start requested'
$monitorPath = Join-Path $install 'Monitor.ps1'
$statePath = Join-Path $data 'state.json'
Write-Output 'Monitor start requested. Waiting up to 20 minutes for runtime verification.'
while ($timer.Elapsed.TotalSeconds -lt $timeoutSeconds) {
    $elapsed = $timer.Elapsed.TotalSeconds
    $task = Get-ScheduledTask -TaskName $names[0] -ErrorAction SilentlyContinue
    if (!$task) { throw 'Monitor verification failed: scheduled task is missing.' }
    $taskState = [string]$task.State
    if ($taskState -eq 'Disabled') { throw 'Monitor verification failed: scheduled task is disabled.' }
    $info = Get-ScheduledTaskInfo -TaskName $names[0]
    $lastDetail = "State=$taskState; LastTaskResult=$($info.LastTaskResult); LastRunTime=$($info.LastRunTime)"
    if ($taskState -eq 'Running') {
        $readySince = $null
        $processes = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' AND SessionId=0" | Where-Object {
            $_.CommandLine -and $_.CommandLine.IndexOf(('"' + $monitorPath + '"'), [StringComparison]::OrdinalIgnoreCase) -ge 0
        })
        $proc = $processes | Where-Object { $_.CreationDate.ToUniversalTime() -ge $startRequestedUtc.AddSeconds(-2) } | Select-Object -First 1
        if ($proc) {
            if ($runningPid -ne $proc.ProcessId) {
                $runningPid = $proc.ProcessId
                $runningSince = $elapsed
                $firstHeartbeat = $null
            }
            try {
                $state = Get-Content -LiteralPath $statePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                $updated = ([datetime]$state.Updated).ToUniversalTime()
                $age = ([datetime]::UtcNow - $updated).TotalSeconds
                if ($updated -ge $startRequestedUtc -and $updated -ge $proc.CreationDate.ToUniversalTime().AddSeconds(-2) -and $age -ge -2 -and $age -le 30) {
                    if ($null -eq $firstHeartbeat) { $firstHeartbeat = $updated }
                    elseif ($updated -gt $firstHeartbeat -and ($elapsed - $runningSince) -ge 5) {
                        $verified = $true
                        Write-Output "Monitor process $runningPid verified; state heartbeat advancing."
                        break
                    }
                }
            } catch { $lastDetail += '; state not yet readable' }
        } else {
            $runningPid = $null
            $firstHeartbeat = $null
            $lastDetail += '; new monitor process not yet detected'
        }
    } else {
        $runningPid = $null
        $firstHeartbeat = $null
        if ($taskState -eq 'Ready') {
            if ($null -eq $readySince) { $readySince = $elapsed }
            # Allow the configured three one-minute automatic restart attempts.
            # Only submit one additional manual request if no new execution occurred.
            if (!$readyRetried -and ($elapsed - $readySince) -ge 15 -and $info.LastRunTime.ToUniversalTime() -lt $startRequestedUtc.AddSeconds(-2)) {
                $readyRetried = $true
                Write-Output 'Monitor is Ready without a new run. Submitting one additional start request.'
                Start-ScheduledTask -TaskName $names[0]
                $readySince = $elapsed
            } elseif (($elapsed - $readySince) -ge 240 -and $info.LastRunTime.ToUniversalTime() -ge $startRequestedUtc.AddSeconds(-2)) {
                throw "Monitor stopped and did not recover during the restart grace period. $lastDetail"
            }
        } else { $readySince = $null }
    }
    if ($elapsed -ge $nextProgress) {
        Write-Output ("Monitor verification: elapsed {0}s; {1}" -f [int]$elapsed, $lastDetail)
        $nextProgress = $elapsed + 60
    }
    Start-Sleep -Seconds $pollSeconds
}
Get-ScheduledTask -TaskName $names | Format-Table TaskName,State | Out-String | Write-Output
if (!$verified) {
    $errorLog = Join-Path $data 'monitor-error.log'
    if (Test-Path -LiteralPath $errorLog) { Get-Content -LiteralPath $errorLog -Tail 5 -ErrorAction SilentlyContinue | Write-Output }
    throw "Monitor startup verification timed out after 20 minutes. $lastDetail. Installation files and tasks configured; runtime not verified. Any queued start request remains active."
}
# Commit version only after the monitor passes startup verification.
$null = New-Item -Path $appKey -Force
$properties = @{
    DisplayName = 'Remote Session Monitor'
    DisplayVersion = $ComponentVersion.ToString()
    InstallLocation = $install
    UninstallString = ('"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $install 'Uninstall.ps1') + '"')
}
foreach ($entry in $properties.GetEnumerator()) { $null = New-ItemProperty -Path $appKey -Name $entry.Key -Value $entry.Value -PropertyType String -Force }
$null = New-ItemProperty -Path $appKey -Name NoModify -Value 1 -PropertyType DWord -Force
$null = New-ItemProperty -Path $appKey -Name NoRepair -Value 1 -PropertyType DWord -Force
$null = New-Item -Path $versionKey -Force
$null = New-ItemProperty -Path $versionKey -Name InstalledVersion -Value $ComponentVersion.ToString() -PropertyType String -Force
Write-Output "Remote Session Banner $ComponentVersion installed. Verify interactive banner on endpoint."
