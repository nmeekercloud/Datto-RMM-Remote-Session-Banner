. (Join-Path $PSScriptRoot 'Logging.ps1')
$agentDir = Get-DattoAgentDirectory
$webPath = if ($agentDir) { Join-Path $agentDir 'DataLog\webremote.log' } else { $null }
$splashPath = "${env:ProgramFiles(x86)}\CentraStage\log.txt"
$paths = @($webPath,$splashPath) | Where-Object { $_ }
$created = @{}; $offset = @{}; $pending = @{}; $web = @{}; $st = New-Object System.Collections.ArrayList
foreach($p in $paths){ $offset[$p]=0L; $pending[$p]=''; if(Test-Path $p){$item=Get-Item $p; $offset[$p]=$item.Length; $created[$p]=$item.CreationTimeUtc} else {Write-Warning "Missing log: $p"} }
function Read-NewLines($p){
 if(!$p -or !(Test-Path -LiteralPath $p)){return}
 if(!$offset.ContainsKey($p)){$offset[$p]=0L;$pending[$p]=''}
 $f=$null; $r=$null
 try {
 $f=[IO.File]::Open($p,'Open','Read','ReadWrite, Delete')
 $creation=(Get-Item -LiteralPath $p).CreationTimeUtc
 if($created.ContainsKey($p) -and $created[$p] -ne $creation){$offset[$p]=0L;$pending[$p]=''}
 $created[$p]=$creation
 if($f.Length -lt $offset[$p]){$offset[$p]=0L;$pending[$p]=''}
 $null=$f.Seek($offset[$p],'Begin'); $r=New-Object IO.StreamReader($f)
 $chunk=$r.ReadToEnd(); $offset[$p]=$f.Position
 $parts=($pending[$p]+$chunk) -split "`n"
 $pending[$p]=$parts[-1]
 for($i=0;$i -lt $parts.Count-1;$i++){ $parts[$i].TrimEnd("`r") }
 } catch {Write-Warning $_.Exception.Message} finally {if($r){$r.Dispose()} elseif($f){$f.Dispose()}}
}
function ShortName($name){$a=$name.Trim() -split '\s+'; if($a.Count -gt 1){return "$($a[0]) $($a[-1].Substring(0,1))."}; return $a[0]}
$ErrorActionPreference='Stop'
$root=Join-Path $env:ProgramData 'RemoteSessionMonitor'
$state=Join-Path $root 'state.json'
$udfSlot = [int](Get-ItemPropertyValue -Path 'HKLM:\SOFTWARE\RemoteSessionMonitor' -Name UdfSlot)
if ($udfSlot -lt 1 -or $udfSlot -gt 30) { throw 'Invalid UDF slot.' }
$udfName = 'Custom' + $udfSlot
$lastLoggingCheck=[datetime]::MinValue
# Beta only. Set to zero to disable time-based attribution.
$identityWindowSeconds = 120
$logNames = @{}
$choices = @{}
$seenMenus = @{}
$lastValue=$null
$lastUdfWrite=[datetime]::MinValue
$bootTime = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime

function Clear-ExpiredNames($now) {
    foreach ($key in @($seenMenus.Keys)) {
        if (($now - $seenMenus[$key]).TotalHours -gt 1) { $seenMenus.Remove($key) }
    }
    foreach ($key in @($choices.Keys)) {
        if (($now - $choices[$key].When).TotalSeconds -gt $identityWindowSeconds) {
            $choices.Remove($key)
        }
    }
    foreach ($key in @($logNames.Keys)) {
        if (($now - $logNames[$key].When).TotalHours -gt 1) { $logNames.Remove($key) }
    }
}

