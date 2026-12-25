# Signing and distribution

`./build.sh` signs ad hoc: enough to run on the Mac that built it. Signing for other Macs needs a paid Apple Developer account. **The steps below have not been carried out for this project.**

## Developer ID and notarization

1. Create a *Developer ID Application* certificate in Xcode › Settings › Accounts, and build with it:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
   ```

2. Store your notarization credentials once. The command asks for them.

   ```bash
   xcrun notarytool store-credentials snowdesk
   ```

3. Submit, and attach the ticket:

   ```bash
   ditto -c -k --keepParent dist/SnowDesk.app dist/SnowDesk.zip
   ```

   ```bash
   xcrun notarytool submit dist/SnowDesk.zip --keychain-profile snowdesk --wait
   ```

   ```bash
   xcrun stapler staple dist/SnowDesk.app
   ```

4. Check it, then zip the application again for distribution:

   ```bash
   spctl --assess --type execute --verbose dist/SnowDesk.app
   ```

The Release configuration already uses the hardened runtime and needs no exceptions. Debug turns it off, because an ad-hoc signed test bundle could not be loaded otherwise.

Change the bundle identifier `app.snowdesk.SnowDesk` in the project to one you own first.

## Accessibility and rebuilding

macOS ties the Accessibility permission to the signature. An ad-hoc signature changes with every build, so after rebuilding you may have to remove SnowDesk from the Accessibility list and add it again. A real certificate avoids this.

## App Sandbox and the Mac App Store

SnowDesk is not sandboxed. The Accessibility features (instant window events and snow on the Dock) are not available to sandboxed applications. A store version would have to drop them and be tested in the sandbox, which has not been done.

## API limits

- macOS offers no public way to put snow *between* two windows. The overlay lies above all windows, and hidden parts are masked.
- macOS does not announce window moves of other applications without Accessibility, hence the polling.
- The Dock's frame is available only through Accessibility.
- System surfaces such as Mission Control and the login screen belong to macOS; SnowDesk does not draw in them on purpose.
- Global shortcuts use the Carbon hot key API. It is old but public, and needs no permission.
