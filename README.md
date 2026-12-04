# WINCO Connect – Live-Synced Mobile App (Android & iOS)

Official mobile application for **https://wincoconnect.com** (**World Infra Networking Community**), engineered to stay **100% live-synchronized** with the production portal across **Android** and **iOS**.

---

## Key Features
- **100% Live Portal Synchronization:** All pages, member portal login (`/member_login` & `/member/*`), business referrals, chapter meetings, blogs, and contact forms run live against `https://wincoconnect.com`.
- **Native App Experience:** Branded splash screen, synchronized Material 3 bottom navigation bar (`Home`, `Portal`, `Blogs`, `Contact`), top load progress bar, pull-to-refresh, and native back-button handling.
- **Persistent Member Sessions:** Shared cookie and DOM storage keep authenticated sessions active across app launches.
- **File Uploads & Downloads:** Full support for `<input type="file">` (camera/photo library uploads) and file downloads on both Android and iOS.
- **Native Deep-Link Routing:** Automatically routes `tel:`, `mailto:`, `sms:`, WhatsApp, and social media URLs to the device's native apps.
- **Offline Protection:** Real-time connectivity monitoring with an instant retry screen and automatic reload upon reconnection.

---

## Android Play Store Release Artifacts
Built inside `d:\HB\Winco Connect\final app`:
- **Google Play Store App Bundle (`.aab`):** `build/app/outputs/bundle/release/app-release.aab` (also copied to `release_outputs/WINCO_Connect_PlayStore.aab`)
- **Signed Release APK (`.apk`):** `build/app/outputs/flutter-apk/app-release.apk` (also copied to `release_outputs/WINCO_Connect.apk`)
- **Application ID:** `com.wincoconnect.winco_connect`
- **Upload Keystore:** `android/winco_upload_keystore.jks` (Alias: `winco_upload`, configured via `android/key.properties`)

---

## iOS App Store & TestFlight Readiness
- **Bundle Identifier:** `com.wincoconnect.wincoConnect`
- **Display Name:** `WINCO Connect`
- **App Icons & Launch Screen:** 1024x1024 non-alpha PNG icon (`AppIcon.appiconset`) + branded `LaunchImage.imageset`.
- **Compliance (`ios/Runner/Info.plist`):** `ITSAppUsesNonExemptEncryption = false`, camera & photo library usage descriptions, and `LSApplicationQueriesSchemes` (`tel`, `mailto`, `sms`, `whatsapp`).
- **Signing & Export:** Configured in `ios/ExportOptions.plist` and `ios/Flutter/Release.xcconfig` along with automated macOS CI/CD in `.github/workflows/ios_testflight.yml`.

To generate and upload the signed `.ipa` directly to TestFlight via GitHub Actions:
1. Push this `final app` directory as your repository root to GitHub.
2. Add the GitHub Secrets (`BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_PRIVATE_KEY`, and optionally `BUILD_PROVISION_PROFILE_BASE64`).
3. Run the **iOS App Store & TestFlight CI/CD** workflow (`macos-latest`).
