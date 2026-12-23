# ELLY IoT, Smart TV Hub & Live Radar (`elly_flutter`)

**Live Web Preview:** https://ellyflutter.vercel.app

ELLY is a cross-platform Flutter & Node.js smart home, multi-brand TV controller, public camera explorer, and live flight/ship radar app.

---

## Features

1. **Multi-Brand Smart TV Hub (`ELLY TV Hub`)**
   - Supports **11 TV brands & transports**: Panasonic (Viera SOAP), Samsung (Tizen WSS/REST), LG (webOS SSAP + pointer trackpad), Roku (ECP), Google TV / Android TV (TLS Remote v2 + PIN pairing), Sony Bravia (IP Control + PSK), Vizio (SmartCast + PIN), Philips (JointSpace), Hisense, Bluetooth HID, and ESP32 Wi-Fi IR Blaster.
   - **PC LAN TV Gateway (`backend/gateway.cjs`):** SSDP + mDNS TV discovery with non-TV filtering, 6-digit PIN authentication with 5-attempt lockout, LAN-only SSRF guards, Wake-on-LAN, and ARP MAC lookup.
   - **Remote-First UI:** Multi-TV switcher, live reachability check, `"Test Vol+" → "Yes, it worked"` verification, **Remote / Apps / Type / Learn** tabs, Trackpad mode, and **Copy Test Report** + **Failed** activity diagnostics.
2. **Flight & Ship Radar (`Radar`)**
   - **Keyless live feeds** out of the box:
     - **Flights:** `airplanes.live`, `adsb.lol`, `adsb.fi`, with OpenSky Network fallback (or OpenSky OAuth if configured).
     - **Ships:** `Digitraffic` (Northern Europe / Baltic Sea) and `Open Waters AIS` (or `AISStream` if `AISSTREAM_API_KEY` is set).
3. **Global Public Cameras (`Public Cameras`)**
   - Keyless open-data CCTV & street-level camera explorer with SSRF-safe proxy and rate limiting.
4. **Home Automation & Diagnostics**
   - Dashboard, Rooms, Devices, Energy charts, Voice commands, Automations, Activity Log (with **All / Failed** filter & fix suggestions), and Gateway PIN settings.

---

## How to Run Locally

### 1. Start the Backend Server (Terminal 1)
Requires Node.js 22+.
```powershell
cd elly_flutter\backend
npm install
npm start
```
The server starts on `http://localhost:3001` and prints a **6-digit LAN Pairing PIN** in the terminal for connecting phones/browsers on the same Wi-Fi.

### 2. Run the Flutter App (Terminal 2)
```powershell
cd elly_flutter
flutter pub get
flutter run -d chrome
```
*(Or use `flutter devices` and `flutter run -d <device-id>` for Android or Windows desktop.)*

---

## Tests

```powershell
# Backend unit tests (tracking + gateway)
cd elly_flutter\backend
npm test

# Flutter static analysis & unit/widget tests
cd elly_flutter
flutter analyze
flutter test
```
