# Maintaining Grably

How to build, release and recover Grably, for picking the project up again later.

## Where things are

| What | Where |
|---|---|
| Code | `~/Developer/Grably`, pushed to https://github.com/Kolbi007/Grably |
| Original project | remote `upstream` (jsattler/BetterCapture) |
| Installed app | `/Applications/Grably.app`, bundle ID `io.github.kolbi007.Grably` |
| Recordings | `~/Movies/Grably` unless changed in Settings |

## Build and install

```bash
SIGN_IDENTITY="Grably Signing" scripts/build-local.sh
```

Builds a universal Release app, installs it in `/Applications` and opens it. Without
`SIGN_IDENTITY` it is signed ad hoc, and macOS asks for Screen Recording and Microphone
permission again after every build.

## Release a new version

1. Commit your changes.
2. Write release notes in a Markdown file.
3. Run:

   ```bash
   scripts/release.sh 1.3 notes.md
   ```

This raises the version and build number, builds, signs the update feed, commits, pushes
and creates the GitHub release. Installed copies are offered the update automatically.

## Secrets: back these up

Both are in the login keychain. If either is lost, existing users can't be updated smoothly.

| Secret | Used for | If lost |
|---|---|---|
| Certificate "Grably Signing" (with its private key) | Signing the app | Users must grant permissions again after updating |
| Sparkle key, account "grably" | Signing updates | Installed copies can never be updated; users must download again |

To back up:

- Certificate: Keychain Access → My Certificates → right-click "Grably Signing" → Export → `.p12` with a password.
- Sparkle key: `~/Library/Caches/grably-build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account grably -x grably-sparkle.key`

Keep both files in a password manager or other safe place, never in the repository. To
restore on a new Mac: double-click the `.p12`, then `generate_keys --account grably -f grably-sparkle.key`.

The Sparkle tools appear in `~/Library/Caches/grably-build` after the first build.

## Licensing

- Grably's own code: FSL-1.1-MIT (`LICENSES/FSL-1.1-MIT.md`), © Kolbi007.
- Code from BetterCapture, up to upstream commit `319a23d`: MIT (`LICENSES/MIT-BetterCapture.txt`).
- New source files start with the Grably copyright line. Keep the attribution to BetterCapture
  in `LICENSE.md`, `README.md`, `THIRD_PARTY_NOTICES.md` and Settings → About.

## Pulling changes from BetterCapture

```bash
git fetch upstream
git merge upstream/main
```

Expect conflicts wherever files were renamed, and rename "BetterCapture" to "Grably" in what comes in.

## Not done yet

- Notarization, which needs an Apple Developer account ($99/year). Until then, first launch
  needs System Settings → Privacy & Security → Open Anyway.
- Features not yet tried in the running app: the markup editor, scrolling screenshots, pin to
  screen, split into parts, dragging the latest capture out of the menu, audio-only shortcut (⌘⇧8),
  audio from one app, click highlights and keyboard shortcut overlay, and transcription.
