Add-Type -AssemblyName System.Windows.Forms,System.Drawing
if([Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){exit 1}
$mutex=New-Object Threading.Mutex($false,'Local\RemoteSessionBanner')
if(!$mutex.WaitOne(0)){exit 0}
$state=Join-Path $env:ProgramData 'RemoteSessionMonitor\state.json'
$form=New-Object Windows.Forms.Form
$form.StartPosition='Manual'; $form.FormBorderStyle='None'; $form.TopMost=$true; $form.ShowInTaskbar=$false
$form.BackColor=[Drawing.Color]::FromArgb(55,55,55); $form.Height=24; $form.Opacity=0.82
$label=New-Object Windows.Forms.Label; $label.Dock='Fill'; $label.TextAlign='MiddleCenter'; $label.ForeColor=[Drawing.Color]::White; $label.Font=New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Regular); $form.Controls.Add($label)
$script:dragOffset = $null
$script:positioned = $false

$script:exitTest=$false
$menu=New-Object Windows.Forms.ContextMenuStrip
$script:collapsed=$false
$minItem=$menu.Items.Add('Minimize Banner')
$minItem.Add_Click({$script:collapsed=!$script:collapsed})
$label.Add_DoubleClick({$script:collapsed=!$script:collapsed})
$label.ContextMenuStrip=$menu
$form.ContextMenuStrip=$menu
$label.Cursor = [Windows.Forms.Cursors]::SizeAll
$label.Add_MouseDown({
    param($sender,$e)
    if($e.Button -eq [Windows.Forms.MouseButtons]::Left){
        $pt = [Windows.Forms.Cursor]::Position
        $script:dragOffset = New-Object Drawing.Point(($pt.X-$form.Left),($pt.Y-$form.Top))
        $label.Capture = $true
    }
})
$label.Add_MouseMove({
    if($null -ne $script:dragOffset){
        $pt = [Windows.Forms.Cursor]::Position
        $form.Location = New-Object Drawing.Point(($pt.X-$script:dragOffset.X),($pt.Y-$script:dragOffset.Y))
    }
})
$label.Add_MouseUp({

 $script:dragOffset=$null; $label.Capture=$false
})
$label.Add_MouseCaptureChanged({if(!$label.Capture){$script:dragOffset=$null}})
try {while($true){
 $msg='';$active=$false
 try{$stream=[IO.File]::Open($state,'Open','Read','ReadWrite, Delete');try{$reader=New-Object IO.StreamReader($stream);try{$s=$reader.ReadToEnd() | ConvertFrom-Json}finally{$reader.Dispose()}}finally{$stream.Dispose()}; if(([datetime]::UtcNow-([datetime]$s.Updated).ToUniversalTime()).TotalSeconds -lt 15){$msg=$s.Message;$active=$s.Active}}catch{}
 if($msg){$display=$msg;if($script:collapsed){$display='RMM';$minItem.Text='Restore Banner'}else{$minItem.Text='Minimize Banner'};$label.Text=$display;$area=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea;$form.Width=[Math]::Min($area.Width,([Windows.Forms.TextRenderer]::MeasureText($display,$label.Font).Width+16));if(!$script:positioned){$form.Left=$area.Left+[int](($area.Width-$form.Width)/2);$form.Top=$area.Top;$script:positioned=$true};if(!$form.Visible){$form.Show()}}
 else{$form.Hide();if(!$active){$script:collapsed=$false;$script:positioned=$false}}
 [Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 750
}}finally{$form.Dispose();$mutex.ReleaseMutex();$mutex.Dispose()}

