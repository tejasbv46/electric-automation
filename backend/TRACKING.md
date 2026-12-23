# Flight and ship radar

The Radar tab uses the existing Node backend on port 3001. Use Node 22 or newer.
Positions are public feed observations, and coverage and update times vary.

## Start

From PowerShell in `elly_flutter/backend`:

```powershell
npm install
npm start
```

No API keys are required for basic usage:
- **Flights** automatically use free, keyless ADS-B feeds (`airplanes.live`, `adsb.lol`, `adsb.fi`) with anonymous OpenSky fallback.
- **Ships** automatically use free, keyless feeds (`Open Waters AIS` and `Digitraffic` for Northern Europe).

If you want higher OpenSky quotas or global AISStream coverage, you can optionally set credentials before `npm start`:

```powershell
# Optional OpenSky OAuth credentials
$env:OPENSKY_CLIENT_ID = "your-client-id"
$env:OPENSKY_CLIENT_SECRET = "your-client-secret"
# Optional AISStream API key (from aisstream.io) for global AIS
$env:AISSTREAM_API_KEY = "your-aisstream-key"
npm start
```

Keep keys in the backend terminal and do not commit them.

In a second terminal, from `elly_flutter`:

```powershell
flutter pub get
flutter run -d chrome
```

Restart an already-running backend to load the new routes. Select **Radar**.
Pan or zoom to request positions for the visible area. Select a marker for
details. Ship positions accumulate while the backend is connected and expire
after 15 minutes. The first results may take time to arrive. AIS coverage is
uneven. Flight results are cached for 1–15 minutes depending on area size to
reduce OpenSky credit usage. Frequent map movements can still consume credits.
Check provider terms and quotas before deploying publicly.

## Tests

```powershell
# In backend
npm test
# In elly_flutter
flutter test
flutter analyze
```

The automated tests use simulated provider responses. Live feeds require
network access and valid provider credentials where applicable.
