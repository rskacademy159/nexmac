NexMAC v1.0  -  WiFi MAC whitelist manager  (Developed by WSNex)
==================================================================
BUILD
 1. Extract this zip to:  L:\Software by Claude\NexMAC\1.0\
 2. Double-click MAKE_APK.cmd
    - First run downloads Java 17 + Android SDK to L:\Android (only if you don't have them)
    - All caches go to L:\DevCache (nothing big on C:)
 3. APK appears next to the script: NexMAC-v1.0.apk  (universal APK, minSdk 21)

USE
 1. Connect the phone to the router's WiFi, open NexMAC.
 2. Detect -> brand auto-detected (Huawei / ZTE / TP-Link / Tenda) or pick it.
 3. Connect & Login -> enter router username/password.
 4. Devices tab: MACs read from the router; THIS PHONE badge = your phone.
    Tick devices, or "Add MAC" to type one manually (saved for next time).
 5. Apply Whitelist -> app opens the MAC filter page, sets Whitelist/Allow
    mode and adds each MAC. Check the Router tab to confirm.

IF AUTO STEPS MISS (firmware differs)
 - Router tab is the real router page. Open the device list page and tap
   "Scan page" to read MACs from it.
 - Open the MAC filter page yourself, then Apply -> "Use the page open in Router tab".
 - Long-press any device to copy its MAC.

WARNING: whitelist mode blocks every device NOT in the list. Keep your own
phone ticked, or you'll be kicked off WiFi.
