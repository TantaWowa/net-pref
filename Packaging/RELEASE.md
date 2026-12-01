# Publish a Mac release

GitHub Actions runs the Swift tests on each pull request and push to main. It builds a universal macOS app and stores it as the `netpref-macos` artifact. The signing Mac downloads that artifact, verifies GitHub's digest, signs the app with Developer ID and submits it to Apple. It staples the notarization ticket and publishes a ZIP, SHA-256 checksum and signed Sparkle feed together in a GitHub release.

1. Increment both version fields in `Packaging/Info.plist`. Push the release commit to main and wait for **Build Mac app** to pass.
2. On the signing Mac, check out that commit. Set `SIGN_IDENTITY` to the Developer ID Application identity and `SPARKLE_KEY_FILE` to the private Ed25519 key file matching `SUPublicEDKey`. Keep a secure backup of that key.
3. Set `NOTARY_PROFILE` to an existing notarytool Keychain profile, or set `NOTARY_KEY_ID`, `NOTARY_ISSUER` and `NOTARY_KEY_PATH` for a team API key.
4. Run `make publish` with a GitHub account that can create releases. Set `GH_BIN` to select a GitHub CLI wrapper. A retry can complete a draft for the same commit. A published version is final.
5. Open the previous version, click **Check for Updates**, then **Install and Relaunch**. Check the installed version and preferences. The feed lives at the latest release's `appcast.xml` URL.

To generate a signing key for an independent fork, use Sparkle's `generate_keys` tool, set the fork's public key and feed URL in the plist, and export the private key to a protected file on the signing Mac. Forks must also change the repository in the publisher.
