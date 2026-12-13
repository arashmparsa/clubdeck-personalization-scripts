# Leave every house except the ones you list; optionally join the kept ones you are not in yet.
# Houses are given by their slug, the part after /house/ in a house link.
#
# Preview (changes nothing):
#   powershell -ExecutionPolicy Bypass -File .\scripts\leave-houses.ps1 -Keep house-one,house-two
# Do it:
#   powershell -ExecutionPolicy Bypass -File .\scripts\leave-houses.ps1 -Keep house-one,house-two -JoinKept -Go

param(
  [Parameter(Mandatory = $true)][string[]]$Keep,
  [switch]$JoinKept,
  [switch]$Go
)

. (Join-Path $PSScriptRoot '..\lib\ClubdeckSession.ps1')
Connect-Clubdeck

# Accept full links too: https://www.clubhouse.com/house/<slug>?...
# (-File passes "a,b" as one string, so split on commas too)
$slugs = $Keep | ForEach-Object { $_ -split ',' } | Where-Object { $_.Trim() } | ForEach-Object { [Uri]::UnescapeDataString(($_ -replace '^.*/house/', '' -replace '[?#].*$', '')) }
$keepJson = ConvertTo-Json @($slugs) -Compress

$js = @'
(async () => {
  const GO = __GO__, JOIN = __JOIN__, KEEP_SLUGS = __KEEP__;
  const c = globalThis.__cps, log = [];
  const keep = [];
  for (const s of KEEP_SLUGS) {
    const h = await c.houseBySlug(s);
    if (!h) return 'Stopped: no house found for "' + s + '". Check the slug, nothing was changed.';
    keep.push(h);
  }
  const houses = await c.myHouses();
  log.push('Account is in ' + houses.length + ' houses.');
  for (const k of keep) {
    if (houses.some((h) => h.social_club_id === k.social_club_id)) { log.push('KEEP    ' + k.name); continue; }
    if (!JOIN) { log.push('SKIP    ' + k.name + ' (not a member; add -JoinKept to join it)'); continue; }
    if (!GO) { log.push('JOIN    ' + k.name); continue; }
    const r = await c.post('/join_social_club', '{"social_club_id":' + k.social_club_id + '}');
    log.push('JOIN    ' + k.name + ' -> ' + (r.status === 200 ? 'done' : 'FAILED ' + r.status + ' ' + r.text.slice(0, 150) + '  (join by hand: https://www.clubhouse.com/house/' + encodeURIComponent(k.slug) + ')'));
    await c.wait(2500);
  }
  const keepIds = new Set(keep.map((k) => k.social_club_id));
  for (const h of houses) {
    if (keepIds.has(h.social_club_id)) continue;
    if (!GO) { log.push('LEAVE   ' + h.name); continue; }
    const r = await c.post('/leave_social_club', '{"social_club_id":' + h.social_club_id + '}');
    log.push('LEAVE   ' + h.name + ' -> ' + (r.status === 200 && /"success":true/.test(r.text) ? 'done' : 'FAILED ' + r.status + ' ' + r.text.slice(0, 150)));
    if (r.status === 429) { log.push('Rate-limited: wait 15 minutes and run again.'); break; }
    await c.wait(2500);
  }
  return log.join('\n');
})()
'@
$js = $js.Replace('__GO__', $(if ($Go) { 'true' } else { 'false' })).Replace('__JOIN__', $(if ($JoinKept) { 'true' } else { 'false' })).Replace('__KEEP__', $keepJson)

if (-not $Go) { Write-Host "`nPREVIEW ONLY (nothing changed). Add -Go to do it.`n" }
Write-Host (Invoke-Clubdeck $js 900)
