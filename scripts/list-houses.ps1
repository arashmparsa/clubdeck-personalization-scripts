# List every house the logged-in Clubdeck account belongs to (read-only).
#   powershell -ExecutionPolicy Bypass -File .\scripts\list-houses.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\list-houses.ps1 -Csv my-houses.csv

param([string]$Csv)

. (Join-Path $PSScriptRoot '..\lib\ClubdeckSession.ps1')
Connect-Clubdeck

$json = Invoke-Clubdeck @'
(async () => JSON.stringify((await globalThis.__cps.myHouses()).map((h) => ({
  id: h.social_club_id, slug: h.slug, name: h.name, members: h.num_members, url: 'https://www.clubhouse.com/house/' + encodeURIComponent(h.slug),
}))))()
'@
$houses = $json | ConvertFrom-Json
Write-Host "`n$($houses.Count) houses:"
$houses | Format-Table name, slug, members -AutoSize | Out-String -Width 200 | Write-Host
if ($Csv) { $houses | Export-Csv -NoTypeInformation -Encoding UTF8 $Csv; Write-Host "Saved $Csv" }
