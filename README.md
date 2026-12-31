# PeopleFace

App for Android and iPhone to remember people's names. Website: <https://rrgmc.github.io/peopleface/>

Both apps do the same things. The iPhone app needs iOS 17 or later and has no download: see
[Install on an iPhone](#install-on-an-iphone). It also runs on an iPad, in an iPhone-size window.

- **Groups**: where people are from (kid's school, club A, club B…). A group can have an icon, cut from a
  picture like a face but without face detection (on Android, tap the icon in the group screen's title; on iPhone,
  group menu → Set icon).
- **Families** inside a group: father, mother, any number of kids, or other people (grandma, nanny…).
  A family can be a single person, and the family name is optional.
  Long-press a family in the group screen and drag it to put the families in your own order.
- **Tags**: short colored labels defined per group (group menu → Tags). A family can have one tag (set on the family or person screen), shown
  next to its name, or on the person's picture for people on their own.
- **People** have a thumbnail and multiple photos. Each photo is a face cut from a larger picture:
  the app detects faces on the phone (works offline), you tap the person you want and adjust the square if needed.
  With **Faces from a photo** on a family screen, you can cut every family member out of a single group picture.
- **Pictures from other apps**: share up to 10 pictures to PeopleFace from your gallery or another app. On iPhone,
  then open PeopleFace to continue.
- **Placeholder names**: when a real name isn't known yet, keep a label such as "Dad" and mark it as a placeholder
  (the ? next to the name, or the checkbox when editing). It's shown in italics and left out of search and the quiz.
- **Search** across names, families, groups, tags and notes (ignores accents).
- **Quiz**: multiple choice or flashcards, per group or across all groups.
- **Share a group** (group menu → Share group) with Quick Share, AirDrop, WhatsApp, email or any other app, in one of two ways:
  - a group file (`.peopleface`) for people who have the app. They open it, or use Add shared group in the menu of the
    first screen, and it is added as a new group next to their own. Your notes are only included if you say so.
    The file works between Android and iPhone.
  - a PDF with the faces and names, which opens anywhere.
- **Backup**: everything, including photos, lives in one SQLite file (`peopleface.db`).
  Settings → Export / Import database. The same file moves everything to another phone, Android or iPhone.
  Importing replaces what is on that phone.
- **About**: Settings → About shows the app version, author, source code, privacy policy and the licenses of the
  libraries in the app.

Only the cropped faces are stored (512 px JPEG + 192 px thumbnail); original pictures are not kept, except the
last 10 you used, which stay on the phone until you clear them.

The app has no internet access and sends nothing by itself. The phone's own backup can still copy the names and faces:
Android's backup to your Google account, or iCloud on an iPhone, if it is on. You can turn it off in the phone's settings.
Android's backup takes at most 25 MB per app, so use Export database for a copy you can count on. See the
[privacy policy](https://rrgmc.github.io/peopleface/privacy.html).

## Screenshots

The screenshots show the Android app. The people in them are made-up demo data with drawn avatars.

| Groups | Families | Family | Person |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/groups.png" width="200" alt="Groups"> | <img src="docs/screenshots/families.png" width="200" alt="Families of a group, with tags"> | <img src="docs/screenshots/family.png" width="200" alt="A family and its members"> | <img src="docs/screenshots/person.png" width="200" alt="A person with photos, family and tag"> |

| Quiz: multiple choice | Quiz: flashcard | Search | Tags | Settings |
|:---:|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/quiz.png" width="200" alt="Quiz, multiple choice"> | <img src="docs/screenshots/flashcard.png" width="200" alt="Quiz, flashcard"> | <img src="docs/screenshots/search.png" width="200" alt="Search"> | <img src="docs/screenshots/tags.png" width="200" alt="Tags of a group"> | <img src="docs/screenshots/settings.png" width="200" alt="Settings with backup"> |

## Install on an iPhone

The iPhone app is not on TestFlight or the App Store, and the releases contain only the Android app. To use it, build it
on a Mac with Xcode and sign it with your own Apple account. It has not been tested on a real iPhone yet.

1. Get the source code: `git clone https://github.com/rrgmc/peopleface.git`
2. Add your Apple account to Xcode, in its Settings.
3. Create the file `ios/Local.xcconfig` with your Team ID and a bundle identifier of your own. The identifiers in the
   project belong to its author's account.

   ```
   DEVELOPMENT_TEAM = XXXXXXXXXX
   PRODUCT_BUNDLE_IDENTIFIER = com.example.peopleface
   ```

4. In the files under `ios/`, replace the App Group `group.com.rrgmc.peopleface` with one of your own, such as
   `group.com.example.peopleface`. Use the same one everywhere. The app needs it to receive pictures from other apps.
5. Open `ios/PeopleFace.xcodeproj` in Xcode, choose the `PeopleFace` scheme and your iPhone, and run the app. If the
   iPhone asks for Developer Mode, turn it on in Settings → Privacy & Security.

An app signed with a free Apple account stops opening after 7 days. Run it from Xcode again to renew it.

## Build for Android

Requirements: JDK 17 and the Android SDK (platform 36).

```
./gradlew assembleDebug        # app/build/outputs/apk/debug/peopleface-<version>-debug.apk
./gradlew assembleRelease      # app/build/outputs/apk/release/peopleface-<version>-release.apk
./gradlew bundleRelease        # app/build/outputs/bundle/release/peopleface-<version>-release.aab
./gradlew testDebugUnitTest
```

The version comes from the release tag: `./gradlew assembleRelease -PappVersion=1.27.0` builds
version 1.27.0; without `-PappVersion` the version is 0.0.0.

CI tests every pull request and every push to master. The `Release` workflow runs when a tag
`vX.Y.Z` (for example `v1.27.0`) is pushed: it runs the full CI on the tag, builds the signed APK
and the bundle for Google Play (`.aab`) with that version and publishes the release, with the version's section of `CHANGELOG.md` as its
notes. A tag `vX.Y.Z-rc.N` is published as a prerelease.
It can also be run manually from the Actions tab. A manual run publishes the release APK as the
`latest` prerelease, which is replaced on every run.
Either way the APK can be downloaded from the repository's Releases page, including from a phone.
Phones install the APK; the bundle is only for Google Play. Releases do not contain the iPhone app.

## Structure

```
app/src/main/java/com/rrgmc/peopleface/
  data/db/        Room entities, DAOs, database (origin_groups, families, persons, photos, tags)
  data/           Repository, BackupManager, GroupSharing, AppContainer
  share/          PDF of faces and names
  image/          FaceDetector (ML Kit), CropMath, ImageUtils
  ui/             Compose screens: groups, families, family, person, tags, crop, search, quiz, settings
ios/              the iPhone app, in Swift and SwiftUI
```

## Signing

Android release builds are signed with a private key that is not in the repository. Gradle reads it from four properties:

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