function Read-WebEvent($entry, [bool]$recovering = $false) {
    try {
        $parts = $entry -split '\|',6
        if ($parts.Count -ne 6) { return }
        $msg = $parts[4]
        $rtc = $msg -eq 'RTC connection state changed: streaming'
        $classic = $msg -eq 'Joined WebChannel'
        $end = $msg -in @('Received disconnect signal from browser','Connection ended successfully')
        $identity = $parts[2] -eq 'DEBUG' -and $parts[5] -match '"ConnectionRequest"\s*:\s*\{'
        if (!($identity -or $rtc -or $classic -or $end)) { return }
        if ($msg -match 'DataChannelMessage|^\s*Clipboard\b') { return }
        $j = $parts[5] | ConvertFrom-Json -ErrorAction Stop
        $guid = [guid]::Empty
        if (![guid]::TryParse([string]$j.sessionId,[ref]$guid) -or $guid -eq [guid]::Empty) { return }
        $id = $guid.ToString()
        $when = [datetimeoffset]::Parse($parts[1]).LocalDateTime
        if ($when -lt $bootTime) { return }
        if ($j.component -and $j.component -ne 'RemoteControl') { return }
        if ($end) {
            if ($web.ContainsKey($id) -and $when -lt $web[$id].Seen) { return }
            $web.Remove($id)
            $choices.Remove($id)
            $logNames.Remove($id)
            return
        }
        if ($identity) {
            $r = $j.ConnectionRequest
            if (!$r -or $j.component -ne 'RemoteControl') { return }
            # Datto can serialize the request ID as a tagged union.
            # Validate against the enclosing request event, not the later RTC stream.
            $inner = $r.SessionId
            if ($null -ne $inner) {
                if ($inner -is [pscustomobject]) {
                    if ($inner.Case -ne 'SessionId' -or $inner.Fields -isnot [array] -or
                        $inner.Fields.Count -ne 1) { return }
                    $inner = $inner.Fields[0]
                }
                $requestGuid = [guid]::Empty
                if ($inner -isnot [string] -or ![guid]::TryParse($inner,[ref]$requestGuid) -or
                    $requestGuid -ne $guid) { return }
            }
            $name = ([string]$r.Technician.FullName).Trim()
            if ($name.Length -gt 120 -or $name -match '[\x00-\x1f]|^Web Remote technician$') { $name = '' }
            $tool = $r.RemoteTool.Case
            if ($r.RemoteTool -and $tool -ne 'RemoteControl') { return }
            if ($name) {
                $logNames[$id] = @{Name=$name;When=$when}
                if ($web.ContainsKey($id)) {
                    $web[$id].Name = $name
                    $web[$id].Provisional = $false
                }
            }
            if ($recovering) { return }
            if ($tool -eq 'RemoteControl' -or $r.WindowsSessionId -or $web.ContainsKey($id)) {
                # A classic selection may have a different GUID from its menu request.
                $choices.Clear()
            } elseif ($identityWindowSeconds -gt 0 -and $j.protocol -eq 'DesktopDuplication' -and
                      ($j.isInitialConnection -eq $true -or $r.IsInitialConnection -eq $true)) {
                if (!$seenMenus.ContainsKey($id)) {
                    $seenMenus[$id] = $when
                    $choices[$id] = @{Name=$name;When=$when}
                } elseif ($choices.ContainsKey($id) -and $choices[$id].Name -ne $name) {
                    $choices[$id].Name = ''
                }
            }
            return
        }
        if ($rtc -and ($j.protocol -ne 'LibWebRTC' -or $j.component -ne 'RemoteControl')) { return }
        $processId = [int]$j.pid
        if ($processId -le 0) { return }
        if ($web.ContainsKey($id)) {
            if ($when -ge $web[$id].Seen) { $web[$id].Pid = $processId }
            return
        }
        Clear-ExpiredNames $when
        $session = @{Pid=$processId; Seen=$when; Name=$null; Provisional=$false; Protocol=$j.protocol}
        if ($logNames.ContainsKey($id)) {
            $session.Name = $logNames[$id].Name
        } elseif ($rtc -and !$recovering -and $identityWindowSeconds -gt 0 -and $choices.Count -eq 1) {
            $candidate = @($choices.Values)[0]
            $age = ($when - $candidate.When).TotalSeconds
            if ($candidate.Name -and $age -ge 0 -and $age -le $identityWindowSeconds) {
                $session.Name = $candidate.Name
                $session.Provisional = $true
            }
        }
        # Never assign leftover ambiguous requests to another stream.
        $choices.Clear()
        $web[$id] = $session
    } catch { Write-Warning 'Skipped malformed Web Remote log record.' }
}

