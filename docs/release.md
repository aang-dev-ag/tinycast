# Release

How a build reaches a user. The local development loop is in [development.md](development.md);
the signing identity itself is in [signing.md](signing.md).

## Packaging a DMG locally

```sh
./Scripts/build-dmg.sh            # -> build/Tinycast-<version>.dmg (version from the app bundle)
./Scripts/build-dmg.sh 0.5.7      # -> build/Tinycast-0.5.7.dmg
```

It builds a Release `Tinycast.app` signed with `Tinycast Self-Signed` and packs it with
`Scripts/make-dmg.sh`, which CI uses too. Official per-channel releases are built by CI, below.

The DMG opens as a styled install window: the Applications folder on the left, the app on the right
and an arrow between them. `make-dmg.sh` mounts a writable image, and `Scripts/dmg-layout.swift`
draws the background and writes the volume's `.DS_Store` directly, so packaging never scripts
Finder and runs the same on a headless runner. Finder picks the label colour from the pixels behind
each name, so the light pills under the labels make it draw dark text. The `.DS_Store` bookmark to
the background names the image's own volume, so the layout must happen on the mounted image, not
on the staging folder.

## Signing & Gatekeeper

Every build here, CI releases included, is signed with `Tinycast Self-Signed` and never notarized:
the Developer ID and notary key belong to the upstream account. macOS therefore quarantines a
downloaded DMG. The Homebrew cask clears that flag in `postflight`, so brew users never see it;
direct downloaders run `xattr -dr com.apple.quarantine "…/Tinycast.app"` once. Full details in
[signing.md](signing.md).

## How the in-app updater consumes a release

Every release publishes two assets from one build: `Tinycast-<version>.dmg`, which people download by
hand and which the cask installs, and `Tinycast-<version>.zip`, which the in-app updater installs. The
zip is produced with `ditto -c -k --keepParent --sequesterRsrc` — the only zip that leaves the code
signature verifiable, which matters because the updater refuses any bundle it cannot prove is ours.
No `.sig` is published: a self-signed build has no release key to verify one against, so the updater
matches the running copy's designated requirement instead ([signing.md](signing.md#update-trust)).

Both channels ship an arm64 build only, and the unmodified updater picks the thin zip on Apple
silicon. An Intel Mac is offered nothing, which is the honest answer: this fork has no x86_64 slice
and a thin build would install and then refuse to launch.

Three things a release must keep true, or the updater skips it:

- **It carries a `Tinycast-<version>.zip` asset this Mac can run.** A DMG-only release is not
  installable and is not offered.
- **The tag parses as `vMAJOR.MINOR.PATCH` or `vMAJOR.MINOR.PATCH-beta.N`,** and agrees with the
  `prerelease` flag. A tag of any other shape is treated as mis-published and skipped.
- **It is not a draft.**

**Both casks declare `auto_updates true`.** That is Homebrew's flag for an app that manages its own
version, and it is what keeps `brew update && brew upgrade` from fighting an app that updated itself:
brew never reports Tinycast outdated, never re-downloads it, and never rolls a self-updated copy back.
Removing that line would reintroduce exactly those three problems. See
[features/updates.md](features/updates.md).

## Pull request review

