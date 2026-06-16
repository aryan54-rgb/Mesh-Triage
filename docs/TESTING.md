# BLE Messenger — Two-Phone Testing Guide

## Prerequisites

- **2 physical Android phones** (API 26+ / Android 8.0+)
- Both phones must have **Bluetooth enabled**
- Both phones must have **Location enabled** (required for BLE scanning on Android)
- Both phones must be **offline** (WiFi off, Mobile Data off) — proving this works without internet
- The BLE Messenger APK installed on both phones

## Build the APK

```bash
cd c:\Users\admin\Desktop\test\ble_messenger\flutter_app
flutter build apk --debug
```

The APK will be at:
```
build\app\outputs\flutter-apk\app-debug.apk
```

Transfer this APK to both phones and install it.

## Test Procedure

### Step 1: Launch on Both Phones

1. Open **BLE Messenger** on **Phone A**
2. Open **BLE Messenger** on **Phone B**
3. Both phones will:
   - Request Bluetooth & Location permissions → **Grant all**
   - Start a BLE GATT Server (advertising the service)
   - Start scanning for nearby devices

### Step 2: Verify Discovery

- **Phone A** should show **Phone B** in the device list (and vice versa)
- Verify you can see:
  - Device name (e.g., "Poco X6" or the phone's Bluetooth name)
  - MAC address
  - RSSI signal strength with bars
- The green dot in the top-right of the app bar confirms the GATT server is running

### Step 3: Connect

1. On **Phone A**, tap on **Phone B** in the device list
2. The app navigates to the Chat Screen
3. Wait for the status bar to show **"Connected"** in green
4. Connection flow:
   - Phone A connects as GATT Client to Phone B's GATT Server
   - MTU is negotiated (up to 247 bytes)
   - Services are discovered
   - The message characteristic is found

### Step 4: Send a Message

1. On **Phone A**, type: `Hello World`
2. Press the **Send** button
3. **Phone A** should show the message as a right-aligned purple bubble
4. **Phone B** should immediately show the message as a left-aligned dark bubble

### Step 5: Reply

1. On **Phone B**, type: `Hello from Phone B!`
2. Press Send
3. Both phones should show the full conversation

### Step 6: Verify Offline

1. Confirm both phones have **no WiFi** and **no Mobile Data**
2. Messages should still send and receive — BLE is direct, no internet needed

## Troubleshooting

| Problem | Solution |
|---------|----------|
| Device not appearing in scan | Ensure Bluetooth + Location are ON. Restart the app. |
| "Connection failed" | Move phones closer (within 3 meters). Restart Bluetooth. |
| Permission denied | Go to Settings → Apps → BLE Messenger → Permissions → Grant all |
| Messages not sending | Ensure connection shows "Connected" (green). Check MTU negotiation in logs. |
| App crashes on launch | Ensure phone is API 26+ (Android 8.0+). Check `adb logcat` for errors. |

## Expected Packet Format

When "Hello World" is sent, the raw bytes over BLE are:

```
[01] [XX XX XX XX] [YY YY YY YY YY YY YY YY] [03] [01] [48 65 6C 6C 6F 20 57 6F 72 6C 64]
 v1    packetID         timestamp (ms)          TTL  CHAT        "Hello World" (UTF-8)
```

Total: 15 (header) + 11 (payload) = **26 bytes** — fits comfortably in a single BLE write.