function Recover-WebSessions {
    $seenMenus.Clear()
    $choices.Clear()
    if (!$webPath -or !(Test-Path -LiteralPath $webPath)) { return }
    $activeProcesses = @{}
    Get-CimInstance Win32_Process -Filter "Name='RMM.WebRemote.exe'" | ForEach-Object {
        if ($_.CommandLine -match '\s--(?:web-remote|video)(?:\s|$)') {
            $activeProcesses[[int]$_.ProcessId] = $_.CreationDate
        }
    }
    if (!$activeProcesses.Count) { return }
    foreach ($entry in (Get-Content -LiteralPath $webPath -Tail 10000 -Encoding UTF8)) {
        Read-WebEvent $entry $true
    }
    foreach ($key in @($web.Keys)) {
        $procId = $web[$key].Pid
        if (!$activeProcesses.ContainsKey($procId) -or $web[$key].Seen -lt $activeProcesses[$procId]) {
            $web.Remove($key)
        }
    }
    Clear-ExpiredNames (Get-Date)
}
Recover-WebSessions

# Restore names only for recovered, independently validated session IDs and processes.
try {
    $saved = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json
    if ($saved.IdentitySource -eq 'WebRemoteLog' -and $saved.Boot -eq $bootTime.ToUniversalTime().ToString('o')) {
        foreach ($record in @($saved.WebSessions)) {
            if ($record -and $web.ContainsKey($record.Id) -and $record.Name -and !$record.Provisional) {
                $session = $web[$record.Id]
                if ([int]$record.Pid -eq [int]$session.Pid -and $record.Seen -eq $session.Seen.ToUniversalTime().ToString('o')) {
                    $session.Name = $record.Name
                }
            }
        }
    }
} catch { }

