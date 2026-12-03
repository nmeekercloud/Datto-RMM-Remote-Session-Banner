$ErrorActionPreference='Stop'
if(-not [Environment]::Is64BitProcess){throw '64-bit Windows PowerShell required.'}
$install=Join-Path $env:ProgramFiles 'Remote Session Monitor'
$data=Join-Path $env:ProgramData 'RemoteSessionMonitor'
$udfSlot = Get-ItemPropertyValue -Path 'HKLM:\SOFTWARE\RemoteSessionMonitor' -Name UdfSlot -ErrorAction SilentlyContinue
foreach($name in @('RemoteSessionMonitor','RemoteSessionBanner')){
    if(Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue){
        Stop-ScheduledTask -TaskName $name
        Unregister-ScheduledTask -TaskName $name -Confirm:$false
    }
}
Get-CimInstance Win32_Process | Where-Object {
    $_.Name -in @('powershell.exe','wscript.exe') -and $_.CommandLine -and
    ($_.CommandLine.Contains((Join-Path $install 'Banner.ps1')) -or $_.CommandLine.Contains((Join-Path $install 'Monitor.ps1')) -or $_.CommandLine.Contains((Join-Path $install 'LaunchBanner.vbs')))
} | ForEach-Object {Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue}
. (Join-Path $PSScriptRoot 'Logging.ps1')
Set-WebRemoteIdentityLogging -Remove
foreach($path in @($install,$data)){
    if(Test-Path -LiteralPath $path){
        if((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Unexpected reparse point: $path"}
        Remove-Item -LiteralPath $path -Recurse -Force
    }
}
if($null -ne $udfSlot -and [int]$udfSlot -ge 1 -and [int]$udfSlot -le 30 -and (Test-Path 'HKLM:\SOFTWARE\CentraStage')){
    Set-ItemProperty -Path 'HKLM:\SOFTWARE\CentraStage' -Name ('Custom' + $udfSlot) -Value 'Not Installed' -Type String
}
foreach ($key in @('HKLM:\SOFTWARE\RemoteSessionMonitor','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\RemoteSessionMonitor')) {
    if (Test-Path $key) { Remove-Item -LiteralPath $key -Recurse -Force }
}
Write-Output 'Remote Session Banner removed.' 
