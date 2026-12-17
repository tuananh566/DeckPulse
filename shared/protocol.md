# DeckPulse WebSocket Protocol (v1)

Transport: WebSocket (`ws://<host>:<port>/ws`, default port `51820`), UTF-8 JSON frames.
Discovery: mDNS `_deckpulse._tcp.local.` publishing `port`, `name`, `ver`.

## 1. Authentication (First message from iOS)
```json
{
  "type": "auth",
  "token": "pairing-token-uuid",
  "deviceName": "iPhone 7 Plus"
}
```
Server response:
```json
{
  "type": "auth_result",
  "ok": true,
  "pcName": "ASUS-LAPTOP",
  "error": null
}
```

## 2. Server -> iOS Telemetry & State Push

### `telemetry` (every 1000ms)
```json
{
  "type": "telemetry",
  "pc": {
    "cpuLoad": 24.5,
    "cpuTemp": 61.0,
    "cpuName": "AMD Ryzen 7 7735HS",
    "cpuClockGhz": 3.82,
    "cpuPowerWatts": 22.4,
    "cpuCoreLoads": [18.0, 32.0, 12.0, 45.0],
    "topCpuProcesses": [
      { "name": "chrome", "cpuPercent": 11.2, "ramMb": 1420 }
    ],
    "gpuLoad": 12.0,
    "gpuTemp": 52.0,
    "gpuName": "NVIDIA GeForce RTX 4060",
    "gpuCoreClockMhz": 1650,
    "gpuMemoryClockMhz": 7000,
    "gpuPowerWatts": 18.5,
    "gpuVramUsedGb": 1.8,
    "gpuVramTotalGb": 8.0,
    "gpuFanRpm": 1800,
    "gpus": [
      { "id": "gpu-0", "name": "NVIDIA GeForce RTX 3060 Laptop GPU", "shortName": "RTX 3060", "isDiscrete": true, "load": 12.0, "temp": 52.0 }
    ],
    "ramUsedGb": 11.4,
    "ramAvailableGb": 4.6,
    "ramTotalGb": 16.0,
    "topRamProcesses": [
      { "name": "chrome", "cpuPercent": 11.2, "ramMb": 1420 }
    ],
    "diskFreeGb": 142.5,
    "diskTotalGb": 512.0,
    "ssdMaxTempC": 41.0,
    "drives": [
      { "name": "C:\\", "label": "Windows", "usedGb": 369.5, "freeGb": 142.5, "totalGb": 512.0, "tempC": 41.0 }
    ],
    "ssds": [
      { "id": "ssd-0", "name": "Samsung SSD 980 1TB", "tempC": 41.0 }
    ],
    "batteryPercent": 80,
    "isCharging": false,
    "isPluggedIn": true,
    "batteryState": "plugged_in",
    "powerWatts": 14.2,
    "batteryHealthPercent": 93,
    "batteryVoltageV": 15.8,
    "batteryRemainingMinutes": 215
  },
  "ghelper": {
    "running": true,
    "performanceMode": "Balanced",
    "chargeLimit": 80
  },
  "mouse": {
    "connected": true,
    "name": "ATK Mouse",
    "batteryPercent": 74,
    "isCharging": false,
    "connectionMode": "2.4GHz",
    "isSleeping": false,
    "dpi": 1600,
    "dpiStage": 2,
    "dpiStages": [800, 1600, 3200, 6400],
    "pollingRateHz": 1000,
    "source": "atk_hub_cache"
  }
}
```

### `media_state` (pushed on change / every 1000ms while playing)
```json
{
  "type": "media_state",
  "title": "Song Title",
  "artist": "Artist Name",
  "appName": "Spotify.exe",
  "isPlaying": true,
  "positionSec": 45.2,
  "durationSec": 210.0,
  "albumArtBase64": "...",
  "masterVolume": 0.65,
  "masterMuted": false,
  "sessions": [
    { "id": "spotify", "name": "Spotify", "volume": 0.8, "muted": false },
    { "id": "chrome", "name": "Google Chrome", "volume": 0.5, "muted": false }
  ]
}
```

### `deck_config` (pushed on connect & whenever edited in PC Layout Editor)
```json
{
  "type": "deck_config",
  "columns": 5,
  "rows": 3,
  "pages": [
    {
      "id": "main",
      "name": "Chính",
      "buttons": [
        {
          "id": "btn-1",
          "index": 0,
          "label": "Discord Mute",
          "icon": "mic.slash.fill",
          "iconImageBase64": null,
          "colorHex": "#5865F2",
          "actionType": "hotkey",
          "actionPayload": "Ctrl+Shift+M"
        }
      ]
    }
  ]
}
```

### `wallpaper_config` (pushed on connect & whenever edited in PC Layout Editor)
```json
{
  "type": "wallpaper_config",
  "mainHash": "sha256hex...",
  "standbyHash": "sha256hex...",
  "useSameForStandBy": true,
  "mainScaleMode": "fill",
  "standbyScaleMode": "fill",
  "dimOpacity": 0.25,
  "cardOpacity": 0.55,
  "blurRadius": 0.0,
  "adaptiveThemeEnabled": true,
  "mainSurfaceHex": "#162033",
  "mainTileHex": "#1E2D47",
  "mainAccentHex": "#4CD4FF",
  "standbySurfaceHex": "#162033",
  "standbyTileHex": "#1E2D47",
  "standbyAccentHex": "#4CD4FF",
  "autoStandByEnabled": true,
  "autoStandBySeconds": 60,
  "autoDimEnabled": true,
  "autoDimMinutes": 5
}
```
Full-resolution original image download (lossless binary, un-recompressed):
- `GET http://<host>:<port>/wallpaper/{main|standby}?token=<pairing-token>`

## 3. iOS -> Server Commands

- `deck_press`: `{ "type": "deck_press", "pageId": "main", "buttonId": "btn-1" }`
- `media_control`: `{ "type": "media_control", "command": "play_pause" | "next" | "prev" | "seek", "value": 120.0 }`
- `audio_set`: `{ "type": "audio_set", "target": "master" | "<sessionId>", "volume": 0.75, "muted": false }`
- `ghelper_set`: `{ "type": "ghelper_set", "performanceMode": "Silent" | "Balanced" | "Turbo", "chargeLimit": 80 }`
- `mouse_set`: `{ "type": "mouse_set", "dpiStage": 2, "dpi": 1600 }`
- `system_action`: `{ "type": "system_action", "command": "open_taskmgr" | "lock" | "mute_mic" }`
- `power_mode`: `{ "type": "power_mode", "mode": "normal" | "eco" }`
