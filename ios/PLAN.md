# iOS app plan

A native iOS version of PeopleFace in Swift and SwiftUI, in this folder. It shares no code with the
Android app. It shares two **file formats**, and those are the contract between the apps:

| File | What it is | Use |
|---|---|---|
| Group file (`.peopleface`) | One group: a zip with JSON and pictures | Share a group between any two phones; added as a new group |
| Database (`peopleface.db`) | Everything, as one SQLite file | Backup, and moving to another phone; replaces everything |

Status: M0 is done. M1 to M6 are built, but the checks of M1 to M4 and M6 on real phones are still to be done. Of
M7, only the decision on distribution is left.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Minimum iOS | 17 | The owner's iPad (6th generation) stops at iPadOS 17 |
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
  ShareExtension/         receives pictures from other apps
  Info.plist              the type of the group files; build settings give the rest
  Core/                   Swift package without UIKit or SwiftUI, tested with `swift test` on the Mac
    Sources/PeopleFaceCore/
      Data/               records, queries, migrations, backup
      Sharing/            group file reader and writer
      Image/              crop maths, decoding, JPEG output, face detection
    Sources/PictureInbox/ hands shared pictures from the extension to the app; does not need the rest of Core
  build.sh                tests Core, then builds the app for the simulator without signing
  app-icon.py             draws the app icon from the Android icon; run it after changing that one
testdata/                 sample files both apps test against (see its README)
  ios/                    a backup and a group file made by the iOS code, which Android tests read
