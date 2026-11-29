# v1.9.2

## Direct connection with automatic fallback (macOS app)

- Remote connections take an optional **Direct URL**, for example the miner's Tailscale address (`http://100.x.y.z:23432`). Set it in **Connection Settings…** or in Settings → Miner connection.
- The app uses the direct URL when its `/api/status` answers with the saved API key, and otherwise uses the server URL. It falls back after two failed status checks and switches back within 30 seconds once the direct URL answers again.
- The window title shows the route in use: `Direct [host]` or `Remote [host]`.
- Status checks give up after 5 seconds instead of 60, so an unreachable miner is reported sooner.
- Plain `http://` is now allowed to local network addresses and `*.ts.net` Tailscale names.

## Fixes

- Handle transient Twitch directory errors and prevent headless hangs.
