# PeopleFace

Android app to remember people's names. Website: <https://rrgmc.github.io/peopleface/>

- **Groups**: where people are from (kid's school, club A, club B…). A group can have an icon, cut from a
  picture like a face but without face detection (tap the icon in the group screen's title).
- **Families** inside a group: father, mother, any number of kids, or other people (grandma, nanny…).
  A family can be a single person, and the family name is optional.
  Long-press a family in the group screen and drag it to put the families in your own order.
- **Tags**: short colored labels defined per group (group menu → Tags). A family can have one tag (set on the family or person screen), shown
  next to its name, or on the person's picture for people on their own.
- **People** have a thumbnail and multiple photos. Each photo is a face cut from a larger picture:
  the app detects faces on-device (ML Kit, works offline), you tap the person you want and adjust the square if needed.
  With **Faces from a photo** on a family screen, you can cut every family member out of a single group picture.
- **Placeholder names**: when a real name isn't known yet, keep a label such as "Dad" and mark it as a placeholder
  (the ? next to the name, or the checkbox when editing). It's shown in italics and left out of search and the quiz.
- **Search** across names, families, groups, tags and notes (ignores accents).
- **Quiz**: multiple choice or flashcards, per group or across all groups.
- **Share a group** (group menu → Share group) with Quick Share, WhatsApp, email or any other app, in one of two ways:
  - a group file (`.peopleface`) for people who have the app. They open it, or use Add shared group in the menu of the
    first screen, and it is added as a new group next to their own. Your notes are only included if you say so.
  - a PDF with the faces and names, which opens anywhere.
- **Backup**: everything, including photos, lives in one SQLite file (`peopleface.db`).
  Settings → Export / Import database.
- **About**: Settings → About shows the app version, author and a link to the source code.

Only the cropped faces are stored (512 px JPEG + 192 px thumbnail); original pictures are not kept.

## Screenshots

The people in these screenshots are made-up demo data with drawn avatars.

| Groups | Families | Family | Person |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/groups.png" width="200" alt="Groups"> | <img src="docs/screenshots/families.png" width="200" alt="Families of a group, with tags"> | <img src="docs/screenshots/family.png" width="200" alt="A family and its members"> | <img src="docs/screenshots/person.png" width="200" alt="A person with photos, family and tag"> |

| Quiz: multiple choice | Quiz: flashcard | Search | Tags | Settings |
|:---:|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/quiz.png" width="200" alt="Quiz, multiple choice"> | <img src="docs/screenshots/flashcard.png" width="200" alt="Quiz, flashcard"> | <img src="docs/screenshots/search.png" width="200" alt="Search"> | <img src="docs/screenshots/tags.png" width="200" alt="Tags of a group"> | <img src="docs/screenshots/settings.png" width="200" alt="Settings with backup"> |

## Build

Requirements: JDK 17 and the Android SDK (platform 35).

```
./gradlew assembleDebug        # app/build/outputs/apk/debug/peopleface-<version>-debug.apk
./gradlew assembleRelease      # app/build/outputs/apk/release/peopleface-<version>-release.apk
./gradlew testDebugUnitTest
```

The version comes from the release tag: `./gradlew assembleRelease -PappVersion=1.27.0` builds
version 1.27.0; without `-PappVersion` the version is 0.0.0.

CI tests every pull request and every push to master. The `Release` workflow runs when a tag
`vX.Y.Z` (for example `v1.27.0`) is pushed: it runs the full CI on the tag, builds the signed APK
with that version and publishes the release, with the version's section of `CHANGELOG.md` as its
notes. A tag `vX.Y.Z-rc.N` is published as a prerelease.
It can also be run manually from the Actions tab. A manual run publishes the release APK as the
`latest` prerelease, which is replaced on every run.
Either way the APK can be downloaded from the repository's Releases page, including from a phone.

## Structure

```
app/src/main/java/com/rrgmc/peopleface/
  data/db/        Room entities, DAOs, database (origin_groups, families, persons, photos, tags)
  data/           Repository, BackupManager, GroupSharing, AppContainer
  share/          PDF of faces and names
  image/          FaceDetector (ML Kit), CropMath, ImageUtils
  ui/             Compose screens: groups, families, family, person, tags, crop, search, quiz, settings
```

## Signing

Release builds are signed with a private key that is not in the repository. Gradle reads it from four properties:

```
peopleface.signing.storeFile=/path/to/keystore.jks
peopleface.signing.storePassword=...
peopleface.signing.keyAlias=...
peopleface.signing.keyPassword=...
```

Locally, put them in the user Gradle properties file (`~/.gradle/gradle.properties`).
In CI, the workflow fills them from the repository secrets `SIGNING_KEYSTORE_BASE64` (the keystore file in base64),
`SIGNING_STORE_PASSWORD`, `SIGNING_KEY_ALIAS` and `SIGNING_KEY_PASSWORD`.
Without these properties, `assembleRelease` produces an unsigned APK.

Debug builds are signed with the debug key of the machine that builds them.

Android does not install an APK over one signed with a different key.
To move from a build signed with another key (a debug build, or any release up to 1.24), export the database
(Settings → Export database), uninstall the app, install the new APK and import the database.

## Author

Rangel Reale <realerangel@gmail.com>