```

Dependencies: GRDB, and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) for the group file
(iOS has no public zip reader). Pin both to exact versions.

The signing team goes in a gitignored `ios/Local.xcconfig`, never in the project file.

## Contract 1: the group file

The normal way to exchange data between an iPhone and an Android phone. On Android it is written and read by
`GroupFile.kt` and `GroupSharing.kt`.

- Extension `peopleface`. A zip with `group.json`, optional `icon.jpg`, and `photos/N.jpg` with
  `thumbs/N.jpg` for each photo number N.
- `group.json`: `format` (`"peopleface-group"`), `version` (1), `name`, `notes`, `icon` (boolean),
  `tags` (`name`, `color`), `families` (`name`, `notes`, optional `tag`, `people`). A person has `name`,
  `role` (`ADULT` or `CHILD`), `notes`, `placeholder`, `photos` (numbers) and optional `thumbnail`.
- `tag` is a position in `tags`; `thumbnail` is one of the person's `photos`.
- Only `tag` and `thumbnail` may be missing. Always write every other key, with `""` or `[]` when empty.
- `color` is ARGB as a **signed** 32-bit integer: opaque colors are negative.
- Ignore unknown keys. A field added later must be optional when read, and `version` rises only when older apps
  would misread the file.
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
being shared comes first; receiving the same group twice makes a second copy, after
saying that a group with this name exists.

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
  known), on a copy, before replacing anything. It checks and migrates that copy, then replaces all rows
  in one transaction. The connection stays open, so the screens update by themselves and, unlike
  Android, no restart is needed.

**From then on, every database version changes both apps in the same pull request**, as must every
group file format change. Until iOS supports the new version, backups from Android will not open there.

## What maps to what

| Android | iOS | Watch out for |
|---|---|---|
| `Repository`, Room flows | GRDB queries, `ValueObservation` | Keep the SQL of `Daos.kt` |
| `NameOrder`, `normalizeForSearch` | `String` comparison and folding that ignore case and accents | Port the tests too |
| `FaceDetector` (ML Kit) | `VNDetectFaceRectanglesRequest` of Vision, always revision 3 | Coordinates are 0 to 1 from the **bottom** left. Boxes differ from ML Kit's, so retune `FACE_SCALE` and `DOWN_SHIFT` on real photos |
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

### M0: shared test data (done)

`testdata/` holds a group file, a backup of every database version, and what an app must show for each.
`SharedTestDataTest` reads them on Android, and fails when a database version has no sample.

### M1: project, database and backup (built, one check left)

- The project, the Core package, `build.sh`, and the CI job (see below).
- Schema, migrations, queries, backup export and import, and a plain list of groups.

Every database in `testdata/db/` opens with the content of its `.json` file, and a backup made by the iOS
code passes an Android test. Still to be checked: a real Android backup opens on a real iPhone.

### M2: browse, and receive a group (built, two checks left)

- Groups, group, family and person screens, read-only, with tags, placeholder names and face sizes.
- Open a `.peopleface` file: preview ("Club A, 32 people"), then add it as a new group. Declare the file
  type so AirDrop, Files and WhatsApp offer PeopleFace, plus "Add shared group" in the menu of the first screen as fallback.

This comes before editing because it already makes the app useful at an event: an iPhone owner can
receive a group from an Android phone.

`testdata/sample.peopleface` is added with the right content, and hostile or broken files add nothing. In the
simulator, the file opens from the Files app, with the app closed or running. Still to be checked on a real
iPhone:

- a group sent from an Android phone through WhatsApp opens in PeopleFace;
- a group file opens from AirDrop and from Files.

### M3: edit, and send a group (built, one check left)

- Add, edit and delete groups, families, people and tags; add several people at once; drag families
  into order; one-person families together under Individuals.
- Share group: the group file and the PDF of faces and names, with the same choices and reminder as
  Android. The PDF places faces as `SheetLayout.kt` does and never has notes.

Two things differ from Android to fit iOS: the children of a family are dragged into order too, without
arrow buttons, and tags open in a sheet. Group icons and the thumbnail of a person are changed in M4, with
the other photo actions; Core has the functions for them.

`testdata/ios/group.peopleface` is a group written by the iOS code, and an Android test adds it. Still to be
checked: a group sent from a real iPhone opens on a real Android phone.

### M4: photos and cropping (built, four checks left)

- Photo sources: the photo library, files, the camera and recent photos, up to 10 pictures at once.
- The crop screen: tap a face, drag the square or a corner, pinch to zoom, pan, previous and next face.
- Its four uses: one person, a family, a group (with name search), and a group icon (no detection).
- Several pictures in a row, and the question before leaving unsaved faces.
- Photos of a person can be deleted or used as the thumbnail, a group icon can be changed or removed, and
  Settings clears the recent photos.

One UIKit gesture recognizer follows all fingers on the canvas, because SwiftUI gestures do not tell how many
are down. The crop screen covers the whole screen, so no swipe can close it. Core holds the crop session, the
coordinates and the gestures (`CropSession`, `CropViewport`, `CropGesture`), so tests can use fixed faces.
In the simulator of iOS 27, Vision always fails, and the app then shows the square without faces.

Still to be checked on a real iPhone:

- face detection on real group photos, compared with Android;
- the size of the crops: `faceScale` and `downShift` still have the Android values;
- the camera;
- how smooth the canvas is with a large photo.

### M5: search and quiz (built)

- Search over names, families, groups, tags and notes, leaving out placeholder names.
- Quiz with multiple choice and flashcards, per group or over all groups.
- Settings with the database size, and About.

Some things differ from Android to fit iOS: search is a field on the first screen, not a screen of its own; a symbol
marks the right and the wrong answer besides the color; and About shows the licenses of GRDB and ZIPFoundation, as they
require. Their texts are in `PeopleFace/About/`: when you update a library, copy its `LICENSE` file again.

After this the app does everything the Android app does, except receive pictures from other apps.

### M6: receive pictures from other apps (built, four checks left)

- A share extension copies up to 10 pictures into a folder shared with the app (an App Group,
  `group.com.rrgmc.peopleface`). Of more than 10 it takes the first 10, and says so.
- An extension cannot reliably open its app, so it ends with "Open PeopleFace to continue".
- When the app becomes active, it asks for the group and opens the crop screen. The question waits for an open form
  or crop screen, as received group files do. Pictures shared at different times are asked about one after another.

The extension writes a set of pictures aside and moves it into place in one step, so the app never sees half of one.
The pictures stay there until the user chooses a group, or cancels, which deletes them. Sets that were never
answered are deleted after 7 days.

The extension copies files and never decodes them, because iOS gives it only about 120 MB. iOS itself decodes a picture
that another app shares as a `UIImage`; a very large one may be too much for the extension.

Still to be checked on a real iPhone:

- sharing from Photos and from WhatsApp, also photos that are only in iCloud;
- large pictures stay below the memory limit of the extension;
- the app and the extension are signed with the App Group;
- an app that shares files with SwiftUI's `ShareLink`. In the simulator, files offered in that way were gone before the
  extension could read them, and it said that it could not open the images.

### M7: release (one decision left)

- App icon, README and website: done.
- Still to be decided: TestFlight or the App Store.
- The App Store would also need a privacy policy, store texts and screenshots with invented people.

## CI

Built in M1, following the `personal-rules` conventions for an iOS component:

- `.github/personal-rules.yml` lists the component `ios`.
- The `ios` job of `ci.yml` runs `ios/build.sh` on a macOS runner, and `ci-result` needs it.
- `components` (`ios: ios`) and `platforms` (`ios: app/schemas testdata`) in `ci.yml` decide when it
  runs. A schema or sample change tests both apps, while pull requests with other Android code do not
  start a macOS runner.
- The release workflow waits for the whole CI, which builds the app without signing, so a tag that breaks
  iOS is not published.

The iOS commands and rules are in `CLAUDE.md`.

## Risks

| Risk | What to do |
|---|---|
| WhatsApp on iOS may not offer PeopleFace for a `.peopleface` file | Try it on a real iPhone (a check left from M2); Add shared group and Files are the fallback |
| The two apps drift apart in format | Shared `testdata/`, and CI for both apps when it or the schemas change |
| Vision finds fewer or other faces than ML Kit in large group photos | Compare both on the same photos early in M4 |
| Vision may not work in the simulator | Check face detection on a real iPhone |
| Screens may behave differently on iOS 17 than in a simulator with a newer iOS | Try the app on the iPad with iPadOS 17 |
| Apps signed with a free Apple account stop opening after 7 days | Fine while developing; join the paid program before giving the app to anyone |
