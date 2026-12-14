# Releasing

Releases are cut on this Mac, never in CI: notarising needs the Developer ID certificate and the
`notarytool` keychain profile, which only exist here.

```bash
make release V=1.0.1          # dry run: build, sign, notarise, verify; tags and publishes nothing
scripts/release.sh 1.0.1      # the real thing
scripts/release.sh 1.0.1 --notes NOTES.md   # custom notes (default: generated from commits)
```

The script stops before building on a dirty tree, an existing tag, a missing Developer ID or a
notarytool profile that doesn't answer. It then sets the version in `Resources/Info.plist`, runs the
tests, builds, checks the binary for build-machine paths, launches a copy as a smoke test, then
notarises and staples the app, builds `dist/Assemble-<ver>.dmg`, and signs, notarises and staples that.
It publishes only if Gatekeeper accepts both the image and the app inside it as
`Notarized Developer ID`. Then it commits the version bump, pushes, tags `v<ver>` and creates the
GitHub release with the DMG attached.

If notarytool returns **403 "required agreement is missing or has expired"**, the Apple developer
account needs the new agreement accepted at developer.apple.com. Nothing is wrong with the build.

## Self-update

Installed copies find new releases through `https://api.github.com/repos/<AssembleUpdateRepo>/releases/latest`
and download the attached `.dmg`. Every release must therefore keep **one .dmg asset**, keep the app inside
named `Assemble.app`, and stay signed by the same Developer ID team. The repo must be public, or the API
returns 404 and installed copies never see an update.

## Checking a release as a downloader

```bash
gh release download v1.0.1 -p '*.dmg'
xattr -w com.apple.quarantine "0083;00000000;Safari;" Assemble-1.0.1.dmg
spctl -a -vvv -t open --context context:primary-signature Assemble-1.0.1.dmg
```
