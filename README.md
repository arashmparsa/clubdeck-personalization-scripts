# clubdeck-personalization-scripts

Scripts to mass-configure your own Clubhouse account through the [Clubdeck](https://www.clubdeck.app/) desktop app on Windows. Start with houses: open a window, tick the houses you want to stay in, and leave all the rest in one go. Command-line versions can list your houses and join the ones you want to keep.

Every script acts only on the account logged into Clubdeck on the computer that runs it. No passwords or tokens are asked for, stored or sent anywhere except Clubhouse's own API, which Clubdeck already talks to.

## How it works

Clubdeck is an Electron app. The scripts restart it with Node's inspector on a local port (`--inspect=9229`, bound to 127.0.0.1), then use the inspector to run a little JavaScript inside Clubdeck's main process:

1. A hook on Node's `https.request` picks up the headers Clubdeck already sends with its own API calls (kept in memory, never written to disk). That is why the scripts ask you to click something in Clubdeck once.
2. Requests then go to the same API with those headers, exactly as Clubdeck would send them.

Two details that matter:

- **House ids are 19-digit numbers**, larger than JavaScript can hold exactly. Request bodies are built as raw JSON strings and ids in replies are turned into strings before parsing; otherwise you would leave or join the wrong house.
- **Rate limits**: the scripts wait 2.5 s between changes and stop on HTTP 429. If that happens, wait about 15 minutes and run again.

## Scripts

| Script | What it does |
| --- | --- |
| `scripts/choose-houses-gui.ps1` | Opens a window with a checkbox per house: tick the ones to stay in, click "Leave unticked houses", confirm. |
| `scripts/list-houses.ps1 [-Csv file.csv]` | Lists your houses (read-only). |
| `scripts/leave-houses.ps1 -Keep slug1,slug2 [-JoinKept] [-Go]` | Leaves every house except the kept ones. Without `-Go` it only prints a preview. `-JoinKept` also joins kept houses you are not in yet. |

A house's slug is the part after `/house/` in its link; full house links also work for `-Keep`.

## Usage

Easiest: download the repo (Code > Download ZIP), unzip, double-click **`Pick-Houses.cmd`**, and click anything in Clubdeck when asked.

Command line:

```powershell
# 1. See what you are in
powershell -ExecutionPolicy Bypass -File .\scripts\list-houses.ps1

# 2. Preview, then run
powershell -ExecutionPolicy Bypass -File .\scripts\leave-houses.ps1 -Keep house-one,house-two
powershell -ExecutionPolicy Bypass -File .\scripts\leave-houses.ps1 -Keep house-one,house-two -Go
```

Requires Windows, Windows PowerShell 5.1 or later, and Clubdeck installed and logged in. Clubdeck is restarted once by the first script you run.

## Notes

- Unofficial; not affiliated with Clubhouse or Clubdeck. The API is undocumented and may change.
- Only use these on your own account.
- New scripts are added only if they act on the running account alone.

## License

MIT