while($true){
 try {
 if (((Get-Date)-$lastLoggingCheck).TotalSeconds -ge 60) {
    $lastLoggingCheck=Get-Date
    $resolved = Get-DattoAgentDirectory
    if ($resolved) {
        $newPath = Join-Path $resolved 'DataLog\webremote.log'
        if ($newPath -ne $webPath) {
            if ($webPath) { $offset.Remove($webPath); $pending.Remove($webPath); $created.Remove($webPath) }
            $webPath = $newPath
            $web.Clear(); $logNames.Clear()
            $offset[$webPath]=0L; $pending[$webPath]=''
            if (Test-Path -LiteralPath $webPath) {
                $item=Get-Item -LiteralPath $webPath
                $offset[$webPath]=$item.Length; $created[$webPath]=$item.CreationTimeUtc
                Recover-WebSessions
            }
        }
    }
    try { Set-WebRemoteIdentityLogging | Out-Null } catch {
        try { Add-Content -LiteralPath (Join-Path $root 'monitor-error.log') -Value "$(Get-Date -Format o) Logging: $($_.Exception.Message)" } catch {}
    }
 }
 foreach($line in (Read-NewLines $webPath)){
    Read-WebEvent $line
 }
 Clear-ExpiredNames (Get-Date)
 foreach($line in (Read-NewLines $splashPath)){
 if($line -match 'Setting up Splashtop session with connecting text: ([^|]+)'){
 $name=$Matches[1].Trim(); $null=$st.Add(@{Name=$name; Short=(ShortName $name)})
 } elseif($line -match 'Remote session to send to CS - User=([^,]+), Type=splashtop'){
 $user=($Matches[1] -split '@')[0].ToLower(); $match=-1
 for($i=0;$i -lt $st.Count;$i++){ $a=$st[$i].Name -split '\s+'; if($a.Count -gt 1){$keys=@(($a[0].Substring(0,1)+$a[-1]).ToLower(),($a[0]+'.'+$a[-1]).ToLower()); if($user -in $keys){$match=$i;break}} }
 if($match -ge 0){$st.RemoveAt($match)}else{Write-Warning "Unmatched Splashtop disconnect: $user"}
 }}
 foreach($id in @($web.Keys)){if(((Get-Date)-$web[$id].Seen).TotalSeconds -gt 5 -and ((Get-Process -Id $web[$id].Pid -ErrorAction SilentlyContinue).ProcessName -ne 'RMM.WebRemote')){$web.Remove($id)}}
 $items=@($st | ForEach-Object {$_.Short} | Select-Object -Unique)
 $items+=@($web.Values | Where-Object {$_.Name} | ForEach-Object {ShortName $_.Name})
 $items=@($items | Select-Object -Unique)
 $unknown=@($web.Values | Where-Object {!$_.Name}).Count
 if($unknown -eq 1){$items+='Web Remote technician'}elseif($unknown -gt 1){$items+="$unknown Web Remote technicians"}

 $value=if($items.Count){$items -join ', '}elseif($web.Count){'Web Remote technician (identifying)'}else{'No Active Sessions'}
 $message=if($items.Count){($items -join ', ')+$(if($items.Count -eq 1 -and $unknown -le 1){' is connected'}else{' are connected'})}else{''}
 # Datto consumes and deletes the configured Custom value after upload. Republish periodically,
 # including unchanged values, to recover from missed or stale platform updates.
 if($value -ne $lastValue -or ((Get-Date)-$lastUdfWrite).TotalSeconds -ge 15){
  $base=$null; $key=$null
  try {
   $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,[Microsoft.Win32.RegistryView]::Registry64)
   $key=$base.OpenSubKey('SOFTWARE\CentraStage',$true)
   if(!$key){throw 'CentraStage registry key missing'}
   $key.SetValue($udfName,$value,[Microsoft.Win32.RegistryValueKind]::String)
     } catch {
   try { Add-Content -LiteralPath (Join-Path $root 'monitor-error.log') -Value "$(Get-Date -Format o) UDF ${udfSlot}: $($_.Exception.Message)" -ErrorAction Stop } catch {}
  } finally {
   if($key){$key.Dispose()}
   if($base){$base.Dispose()}
   $lastUdfWrite=Get-Date
   $lastValue=$value
  }
 }
 $records=@(foreach($id in $web.Keys){ $session=$web[$id]; @{Id=$id; Pid=$session.Pid; Seen=$session.Seen.ToUniversalTime().ToString('o'); Name=$session.Name; Provisional=$session.Provisional; Protocol=$session.Protocol} })
 $json=@{IdentitySource='WebRemoteLog';Boot=$bootTime.ToUniversalTime().ToString('o'); WebSessions=$records; Message=$message; Active=([bool]($web.Count -or $st.Count)); Updated=[datetime]::UtcNow.ToString('o')} | ConvertTo-Json -Depth 5 -Compress
 $tmp=Join-Path $root ('state.'+$PID+'.tmp'); [IO.File]::WriteAllText($tmp,$json)
 if(Test-Path $state){[IO.File]::Replace($tmp,$state,($state + '.bak'))}else{[IO.File]::Move($tmp,$state)}
 }catch{ $log=Join-Path $root 'monitor-error.log'; if((Test-Path $log) -and (Get-Item $log).Length -gt 262144){Remove-Item $log -Force}; Add-Content $log "$(Get-Date -Format o) $_" }
 Start-Sleep -Milliseconds 750
}



