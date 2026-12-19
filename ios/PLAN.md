# iOS app plan

A native iOS version of PeopleFace in Swift and SwiftUI, in this folder. It shares no code with the
Android app. It shares two **file formats**, and those are the contract between the apps:

| File | What it is | Use |
|---|---|---|
| Group file (`.peopleface`) | One group: a zip with JSON and pictures | Share a group between any two phones; added as a new group |
| Database (`peopleface.db`) | Everything, as one SQLite file | Backup, and moving to another phone; replaces everything |

Status: nothing is built yet.

> **Depends on "Share group" for Android**, which was still being written (uncommitted, no PDF or
> screens yet) when this plan was made on 2026-12-19. What this plan says about the group file
> describes that draft. Before M2, compare it with `GroupFile.kt` and `GroupSharing.kt` on `master`;
> the merged code wins.

## Decisions

Proposed, to confirm before M1:

| Decision | Proposal | Why |
|---|---|---|
| Minimum iOS | 18 | Runs on every iPhone that iOS 17 does, and has the Swift version of Vision |
| Devices | iPhone only at first | iPads still run it, in an iPhone-size window; an iPad layout can come later |
| Version | The same `vX.Y.Z` tag as Android | One repository, one version, one changelog |
| Distribution | From Xcode onto your own iPhone at first | TestFlight and the App Store need the paid Apple developer program |

Settled by what the app already is:

- **SQLite through [GRDB](https://github.com/groue/GRDB.swift), not SwiftData.** SwiftData owns its
  schema, so it could not open the Android database.
- **Everything stays on the phone.** No network code, accounts, analytics or iCloud sync.
- **The same features and words**, in English and Brazilian Portuguese, but iOS controls: swipe back,
  sheets, the system share sheet. It does not imitate Material Design.

## Layout

```
ios/
  PeopleFace.xcodeproj    the app; synchronized folders, so adding a file does not edit the project
  PeopleFace/             SwiftUI screens, String Catalog, assets
  Core/                   Swift package without UIKit or SwiftUI, tested with `swift test` on the Mac
    Sources/PeopleFaceCore/
      Data/               records, queries, migrations, backup
      Sharing/            group file reader and writer
      Image/              crop maths, decoding, JPEG output, face detection
  build.sh                tests Core, then builds the app for the simulator without signing
testdata/                 sample files both apps test against (invented names, drawn faces)
```

Dependencies: GRDB, and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) for the group file
(iOS has no public zip reader). Pin both to exact versions.

The signing team goes in a gitignored `ios/Local.xcconfig`, never in the project file.

## Contract 1: the group file

The normal way to exchange data between an iPhone and an Android phone.

- Extension `peopleface`. A zip with `group.json`, optional `icon.jpg`, and `photos/N.jpg` with
  `thumbs/N.jpg` for each photo number N.
- `group.json`: `format` (`"peopleface-group"`), `version` (1), `name`, `notes`, `icon` (boolean),
  `tags` (`name`, `color`), `families` (`name`, `notes`, optional `tag`, `people`). A person has `name`,
  `role` (`ADULT` or `CHILD`), `notes`, `placeholder`, `photos` (numbers) and optional `thumbnail`.
- `tag` is a position in `tags`; `thumbnail` is one of the person's `photos`.
- Only `tag` and `thumbnail` may be missing. Always write every other key, with `""` or `[]` when empty.
- `color` is ARGB as a **signed** 32-bit integer: opaque colors are negative.
- A `version` above 1 means "update the app", which is a different message from "not a PeopleFace group".
- The file comes from someone else. Check everything, and add the group in one transaction: all or
  nothing. Read entries only by the expected names; never extract the zip to disk.

Enforce the same limits as Android, when reading and when writing:

| What | Limit |
|---|---|
| Photo | 1 MB, 512 × 512 px |
| Thumbnail or icon | 256 KB, 512 × 512 px |
| `group.json` | 16 MB |
| One text | 100,000 UTF-16 units (`utf16.count`, not `count`) |
| Photos | 10,000 |
| Whole file | 500 MB |

Behaviour to keep: notes are left out unless the sender includes them; a reminder that faces are
being shared comes first; receiving the same group twice makes a second copy.

## Contract 2: the database

- The schema is Room's exported `app/schemas/com.rrgmc.peopleface.data.db.AppDatabase/<version>.json`,
  now version 6. Create new databases from its `createSql` statements **and** its `setupQueries`: they
  write the identity hash Room checks when Android opens the file.
- **The version is `PRAGMA user_version`.** Do not use GRDB's `DatabaseMigrator`: it records
  migrations in a table of its own, which an Android file lacks, so it would run them all again. Write the
  migrations (1 to 6) as Swift functions that step `user_version`, with the same SQL as
  `AppDatabase.kt`, and update the identity hash after them.
- Use a GRDB `DatabaseQueue` without WAL, so the one file is always complete, as on Android.
- Times are milliseconds since 1970. `role` is `ADULT` or `CHILD`. `color` is signed ARGB. Write `''`
  to the unused `role_label`.
- Import checks what `BackupManager.kt` checks (SQLite header, the four tables, version not newer than
  known), on a copy, before replacing anything. Then migrate, reopen and go back to the first screen;
  unlike Android, no restart is needed.

**From then on, every database version changes both apps in the same pull request**, as must every
group file format change. Until iOS supports the new version, backups from Android will not open there.

## What maps to what

