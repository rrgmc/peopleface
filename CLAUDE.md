# PeopleFace

Android app (Kotlin, Jetpack Compose) to remember people's names. `README.md` is for people who use
the project; keep build details here.

The `personal-rules` plugin supplies the general rules (worktrees, commits, merging by stage,
releases, changelog). This file holds only what is specific to this repository.

## Commands

- `./gradlew assembleDebug`: build the debug APK.
- `./gradlew testDebugUnitTest lintDebug assembleDebug`: what CI runs. Run it before calling a
  change done.
- `./gradlew assembleRelease -PappVersion=X.Y.Z`: a release APK with that version; signed only when
  the `peopleface.signing.*` Gradle properties are set (see `README.md`, "Signing").

## Layout

- `app/src/main/java/com/rrgmc/peopleface/`: `data/` (Room database, repository, backup),
  `share/` (PDF of a group), `image/` (face detection, cropping), `ui/` (Compose screens).
- `ios/PLAN.md`: plan for the iOS app (not built yet) and the file formats both apps must share.
- `testdata/`: sample files every app must read the same way; `testdata/README.md` says how to change them.
- `app/schemas/`: exported Room schemas, read by `MigrationTest`; commit the new one with every
  database version.
- `docs/`: the website, served by GitHub Pages from `master` as is (no build; every file in it is
  public). Plain HTML in `index.html`; it loads nothing from other sites.
- `docs/screenshots/`: README and website screenshots of made-up demo data.

## Rules

- Release: push a tag `vX.Y.Z` on master; `.github/workflows/release.yml` checks it, waits for the
  full CI, builds the signed APK and publishes the release. The version comes only from the tag.
- Database changes: bump the Room version and add a migration plus a `MigrationTest` case, and a
  sample of the new version in `testdata/`; users keep their data across updates.
- Group files (`data/GroupFile.kt`) travel between app versions: new fields must be optional when read;
  raise `FORMAT_VERSION` only if older apps would misread the file.
- Strings: keep `values/strings.xml` and `values-pt-rBR/strings.xml` in step in the same change.
- Test data uses invented names only.
