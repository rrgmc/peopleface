# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Entries are collected from
`changelog.d/` at each release.

Releases up to 1.26 have their notes on the GitHub Releases page.

## [1.29.0] - 2026-12-31

### Added

- About shows the privacy policy and the licenses of the libraries in the app.
- Releases also contain a bundle (`.aab`) for Google Play. Phones install the APK, as before.
- An iPhone app for iOS 17 or later, with the same features as the Android app. There is no download for it: you build it
  with Xcode and sign it with your own Apple account, as the README describes.
- Groups and database exports work between Android and iPhone.

### Changed

- The app targets Android 16. It still runs on Android 8.0 or later.

## [1.28.0] - 2026-12-19

### Added

- Share a group from its menu, through Quick Share, WhatsApp, email or any other app: as a file that others add to
  their own PeopleFace, or as a PDF with the faces and names. Notes are only included if you choose to.
- Add a group someone shared with you by opening the file, or with Add shared group in the menu of the first screen.

## [1.27.0] - 2026-12-11

### Changed

- Releases use three-part version tags (`v1.27.0`); the app's version code jumps accordingly, so
  updates install over 1.26 as before.
