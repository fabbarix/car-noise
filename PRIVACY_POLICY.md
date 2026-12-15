# Privacy Policy — Car Noise

**Effective Date:** December 15, 2026  
**App Name:** Car Noise  
**Package ID:** `net.wedjaa.car_noise` (Android) / `net.wedjaa.car-noise` (iOS)  
**Developer:** Wedjaa  
**Contact:** fabbari@gmail.com

---

## 1. Overview

**Car Noise** is an on-device cabin acoustics and road noise measurement tool. Your privacy is central to how the app is built: **all audio, location, and motion sensor processing happens locally on your device.** We do not collect, transmit, sell, or share your personal data on external servers.

---

## 2. Permissions & How Data Is Used

Car Noise requests only the device permissions required for live cabin noise measurement:

### Microphone (`RECORD_AUDIO`)
- **Purpose:** Measure cabin sound pressure levels in dB(A), analyze 3-band frequency distribution (tire/road, engine, wind), and detect spoken voices so human speech is excluded from cabin noise averages.
- **Handling:** Audio is analyzed in real time in volatile memory (RAM) on your device. **Raw audio is never saved to disk, recorded as an audio file, or uploaded to any server.**

### Location (`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`)
- **Purpose:** Read your vehicle's live speed while recording so cabin noise measurements can be mapped against driving speed (e.g., 30–75 mph) for fair vehicle comparisons.
- **Handling:** Location access is optional; if denied, the app still measures sound at 0 mph. **Your GPS coordinates, routes, and trip locations are never stored or transmitted** — only the numeric speed value is associated with locally saved acoustic samples.

### Motion / Accelerometer
- **Purpose:** Distinguish idle, steady cruising, light acceleration, and hard acceleration during a drive session.
- **Handling:** Processed strictly on-device while recording; never transmitted off-device.

---

## 3. Data Storage & Retention

- All app data — including your vehicle profiles, saved drive acoustic metrics, microphone calibration offset, and unit preferences — is stored **exclusively in local storage on your device**.
- No user account is required, and no data is synced to external servers.
- You can remove all stored data at any time by clearing the app's storage or uninstalling Car Noise.

---

## 4. Data Sharing & Third-Party Services

- **No third-party analytics, advertising SDKs, or tracking services** are included in Car Noise.
- **User-initiated exports:** If you explicitly choose to share a vehicle comparison or acoustic report using your device's system share sheet, the exported summary is sent only to the destination you select.

---

## 5. Children's Privacy

Car Noise is not directed at children under 13 and does not knowingly collect any personal information from anyone, including children.

---

## 6. Changes to This Privacy Policy

We may update this Privacy Policy from time to time to reflect changes in the app or applicable regulations. Any updates will be posted at this URL with a revised effective date.

---

## 7. Contact Us

If you have questions about this Privacy Policy or Car Noise's data practices, contact us at:  
**Email:** fabbari@gmail.com
