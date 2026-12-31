# PeopleFace

Android app (Kotlin, Jetpack Compose) to remember people's names, and an iOS app (Swift, SwiftUI) in
`ios/`, which is being built in the milestones of `ios/PLAN.md`. `README.md` is for people who use
the project; keep build details here.

The `personal-rules` plugin supplies the general rules (worktrees, commits, merging by stage,
releases, changelog). This file holds only what is specific to this repository.

## Commands

- `./gradlew assembleDebug`: build the debug APK.
- `./gradlew testDebugUnitTest lintDebug assembleDebug`: what CI runs. Run it before calling a
  change done.
- `./gradlew assembleRelease -PappVersion=X.Y.Z`: a release APK with that version; signed only when
  the `peopleface.signing.*` Gradle properties are set (see `README.md`, "Signing").
- `ios/build.sh [X.Y.Z]`: what CI runs for iOS, on a Mac with Xcode: tests Core, then builds the app
  for the simulator without signing. Run it before calling an iOS change done.
- `swift test --package-path ios/Core`: only the Core tests.
- `./gradlew bundleRelease -PappVersion=X.Y.Z`: the bundle for Google Play, signed like the APK.
- To run on an iPhone, write `DEVELOPMENT_TEAM = <your Team ID>` in `ios/Local.xcconfig` (gitignored),
  then run the app from Xcode.
- An app built by `ios/build.sh` has no App Group, so its share extension only shows an error. To try sharing in the
  simulator, run the app from Xcode, or use `xcodebuild` with `CODE_SIGN_IDENTITY=-` and without
  `CODE_SIGNING_ALLOWED=NO`.

## Layout

- `app/src/main/java/com/rrgmc/peopleface/`: `data/` (Room database, repository, backup),
  `share/` (PDF of a group), `image/` (face detection, cropping), `ui/` (Compose screens).
- `ios/PLAN.md`: plan for the iOS app and the file formats both apps must share.
- `ios/PeopleFace/`: SwiftUI screens, String Catalog, assets. `ios/PeopleFace.xcodeproj` uses
  synchronized folders: add a file to the folder, and do not edit the project for it.
- `ios/ShareExtension/`: receives pictures from other apps. It has little memory: never decode a picture in it, and
  link only `PictureInbox` of Core.
- `ios/Core/`: Swift package with data, sharing and image code. It never imports UIKit or SwiftUI.
- `ios/App.xcconfig`: bundle identifier, version default and signing setup.
- `ios/Info.plist`: only the type of the group files; Xcode adds the rest from the build settings.
- `testdata/`: sample files every app must read the same way; `testdata/README.md` says how to change them.
- `app/schemas/`: exported Room schemas, read by `MigrationTest`; commit the new one with every
  database version.
- `docs/`: the website, served by GitHub Pages from `master` as is (no build; every file in it is
  public). Plain HTML in `index.html`; it loads nothing from other sites.
- `docs/privacy.html`, `docs/privacy-pt-BR.html`: the privacy policy, linked from the app and Google Play. Keep both in
  step with what the app stores and sends.
- `play/`: texts, pictures and form answers for Google Play; see `play/README.md`.
- `docs/screenshots/`: README and website screenshots of made-up demo data.

## Rules

- Release: push a tag `vX.Y.Z` on master; `.github/workflows/release.yml` checks it, waits for the
  full CI, builds the signed APK and publishes the release. The version comes only from the tag, for
  both apps; the release publishes no iOS file.
- Database changes: bump the Room version and add a migration plus a `MigrationTest` case, and a
  sample of the new version in `testdata/`; users keep their data across updates.
- Group files (`data/GroupFile.kt`) travel between app versions: new fields must be optional when read;
  raise `FORMAT_VERSION` only if older apps would misread the file.
- Both apps: change the database version or the group file format in the Android and the iOS app in the
  same pull request. A new database version also needs `Schema.swift` and `Migrations.swift` in
  `ios/Core/Sources/PeopleFaceCore/Data/`, and a rewritten `testdata/ios/backup.db` (see
  `testdata/README.md`).
- iOS: before writing or changing Swift code, read the
  [Swift guide](https://github.com/RangelReale/personal-ai-shared/blob/master/app-guides/swift.md).
  Add a lesson that other Swift apps can use there, in the same change.
- iOS project: edit `PeopleFace.xcodeproj` directly or in Xcode; nothing generates it. Keep its format
  readable by the default Xcode of the CI runner (`macos-26`). Never commit a signing team: if Xcode
  writes `DEVELOPMENT_TEAM` into the project, remove it.
- iOS strings: give every text in `Localizable.xcstrings` a `pt-BR` translation, with the wording of
  the Android app.
- Strings: keep `values/strings.xml` and `values-pt-rBR/strings.xml` in step in the same change.
- Test data uses invented names only.
