# Shared helpers: start Clubdeck with a local debug port, run JavaScript inside it,
# and wait until Clubdeck's own login headers are available (kept in memory only).

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$script:ClubdeckPort = 9229

function Test-ClubdeckPort {
  try { Invoke-RestMethod "http://127.0.0.1:$script:ClubdeckPort/json/list" -TimeoutSec 2 | Out-Null; return $true } catch { return $false }
}

function Start-ClubdeckDebug {
  if (Test-ClubdeckPort) { return }
  $exe = Join-Path $env:LOCALAPPDATA 'Programs\Clubdeck\Clubdeck.exe'
  if (-not (Test-Path $exe)) {
    $p = Get-Process Clubdeck -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p) { $exe = $p.Path } else { throw 'Clubdeck.exe not found. Install and open Clubdeck first.' }
  }
  Write-Host 'Restarting Clubdeck with a local debug port...'
  Get-Process Clubdeck -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Seconds 3
  Start-Process $exe "--inspect=$script:ClubdeckPort"
  for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Seconds 1; if (Test-ClubdeckPort) { return } }
  throw 'Clubdeck did not open the debug port.'
}

function Invoke-Clubdeck([string]$js, [int]$timeoutSec = 180) {
  $target = (Invoke-RestMethod "http://127.0.0.1:$script:ClubdeckPort/json/list")[0].webSocketDebuggerUrl
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $ct = [Threading.CancellationToken]::None
  $ws.ConnectAsync([Uri]$target, $ct).Wait()
  $msg = @{ id = 1; method = 'Runtime.evaluate'; params = @{ expression = $js; awaitPromise = $true; returnByValue = $true } } | ConvertTo-Json -Depth 5 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
  $ws.SendAsync((New-Object ArraySegment[byte] -ArgumentList (, $bytes)), 'Text', $true, $ct).Wait()
  $buf = New-Object byte[] 1048576
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    $ms = New-Object IO.MemoryStream
    do {
      $res = $ws.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList (, $buf)), $ct).Result
      $ms.Write($buf, 0, $res.Count)
    } until ($res.EndOfMessage)
    $obj = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
    if ($obj.id -eq 1) {
      $ws.Dispose()
      if ($obj.result.exceptionDetails) { throw "JS error: $($obj.result.exceptionDetails.exception.description)" }
      return $obj.result.result.value
    }
  }
  $ws.Dispose(); throw 'Timed out talking to Clubdeck.'
}

# JavaScript helpers installed inside Clubdeck: globalThis.__cps.post(path, rawJsonBody).
# Bodies are raw strings because house ids have 19 digits and lose precision as JS numbers;
# replies have social_club_id rewritten as strings for the same reason.
$script:ClubdeckHelpersJs = @'
(async () => {
  const req = process.mainModule ? process.mainModule.require : require;
  if (globalThis.__cpsHook !== 2) {
    globalThis.__cpsHook = 2; globalThis.__cpsHeaders = null;
    for (const name of ['https', 'http']) {
      const m = req(name), orig = m.request;
      m.request = function (...a) {
        const o = typeof a[0] === 'object' && !(a[0] instanceof URL) ? a[0] : (a[1] || {});
        const url = typeof a[0] === 'string' ? a[0] : a[0] instanceof URL ? a[0].href : `${o.hostname || o.host}${o.path || ''}`;
        if (/clubhouseapi/.test(url) && o.headers) {
          const uidKey = Object.keys(o.headers).find((k) => k.toLowerCase() === 'ch-userid');
          // copy, and only keep headers from a logged-in request (numeric user id)
          if (uidKey && /^\d+$/.test(String(o.headers[uidKey]))) globalThis.__cpsHeaders = Object.assign({}, o.headers);
        }
        return orig.apply(this, a);
      };
    }
  }
  const https = req('https'), zlib = req('zlib');
  globalThis.__cps = {
    uid: () => { const h = globalThis.__cpsHeaders; return String(h[Object.keys(h).find((k) => k.toLowerCase() === 'ch-userid')]); },
    wait: (ms) => new Promise((s) => setTimeout(s, ms)),
    post: (path, raw) => new Promise((resolve) => {
      const h = Object.assign({}, globalThis.__cpsHeaders);
      h['Content-Type'] = 'application/json; charset=utf-8'; h['Content-Length'] = Buffer.byteLength(raw);
      const r = https.request({ hostname: 'www.clubhouseapi.com', path: '/api' + path, method: 'POST', headers: h }, (res) => {
        const p = []; res.on('data', (c) => p.push(c));
        res.on('end', () => {
          let b = Buffer.concat(p); try { if (b[0] === 0x1f) b = zlib.gunzipSync(b); } catch (e) {}
          resolve({ status: res.statusCode, text: b.toString('utf8').replace(/"social_club_id":(\d+)/g, '"social_club_id":"$1"') });
        });
      });
      r.on('error', (e) => resolve({ status: 0, text: e.message })); r.write(raw); r.end();
    }),
    myHouses: async () => {
      const out = []; let cursor = null;
      do {
        const r = await globalThis.__cps.post('/get_user_social_clubs', '{"user_id":' + globalThis.__cps.uid() + (cursor ? ',"cursor":' + JSON.stringify(cursor) : '') + '}');
        if (r.status !== 200) throw new Error('could not list houses: ' + r.status + ' ' + r.text.slice(0, 200));
        const j = JSON.parse(r.text); out.push(...j.social_clubs); cursor = j.next_cursor;
      } while (cursor);
      return out;
    },
    houseBySlug: async (slug) => {
      const r = await globalThis.__cps.post('/get_social_club', JSON.stringify({ social_club_slug: slug }));
      return r.status === 200 ? JSON.parse(r.text).social_club : null;
    },
  };
  for (let i = 0; i < 170 && !globalThis.__cpsHeaders; i++) await new Promise((s) => setTimeout(s, 1000));
  return globalThis.__cpsHeaders ? 'ok' : 'none';
})()
'@

function Connect-Clubdeck {
  Start-ClubdeckDebug
  Write-Host 'Waiting for Clubdeck: click anything in Clubdeck now (hallway, a profile, a house)...'
  if ((Invoke-Clubdeck $script:ClubdeckHelpersJs 200) -ne 'ok') {
    throw 'No Clubdeck request seen in 3 minutes. Make sure you are logged in, click around, and run again.'
  }
}
