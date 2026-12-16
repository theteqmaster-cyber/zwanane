# Zwanane Decentralized P2P Update & Distribution Guide

This document defines the standard protocol for packaging, distributing, and applying updates across the Zwanane mesh network (Linux PC and Android mobile devices).

---

## 1. Core Principles

1. **100% Offline & Decentralized:** Updates do not rely on app stores or external cloud servers. They are seeded and transferred directly over local Wi-Fi / Hotspot via MShare.
2. **Single Latest Version Only (Zero Storage Waste):** Old builds consume significant disk space (~63 MB per APK). The system retains and displays only the **single latest version** for each platform, automatically pruning or ignoring obsolete archives.
3. **Strict 3-Item Changelog Rule:** Every update must include a maximum of **3 concise, high-impact bullet points** so the changelog remains readable on mobile screens without scrolling.
4. **Accurate "Update Available" State:** A device will only display the "UPDATE AVAILABLE" prompt if a verified peer or local package has a strictly higher version/build number than the running application. Otherwise, it displays a clean "✓ Up to Date" confirmation.
5. **1-Tap Android Transfer & Installation:** Android devices receive APK updates via an in-dialog **"Download APK (via MShare)"** button with live progress and speed metrics, followed immediately by a 1-tap native **"Install Update"** prompt.

---

## 2. Release & Versioning Scheme

Zwanane follows Semantic Versioning combined with a build number:
```
v<major>.<minor>.<patch>+<buildNumber>
Example: v1.1.4+2
```

### Feature Development & Testing Stage (`<versionName> (testing)`)
While actively adding and testing new features before a full release is signed off:
- **Do NOT bump** `AppConstants.appVersion`, `AppConstants.appBuildNumber`, or `pubspec.yaml` yet.
- Track the work-in-progress iteration as **`<versionName> (testing)`** (e.g. `v1.1.4+12 (testing)`).
- Build and deploy the standalone Linux test build alongside stable Zwanane (without overwriting `~/.local/share/zwanane/`) using `--dart-define=ZWANANE_TESTING=true` into `~/.local/share/zwanane-testing/` with app menu entry **`Zwanane (Testing)`** (`~/.local/share/applications/zwanane-testing.desktop`).
- Only once all planned updates are built, verified, and explicitly approved by the user, perform the formal **version bump + 3-item changelog** and package the final Linux & Android release binaries below.

### Release Bump (After Approval)
- When making an approved user-facing release, update `AppConstants.appVersion` and `AppConstants.appBuildNumber` in:
  `lib/core/constants/constants.dart`
- Ensure `pubspec.yaml` mirrors this version:
  ```yaml
  version: 1.1.4+2
  ```

---

## 3. Standard Release & Packaging Workflow

Whenever a new version is ready:

### Step A: Build Binaries
```bash
# 1. Build Linux Desktop Release
flutter build linux --release

# 2. Build Android APK Release
flutter build apk --release
```

### Step B: Deploy to Local Desktop
```bash
cp -r build/linux/x64/release/bundle/* ~/.local/share/zwanane/
```

### Step C: Stage Updates in `~/Zwanane/updates/`
1. Package the Linux bundle into `zwanane-linux-v<version>+<build>.tar.gz`.
2. Copy the APK to `zwanane-v<version>+<build>.apk`.
3. Compute SHA-256 hashes and write companion JSON manifests:
   - `zwanane-linux-v<version>+<build>.json` (and `.tar.gz.json`)
   - `zwanane-v<version>+<build>.json` (and `.apk.json`)
4. **Prune Old Versions:** Delete obsolete previous builds (e.g., removing `v1.1.0`, `v1.1.1`, `v1.1.2`, `v1.1.3`) from `~/Zwanane/updates/` to save disk space.

---

## 4. Manifest Schema (`.json`)

Each update package has a companion `.json` file containing:
```json
{
  "version": "1.1.4",
  "build_number": 2,
  "platform": "android",
  "file_name": "zwanane-v1.1.4+2.apk",
  "file_size": 63451742,
  "sha256": "c3b7a500f9522875894e8d8a09eb3a9e424e173fd107d613c929690691815535",
  "update_name": "Decentralized Catch-Up & Resilient Mesh Update",
  "changelog": [
    "Catch-up Pipeline: Seamless auto-sync on launch fast-forwards records and missing media if 5+ days behind",
    "Chronological Mesh Journal: Paging order alignment and tie-breaking ensure zero skipped events across nodes",
    "Fail-Safe Network Handling: Liveness checks, retryable states, and graceful fallback to offline mode"
  ]
}
```

---

## 5. Mesh Discovery & MShare Distribution

1. **UDP Beacon Broadcast:** `DiscoveryService` broadcasts `app_version` and `build_number` on port 41820 every 3 seconds.
2. **Update Query:** When a peer joins, it queries `GET /api/v1/updates/available` on port 41821.
3. **Download:** The requesting device downloads via `GET /api/v1/updates/download?file=<fileName>` into `~/Zwanane/updates/`.
4. **Checksum Verification:** The downloaded file's SHA-256 is validated against `sha256` in the manifest.
5. **Installation:**
   - **Android:** Invokes `OpenFilex.open(path, type: 'application/vnd.android.package-archive')` to launch the package installer.
   - **Linux:** User or script extracts the tarball into `~/.local/share/zwanane/`.

---

## 6. Checklist Before Distributing an Update

- [ ] Version and build number updated in `constants.dart` and `pubspec.yaml`.
- [ ] Exactly 3 changelog items defined in the manifest.
- [ ] Binaries compiled (`flutter build linux --release` & `flutter build apk --release`).
- [ ] SHA-256 hashes generated and verified.
- [ ] Old versions cleaned out of `~/Zwanane/updates/`.
- [ ] App tested locally on Linux desktop before triggering peer updates.
