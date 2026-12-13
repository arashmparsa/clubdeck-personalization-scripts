# Window with a checkbox per house: tick the houses you want to STAY in, then leave the rest.
#   Right-click > Run with PowerShell, or:
#   powershell -ExecutionPolicy Bypass -File .\scripts\choose-houses-gui.ps1

. (Join-Path $PSScriptRoot '..\lib\ClubdeckSession.ps1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

Connect-Clubdeck
$houses = @((Invoke-Clubdeck '(async () => JSON.stringify((await globalThis.__cps.myHouses()).map((h) => ({ id: h.social_club_id, name: h.name, members: h.num_members }))))()') | ConvertFrom-Json)
if ($houses.Count -eq 0) { Write-Host 'This account is not in any house.'; return }

$form = New-Object System.Windows.Forms.Form
$form.Text = "Clubdeck houses: tick the ones to STAY in ($($houses.Count))"
$form.Size = New-Object System.Drawing.Size(520, 600)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$list = New-Object System.Windows.Forms.CheckedListBox
$list.CheckOnClick = $true
$list.Dock = 'Fill'
foreach ($h in $houses) { [void]$list.Items.Add("$($h.name)   ($($h.members) members)") }

$panel = New-Object System.Windows.Forms.FlowLayoutPanel
$panel.Dock = 'Bottom'; $panel.Height = 50; $panel.FlowDirection = 'RightToLeft'
$leaveBtn = New-Object System.Windows.Forms.Button
$leaveBtn.Text = 'Leave unticked houses'; $leaveBtn.Width = 200; $leaveBtn.Height = 34
$allBtn = New-Object System.Windows.Forms.Button
$allBtn.Text = 'Untick all'; $allBtn.Width = 110; $allBtn.Height = 34
$allBtn.Add_Click({ for ($i = 0; $i -lt $list.Items.Count; $i++) { $list.SetItemChecked($i, $false) } })
$panel.Controls.AddRange(@($leaveBtn, $allBtn))

$status = New-Object System.Windows.Forms.Label
$status.Dock = 'Top'; $status.Height = 28
$status.Text = 'Ticked = stay. Everything unticked will be left.'

$leaveBtn.Add_Click({
  $toLeave = @(); for ($i = 0; $i -lt $houses.Count; $i++) { if (-not $list.GetItemChecked($i)) { $toLeave += $houses[$i] } }
  if ($toLeave.Count -eq 0) { $status.Text = 'Nothing to leave.'; return }
  $names = ($toLeave | ForEach-Object { $_.name }) -join "`n"
  $ok = [System.Windows.Forms.MessageBox]::Show("Leave these $($toLeave.Count) houses?`n`n$names", 'Confirm', 'YesNo', 'Warning')
  if ($ok -ne 'Yes') { return }
  $leaveBtn.Enabled = $false; $status.Text = 'Leaving...'; $form.Refresh()
  $ids = ($toLeave | ForEach-Object { '"' + $_.id + '"' }) -join ','
  $js = @'
(async () => {
  const c = globalThis.__cps, out = [];
  for (const id of [__IDS__]) {
    const r = await c.post('/leave_social_club', '{"social_club_id":' + id + '}');
    const ok = r.status === 200 && /"success":true/.test(r.text);
    out.push((ok ? 'done   ' : 'FAILED ') + id + (ok ? '' : ' ' + r.status));
    if (r.status === 429) { out.push('Rate-limited: wait 15 minutes and run again.'); break; }
    await c.wait(2500);
  }
  return out.join('\n');
})()
'@
  $result = Invoke-Clubdeck $js.Replace('__IDS__', $ids) 900
  $failed = ([regex]::Matches($result, 'FAILED')).Count
  Write-Host $result
  [void][System.Windows.Forms.MessageBox]::Show("Left $($toLeave.Count - $failed) houses." + $(if ($failed) { " $failed failed (see the PowerShell window)." } else { '' }), 'Done')
  $form.Close()
})

$form.Controls.AddRange(@($list, $status, $panel))
[void]$form.ShowDialog()
