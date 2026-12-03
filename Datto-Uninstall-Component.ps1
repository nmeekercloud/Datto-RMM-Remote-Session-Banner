$ErrorActionPreference = 'Stop'
$script = Join-Path (Get-Location).Path 'Uninstall.ps1'
if (!(Test-Path -LiteralPath $script)) { throw 'Missing component attachment: Uninstall.ps1' }
$exe = if ([Environment]::Is64BitProcess) { "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" } else { "$env:SystemRoot\Sysnative\WindowsPowerShell\v1.0\powershell.exe" }
& $exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script
exit $LASTEXITCODE
