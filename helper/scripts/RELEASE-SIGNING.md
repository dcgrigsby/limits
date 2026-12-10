# Release signing and notarization (not yet run)

`scripts/build-app.sh` signs ad hoc by default, which is enough to run Limits on
the machine that built it. A download for other people needs a Developer ID
signature and Apple's notarization, or Gatekeeper blocks it (requirement 2 in
`plans/epaper-usage-display/requirements.md`). These steps are written down for
when an Apple Developer Program membership exists (implementation plan, open
question 2). Nothing here has been run yet, and the release workflow (GitHub
Actions with repository secrets) is not built.

## One-time setup

1. Join the Apple Developer Program and create a **Developer ID Application**
   certificate (Xcode > Settings > Accounts > Manage Certificates, or the
   developer portal). Install it in the login keychain, or in CI import the
   exported `.p12` into a temporary keychain.
2. Check that codesign can see it:

   ```sh
   security find-identity -v -p codesigning
   ```

   Note the full name, e.g. `Developer ID Application: Jane Doe (TEAMID1234)`.
3. Store notary credentials in the keychain once, under a profile name, using
   an app-specific password from appleid.apple.com (or an App Store Connect API
   key with `--key`, `--key-id` and `--issuer`, which suits CI better):

   ```sh
   xcrun notarytool store-credentials limits-notary \
       --apple-id "you@example.com" --team-id TEAMID1234
   ```

4. Choose the real bundle identifier before the first public release and pass
   it as `LIMITS_BUNDLE_ID`; changing it later resets the user's Bluetooth
   permission and login item.

## Each release

1. Set `LimitsInfo.version` in `Sources/LimitsCore/LimitsInfo.swift`.
2. Build and sign with the Developer ID. With a real identity the script adds
   `--timestamp`, which notarization requires; it always signs with the
   hardened runtime (`--options runtime`) and `Resources/Limits.entitlements`.

   ```sh
   cd helper
   LIMITS_SIGN_IDENTITY="Developer ID Application: Jane Doe (TEAMID1234)" \
       ./scripts/build-app.sh
   codesign --verify --deep --strict --verbose=2 build/Limits.app
   codesign -dv --verbose=4 build/Limits.app   # flags include runtime; Timestamp set
   ```

   For a universal (arm64 and x86_64) app, build each architecture or use
   `swift build --arch arm64 --arch x86_64` and point the script at the
   universal binaries; the script currently builds the host architecture only.
3. Package the app. Notarize a zip of the app, or the DMG that ships:

   ```sh
   ditto -c -k --keepParent build/Limits.app build/Limits.zip
   xcrun notarytool submit build/Limits.zip --keychain-profile limits-notary --wait
   ```

   If it reports `Invalid`, read why with
   `xcrun notarytool log <submission-id> --keychain-profile limits-notary`.
   Common causes: a missing timestamp, a nested binary not signed with the
   hardened runtime, or the `com.apple.security.get-task-allow` entitlement.
4. Staple the ticket to the app, so Gatekeeper accepts it offline, and check it:

   ```sh
   xcrun stapler staple build/Limits.app
   xcrun stapler validate build/Limits.app
   spctl --assess --type execute --verbose build/Limits.app   # source=Notarized Developer ID
   ```

5. Build the DMG from the stapled app, sign the DMG with the same identity,
   notarize and staple it too, then attach it to the GitHub Release and update
   the Homebrew cask's version and `sha256`:

   ```sh
   hdiutil create -volname Limits -srcfolder build/Limits.app -ov -format UDZO build/Limits.dmg
   codesign --sign "Developer ID Application: Jane Doe (TEAMID1234)" --timestamp build/Limits.dmg
   xcrun notarytool submit build/Limits.dmg --keychain-profile limits-notary --wait
   xcrun stapler staple build/Limits.dmg
   shasum -a 256 build/Limits.dmg
   ```
