# Own only the exact tested rule; preserve all vendor and unrelated settings.
$script:IdentityRule = @'
<!-- Remote Session Monitor Identity Logging -->
        <logger name="log" minlevel="debug" maxlevel="debug" writeTo="log">
            <filters defaultAction="Ignore">
                <when condition="contains('${message}','FullName') and contains('${message}','Technician')" action="Log" />
            </filters>
        </logger>
'@
function Set-WebRemoteIdentityLogging {
    param([switch]$Remove)
    $base = Join-Path $env:ProgramData 'CentraStage\AEMAgent\RMM.WebRemote'
    if (!(Test-Path -LiteralPath $base)) {
        if ($Remove) { return }
        throw 'Web Remote directory missing.'
    }
    $configs = @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction Stop | Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected Web Remote directory reparse point.' }
        $p = Join-Path $_.FullName 'nlog.config'
        if (Test-Path -LiteralPath $p -PathType Leaf) { Get-Item -LiteralPath $p -Force }
    })
    if (!$configs.Count -and !$Remove) { throw 'No Web Remote logging configurations found.' }
    # Allow CRLF/LF and indentation differences in the known pilot rule.
    # Match the exact rule after whitespace normalization, including its ownership marker.
    $pattern = '(?m)^[ \t]*' + (($script:IdentityRule.Trim() -split '\r?\n' | ForEach-Object { [regex]::Escape($_.Trim()) }) -join '\s*') + '[ \t]*(?:\r?\n|$)'
    $anchor = '<logger name="log" minlevel="info" writeTo="log,console" />'
    foreach ($config in $configs) {
        if ($config.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected logging configuration reparse point.' }
        $path = $config.FullName
        $old = [IO.File]::ReadAllText($path)
        [xml]$document = $old
        $owned = [regex]::Matches($old,$pattern)
        if ($old.Contains('Remote Session Monitor Identity Logging') -and $owned.Count -ne 1) { throw "Unexpected custom logging rule in $path; manual review required." }
        if (!$Remove -and !$owned.Count -and $old.Contains("contains('`${message}','FullName') and contains('`${message}','Technician')")) { throw "Existing identity logging filter in $path; uninstall the other deployment or review manually." }
        if ($Remove) {
            if (!$owned.Count) { continue }
            $new = [regex]::Replace($old,$pattern,'')
        } else {
            if (!$old.Contains($anchor) -or [regex]::Matches($old,[regex]::Escape($anchor)).Count -ne 1) { throw "Unsupported Web Remote logging configuration: $path" }
            if ($owned.Count) { continue }
            $newline = if ($old.Contains("`r`n")) { "`r`n" } else { "`n" }
            $rule = ($script:IdentityRule.Trim() -replace '\r?\n',$newline)
            $new = $old.Replace($anchor,($anchor + $newline + '        ' + $rule))
        }
        [xml]$validated = $new
        $temp = Join-Path $config.DirectoryName ('.remote-session-nlog-' + [guid]::NewGuid().ToString('N') + '.tmp')
        $backup = Join-Path $config.DirectoryName ('.remote-session-nlog-' + [guid]::NewGuid().ToString('N') + '.bak')
        try {
            [IO.File]::WriteAllText($temp,$new,(New-Object Text.UTF8Encoding($false)))
            if ([IO.File]::ReadAllText($path) -cne $old) { throw 'Logging configuration changed concurrently; retry required.' }
            # Windows PowerShell 5.1 can bind $null to an empty string for the backup path.
            # Supply an explicit same-directory backup path to preserve atomic replacement.
            [IO.File]::Replace($temp,$path,$backup)
            Remove-Item -LiteralPath $backup -Force -ErrorAction Stop
            Write-Output "Web Remote identity logging updated: $path"
        } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
    }
}
