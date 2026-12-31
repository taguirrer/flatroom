# Making a release

`scripts/release.sh` makes what others download and publishes nothing. There is no Apple Developer ID yet, so it is signed with this Mac's own certificate, "Flatroom Dev", and not notarized: macOS blocks it the first time and each person allows it by hand. After that it updates itself.

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Flatroom-Info.plist` and commit. Updates are told apart by `CFBundleVersion`, so it has to grow each time; the script checks it against the last tag.
2. Make it, from an up-to-date `main`:

```bash
scripts/release.sh
```

3. Try the disk image it leaves in `build/dist`.
4. Tag that commit, and publish the three files together (here, 0.2.0):

```bash
git tag -a v0.2.0 -m "Flatroom 0.2.0" && git push origin v0.2.0
```

```bash
gh release create v0.2.0 --title "Flatroom 0.2.0" --notes-file notes.md build/dist/Flatroom-0.2.0.dmg build/dist/Flatroom-0.2.0.dmg.sha256 build/dist/appcast.xml
```

**Publishing is what updates everyone**, without asking them: each copy reads the `appcast.xml` of the latest release once a day. So:

- **Every release needs its `appcast.xml`**, even one meant for Homebrew. Without it, the copies out there can't check for updates until the next one that has it.
- A pre-release isn't "the latest": nobody is updated to it.
- Always make them on the same Mac. To macOS an app signed with another certificate is another app, and it asks for the permissions again.

Keep `build/dist/Flatroom.dSYM` to read crash reports of that version.

## Once, before the first one

Make the key updates are signed with. It isn't the certificate: it is what the copies out there check before they install anything. The first command keeps the private half in the keychain, the second writes the public one where the build looks for it:

```bash
$(find .build/artifacts -path '*/Sparkle/bin/generate_keys' | head -1) --account flatroom
```

```bash
$(find .build/artifacts -path '*/Sparkle/bin/generate_keys' | head -1) --account flatroom -p > Resources/update-key.pub
```

Commit `Resources/update-key.pub`. Export the private half and keep it somewhere safe, out of the repository:

```bash
$(find .build/artifacts -path '*/Sparkle/bin/generate_keys' | head -1) --account flatroom -x ~/flatroom-update.key
```

**If it is lost, the copies already installed can never be updated**, and whoever has it can sign an update for them.

## Trying updates

`scripts/test-update.sh` makes two versions with a key of its own, serves the newer from this Mac and checks that the older becomes it. With `quiet` it waits for a minute of silence instead of quitting; with `tampered` it checks that a changed download is refused.

## How a copy updates itself

`Sources/Flatroom/Updater.swift`, with [Sparkle](https://sparkle-project.org). It checks once a day and downloads in the background. Installing restarts Flatroom, which leaves the sound uncorrected for a moment, so it waits until no other app has had an output running for a minute (a call has one) and neither the panel nor the window is open. Quitting installs it too.

The address of the updates and the public key are only in the `Info.plist` of builds made with `--release`. Without them there are no updates and no card in Settings: that is how builds from source and Homebrew's stay as they are.

## Homebrew

The formula in `taguirrer/homebrew-tap` builds from source. From the first version with this updater, the program needs `Sparkle.framework` inside the app, **or it doesn't open**. `scripts/build-app.sh` puts it there, with the icon and Sparkle's license, so the formula has to call it instead of putting the app together itself:

```ruby
  preserve_rpath  # or Homebrew rewrites Sparkle inside the app and breaks its signature

  def install
    ENV["SWIFT_BUILD_FLAGS"] = "--disable-sandbox"
    system "scripts/build-app.sh"
    prefix.install "build/Flatroom.app"
  end
```

SwiftPM downloads Sparkle while building, checked against the checksum in `Package.swift`. Change the formula together with its `url` and `sha256`: the versions before don't have this script's flags.

Keep the formula for now. A cask of the disk image, with `auto_updates true`, would keep the permissions across updates, but macOS would block what `brew install` leaves until it is allowed by hand. Once releases are notarized the cask is better in everything and should replace it.

## With a Developer ID

Sign with it and the hardened runtime, check that capturing audio still works under it (it may need an entitlement), notarize and staple (Musita's `scripts/release.sh` does it), and keep the same update key so that the copies out there take it. The signature changes, so macOS asks for the permissions once more.
