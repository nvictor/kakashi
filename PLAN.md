# Plan

- [ ] Remove the "Install Provisioning Profile" step from `.github/workflows/macos-release.yml`.
- [ ] Remove the `rm -f .../Kakashi.provisionprofile` cleanup line from the release workflow.
- [ ] Remove the `provisioningProfiles` dictionary from `Kakashi/Configuration/ExportOptions.plist` while keeping `signingStyle` set to `manual`.
- [ ] Tag a release and verify that archiving, export, and notarization succeed without a provisioning profile.
- [ ] Verify that the app launches from the release DMG.
- [ ] Verify that Sparkle updates the previous version.
- [ ] Delete the `KAKASHI_PROVISIONING_PROFILE` GitHub secret after the release checks pass.
- [ ] Optionally delete the Kakashi provisioning profile in the Apple Developer portal.
- [ ] Optionally migrate to the shared `macos-releases/templates/release.yml` with secrets synced from `macos-secrets`.
