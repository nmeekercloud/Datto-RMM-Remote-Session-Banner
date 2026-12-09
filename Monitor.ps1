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
# Direct identity evidence is keyed strictly to the Datto session GUID.
$logNames=@{}
function Read-LogIdentity($entry) {
    if ($entry -notmatch 'Technician\s*=') { return }
    try {
        $parts=$entry -split '\|',6
        $j=$parts[5] | ConvertFrom-Json -ErrorAction Stop
        $id=[string]$j.sessionId
        $guid=[guid]::Empty
        if ($j.component -ne 'RemoteControl' -or ![guid]::TryParse($id,[ref]$guid)) { return }
        $when=[datetimeoffset]::Parse($parts[1]).LocalDateTime
        if ($when -lt $bootTime) { return }
        $raw=[string]$j.rawMessage
        if (!$raw) { $raw=$parts[4] }
        if ($raw -notmatch 'Technician\s*=\s*\{[^}]*\bFullName\s*=\s*Some\s+"([^"\r\n]{1,120})"') { return }
        $name=$Matches[1].Trim()
        if (!$name -or $name -match '^Web Remote technician$') { return }
        if (!$logNames.ContainsKey($id) -or $when -ge $logNames[$id].When) {
            $logNames[$id]=@{Name=$name;When=$when}
        }
    } catch { Write-Warning "Unable to parse Web Remote identity event." }
}
function Apply-LogNames {
    foreach ($id in @($web.Keys)) {
        if ($logNames.ContainsKey($id)) {
            $web[$id].Name=$logNames[$id].Name
            $web[$id].Provisional=$false
        }
    }
    # Bound unmatched evidence; active session identities remain in session state.
    foreach ($id in @($logNames.Keys)) {
        if (!$web.ContainsKey($id) -and $logNames[$id].When -lt (Get-Date).AddHours(-1)) { $logNames.Remove($id) }
    }
}
$lastValue=$null
$lastUdfWrite=[datetime]::MinValue
# Recover existing Web Remote sessions at startup
$bootTime = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime

function Recover-WebSessions {
$activeProcesses = @{}

Get-CimInstance Win32_Process -Filter "Name='RMM.WebRemote.exe'" |
    Where-Object {
        $_.CommandLine -match '\s--web-remote\s'
    } |
    ForEach-Object {
        $activeProcesses[[int]$_.ProcessId] = $_
    }

if ($activeProcesses.Count -gt 0 -and $webPath -and (Test-Path -LiteralPath $webPath)) {
    foreach ($entry in (Get-Content -LiteralPath $webPath -Tail 10000)) {
        Read-LogIdentity $entry
        if ($entry -notmatch 'Joined WebChannel|Connection ended successfully|Received disconnect signal from browser') {
            continue
        }

        try {
            $parts = $entry -split '\|',6
            $eventTime = [datetimeoffset]::Parse($parts[1]).LocalDateTime

            if ($eventTime -lt $bootTime) {
                continue
            }

            $j = $parts[5] | ConvertFrom-Json
            $id = $j.sessionId

            if (!$id) {
                continue
            }

            if ($parts[4] -eq 'Joined WebChannel') {
                $processId = [int]$j.pid

                if ($activeProcesses.ContainsKey($processId)) {
                    $process = $activeProcesses[$processId]

                    if ($eventTime -ge $process.CreationDate) {
                        $web[$id] = @{
                            Pid = $processId
                            Seen = $eventTime
                            Name = $null
                            Provisional = $false
                        }
                    }
                }
            }
            else {
                $web.Remove($id)
            }
        }
        catch {
            continue
        }
    }
}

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
    Read-LogIdentity $line
    if($line -match 'Joined WebChannel|Connection ended successfully|Received disconnect signal from browser'){
        try {
            $parts = $line -split '\|',6
            $j = $parts[5] | ConvertFrom-Json -ErrorAction Stop
            $id = $j.sessionId

            if(!$id){continue}

            $eventTime = [datetimeoffset]::Parse($parts[1]).LocalDateTime

            if($line -match 'Received disconnect signal from browser'){
                $web.Remove($id)
                $logNames.Remove($id)
            }
            elseif($line -match 'Connection ended successfully'){
                $web.Remove($id)
            }
            elseif($line -match 'Joined WebChannel'){
                if($web.ContainsKey($id)){
                    $web[$id].Pid = $j.pid
                    continue
                }

                $web[$id] = @{
                    Pid = $j.pid
                    Seen = $eventTime
                    Name = $null
                    Provisional = $false
                }

            }

        }
        catch {
            Write-Warning $_.Exception.Message
        }
    }
}
 foreach($line in (Read-NewLines $splashPath)){
 if($line -match 'Setting up Splashtop session with connecting text: ([^|]+)'){
 $name=$Matches[1].Trim(); $null=$st.Add(@{Name=$name; Short=(ShortName $name)})
 } elseif($line -match 'Remote session to send to CS - User=([^,]+), Type=splashtop'){
 $user=($Matches[1] -split '@')[0].ToLower(); $match=-1
 for($i=0;$i -lt $st.Count;$i++){ $a=$st[$i].Name -split '\s+'; if($a.Count -gt 1){$keys=@(($a[0].Substring(0,1)+$a[-1]).ToLower(),($a[0]+'.'+$a[-1]).ToLower()); if($user -in $keys){$match=$i;break}} }
 if($match -ge 0){$st.RemoveAt($match)}else{Write-Warning "Unmatched Splashtop disconnect: $user"}
 }}
 foreach($id in @($web.Keys)){if(((Get-Date)-$web[$id].Seen).TotalSeconds -gt 5 -and !(Get-Process -Id $web[$id].Pid -ErrorAction SilentlyContinue)){$web.Remove($id)}}
 Apply-LogNames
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
 $records=@(foreach($id in $web.Keys){ $session=$web[$id]; @{Id=$id; Pid=$session.Pid; Seen=$session.Seen.ToUniversalTime().ToString('o'); Name=$session.Name; Provisional=$session.Provisional} })
 $json=@{IdentitySource='WebRemoteLog';Boot=$bootTime.ToUniversalTime().ToString('o'); WebSessions=$records; Message=$message; Active=([bool]($web.Count -or $st.Count)); Updated=[datetime]::UtcNow.ToString('o')} | ConvertTo-Json -Depth 5 -Compress
 $tmp=Join-Path $root ('state.'+$PID+'.tmp'); [IO.File]::WriteAllText($tmp,$json)
 if(Test-Path $state){[IO.File]::Replace($tmp,$state,($state + '.bak'))}else{[IO.File]::Move($tmp,$state)}
 }catch{ $log=Join-Path $root 'monitor-error.log'; if((Test-Path $log) -and (Get-Item $log).Length -gt 262144){Remove-Item $log -Force}; Add-Content $log "$(Get-Date -Format o) $_" }
 Start-Sleep -Milliseconds 750
}



