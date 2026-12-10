# v1.9.3

## Local miner fallback when remote is offline (macOS app)

- If you are on **Remote** and both the Direct URL and the server URL fail, the app automatically starts the local daemon on this Mac and keeps using it. Your saved remote settings are not changed.
- While on that fallback, the window title shows `Local [fallback]`. Every 30 seconds the app re-checks the remote (Direct first) and switches back when `/api/status` answers again.
- The offline page still offers **Use Remote Server** if the local miner cannot start.
- Choosing **Local** in Connection Settings now starts the local daemon (it previously only did that from the dashboard Settings page). Switching to Local keeps the saved remote URL, API key, and Direct URL so you can switch back in one click.

## Build

- The CI macOS PyInstaller job now zips `Twitch Drops Miner Enhanced.app`, matching the renamed product.