There is no CI workflow and no automated reviewer, so the whole bar in
[testing.md](testing.md#definition-of-done) is run locally before a PR is opened.

## Releasing

`.github/workflows/release.yml` builds and publishes a DMG from GitHub Actions, no local machine
needed. Run it from the **personal-fork** branch (`Release` → **Use workflow from** →
`personal-fork` → **Run workflow**) — the workflow refuses any other branch — and pick:

- **channel**: `beta` or `stable`. Each builds a distinct app (`Tinycast Beta.app` / `Tinycast.app`)
  with its own bundle id, alongside the local `Tinycast Dev.app`. Beta gets an auto-incrementing
  `-beta.N` suffix (`N` = the Actions run number) so re-running never collides; stable ships the
  version as-is.
- **version**: base semver, e.g. `0.2.0`.

Its first step is `Scripts/check-migrations.sh`: a migration that a stable release already shipped
stops the run until it is deleted ([migrations.md](migrations.md)). The check reads tags and history,
so the checkout fetches every commit without blobs.

It builds on an `xcode-27` runner with the newest released Xcode 27, checks the remote for an existing
tag or release before signing, and rechecks the tag before publication. It publishes a GitHub Release
tagged `v<full-version>` with a versioned DMG and zip asset, marked prerelease for beta. On success
it bumps the matching cask in the tap and announces the release on Discord. A stable run also
dispatches the Website workflow, because the site reads the latest version and the
[changelog](https://tinycast.dev/changelog/) from GitHub at build time.

The job pins `ARCHS` explicitly and checks that the app, `ClipboardTextHelper`, `FileIndexHelper` and
`Tinycast Dictation` each contain only arm64 code and target macOS 26.0. The app’s
`LSMinimumSystemVersion` must also be `26.0`.

These releases stay self-signed, so the job names no provisioning profile and passes no
`TinycastCloud` entitlements: the project's own `Tinycast/Tinycast.entitlements` apply. iCloud Sync
therefore needs the upstream Developer ID build, which this fork cannot make
([signing.md](signing.md#icloud-sync)). After `verify-signature.sh`, the job packages the DMG and zip
itself with `make-dmg.sh` and `ditto`. `Scripts/check-update-path.sh` runs first, and fails the run
unless the last release on the channel would install this build
([signing.md](signing.md#update-trust)).

Before building, the job runs `Scripts/check-cloudkit-schema.sh`, which stops the run unless the
channel's container has every field of `Config/CloudKit/schema.ckdb` in Production. A Developer ID
build reaches only Production, where a missing field fails every save. The check needs a
`CLOUDKIT_MANAGEMENT_TOKEN` repo secret; without one the step logs a warning and skips, so a
self-signed fork release still publishes. `cktool` can't write Production, so a schema change ships in
two steps before the release: `./Scripts/deploy-cloudkit-schema.sh iCloud.<bundle id>` imports it
into Development, then **Deploy Schema Changes** in the CloudKit Console takes it to Production
([icloud-sync.md](features/icloud-sync.md#cloudkit)).

Channel builds set `TINYCAST_PRODUCT_NAME` and `TINYCAST_BUNDLE_IDENTIFIER`. Only the app target uses
the channel name. A global `PRODUCT_NAME` override makes both Swift packages emit the same object file.
The Dictation helper derives its own identifier with a `.dictation` suffix. Signature verification
checks that its bundle and signing identifiers agree and remain distinct from the main app.

### Release notes

`Scripts/release-notes.sh` composes the release body, and CI runs it just before `gh release create`.
It is safe to run by hand against any tag; it only reads:

```sh
CHANNEL=beta TAG=v0.9.13-beta.61 ./Scripts/release-notes.sh /tmp/body.md /tmp/discord.md
```

The changelog itself comes from GitHub's own release-notes API, which lists every merged PR with its
author and number, so contributors are credited without anyone maintaining a `CHANGELOG.md`, and
without Conventional Commits. **Nothing is ever committed to this repo**: the tag is created
server-side by `gh release create`, and no release, bot or version-bump commit exists.

Two details the script exists for:

- **The previous tag is picked per channel.** Beta and stable tags interleave on `main` (the same
  commit can carry both), so "the previous release" is only ever right within one channel. A stable
  release therefore spans every beta since the last stable.
- **The body is split by `<!-- tinycast:install -->`.** Everything above it is the changelog;
  everything below is the install text, which only a download page needs. The website's changelog
  cuts at that marker in `website/src/lib/changelog.ts`. Full PR URLs are shortened to `#304`, which
  still autolinks on the web.

The Discord announcement carries the same changelog, truncated to fit Discord's component limit, and
pings `@everyone`.

### Homebrew tap automation

Each job's final step rewrites the `version` + `sha256` of its cask (`tinycast` or `tinycast@beta`)
in the [`homebrew-personal`](https://github.com/aang-dev-ag/homebrew-personal) tap and pushes. It
needs a `HOMEBREW_TAP_TOKEN` repo secret — a fine-grained PAT with **Contents: read/write** on the
tap repo. Without the secret the step logs a warning and skips; the release still publishes. The
`sed` is anchored to `^  version` / `^  sha256`, so a cask's two-space indent on those lines is
load-bearing.
