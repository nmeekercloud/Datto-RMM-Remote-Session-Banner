$ErrorActionPreference = 'Stop'
$script = Join-Path (Get-Location).Path 'Install.ps1'
if (!(Test-Path -LiteralPath $script)) { throw 'Missing component attachment: Install.ps1' }
$exe = if ([Environment]::Is64BitProcess) { "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" } else { "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe" }
$slot = 21
if ($env:usrUdfSlot) {
    if ($env:usrUdfSlot -notmatch '^[0-9]+$') { throw 'usrUdfSlot must be a number from 1 to 30.' }
    $slot = [int]$env:usrUdfSlot
}
if ($slot -lt 1 -or $slot -gt 30) { throw 'usrUdfSlot must be from 1 to 30.' }
& $exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script -UdfSlot $slot
exit $LASTEXITCODE