| Android | iOS | Watch out for |
|---|---|---|
| `Repository`, Room flows | GRDB queries, `ValueObservation` | Keep the SQL of `Daos.kt` |
| `NameOrder`, `normalizeForSearch` | `String` comparison and folding that ignore case and accents | Port the tests too |
| `FaceDetector` (ML Kit) | Vision face rectangles | Coordinates are 0 to 1 from the **bottom** left. Boxes differ from ML Kit's, so retune `FACE_SCALE` and `DOWN_SHIFT` on real photos |
| `CropMath`, `ViewZoom` | Direct ports | Port `CropMathTest` and `ViewZoomTest` with the same numbers |
| `ImageUtils` | ImageIO and Core Graphics | Apply the photo's orientation. Avoid `UIGraphicsImageRenderer` defaults: at 3x, a 512 point image has 1536 pixels and Android rejects it |
| Gallery, files, camera | `PhotosPicker`, `fileImporter`, `UIImagePickerController` | Only the camera needs a permission text. Up to 10 pictures at once |
| `RecentPhotos` | Files in Application Support | Exclude them from the device backup, as Android does |
| Face size preference | `UserDefaults` | Not part of the database |
| `strings.xml` (en, pt-BR) | `Localizable.xcstrings` | Reuse the translations; reword "Drive, Dropbox" and "restart" texts |
| Quick Share | AirDrop | iPhone to iPhone. Between iPhone and Android: WhatsApp, email, or a cloud drive |
| Pictures shared into the app | Share extension | A separate process with little memory; see M6 |

## Milestones

Each one is a pull request (or a few) that leaves a working app, checked on a real iPhone where it
says so.

### M0: shared test data (Android side, after "Share group" is merged)

- A small invented group as `testdata/sample.peopleface`, and one database per schema version in
  `testdata/db/`. Cover a tag, a placeholder name, accents, an icon, a person without photos, and a
  person with two photos whose thumbnail is the second.
- Android tests that read them.

Done when the Android tests pass against the files. This step needs no Mac.

### M1: project, database and backup

- The project, the Core package, `build.sh`, and the CI job (see below).
- Schema, migrations, queries, backup export and import, and a plain list of groups.

Done when every database in `testdata/db/` opens with the right content, a backup made on iOS
passes an Android test, and a real Android backup opens on the iPhone.

### M2: browse, and receive a group

- Groups, group, family and person screens, read-only, with tags, placeholder names and face sizes.
- Open a `.peopleface` file: preview ("Club A, 32 people"), then add it as a new group. Declare the file
  type so AirDrop, Files and WhatsApp offer PeopleFace, plus an "Import group" button as fallback.

This comes before editing because it already makes the app useful at an event: an iPhone owner can
receive a group from an Android phone.

Done when a group sent from Android through WhatsApp opens on a real iPhone.

### M3: edit, and send a group

- Add, edit and delete groups, families, people and tags; add several people at once; drag families
  into order; one-person families together under Individuals.
- Share group: the group file and the PDF of faces and names, with the same choices and reminder as
  Android.

Done when a group written by iOS passes an Android test and opens on a real Android phone.

### M4: photos and cropping

The largest milestone, and the one to try most on a real phone.

- Photo sources and recent photos.
- The crop screen: tap a face, drag the square or a corner, pinch to zoom, pan, previous and next face.
- Its four uses: one person, a family, a group (with name search), and a group icon (no detection).
- Several pictures in a row, and the question before leaving unsaved faces.

SwiftUI gestures may not tell one-finger and two-finger drags apart well enough. If so, use UIKit gesture
recognizers for the canvas only. Keep face detection behind a protocol, so tests and the simulator
can use fixed boxes.

Done when faces from a real group photo can be assigned to a whole family, and the crops look like
Android's.

### M5: search and quiz

- Search over names, families, groups, tags and notes, leaving out placeholder names.
- Quiz with multiple choice and flashcards, per group or over all groups.
- Settings and About.

After this the app does everything the Android app does, except receive pictures from other apps.

### M6: receive pictures from other apps

- A share extension that copies up to 10 pictures into a folder shared with the app (an App Group).
  The app then asks for the group and opens the crop screen.
- An extension cannot reliably open its app, so it ends with "Open PeopleFace to continue".

### M7: release

- App icon, README, website, and a decision on TestFlight or the App Store.
- The App Store would also need a privacy policy, store texts and screenshots with invented people.

## CI

In M1, following the `personal-rules` conventions for an iOS component:

- `.github/personal-rules.yml`: add `- name: ios`, `language: ios`, `path: ios` to `components`.
- `ci.yml`: add `ios: ios` to `components`, and the `ios` job (a macOS runner that runs `ios/build.sh`)
  to the `needs` of `ci-result`.
- `ci.yml`: add `ios: app/schemas testdata` to `platforms`. A schema or sample change then tests both
  apps, while pull requests with other Android changes do not start a macOS runner.
- The release workflow builds the app without signing, so a tag that breaks iOS is not published.

Add the iOS commands and rules to `CLAUDE.md` in the same pull request.

## Risks

| Risk | What to do |
|---|---|
| WhatsApp on iOS may not offer PeopleFace for a `.peopleface` file | Try it on a real iPhone at the start of M2; the Import button and Files are the fallback |
| The two apps drift apart in format | Shared `testdata/`, and CI for both apps when it or the schemas change |
| Vision finds fewer or other faces than ML Kit in large group photos | Compare both on the same photos early in M4 |
| Vision may not work in the simulator | Check face detection on a real iPhone |
| Apps signed with a free Apple account stop opening after 7 days | Fine while developing; join the paid program before giving the app to anyone |
