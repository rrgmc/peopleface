# PeopleFace on Google Play

What the owner needs to create the app in Play Console: the listing's texts and pictures, and the answers for its forms.

## The bundle and its key

- Upload `peopleface-v<version>.aab` from the GitHub release. The release workflow builds it with the same version and key
  as the APK, and checks that the certificates match.
- **Use the existing signing key.** Google Play signs every app with a key that Google keeps. On the app signing page,
  choose to use an existing key, and give Google a copy of the release key the way the page explains. This is possible
  only until the first release to open testing or production. If Google makes a new key instead, copies from Google Play
  and from GitHub cannot update each other.
- The version code comes from the version: 1.2.3 is 10203. Google Play takes each code once, and a pre-release such as
  1.2.3-rc.1 has the same code as 1.2.3. Upload only one of them.
- The app never looks for updates, so nothing has to be turned off in a copy from Google Play.

## Listing

The texts are in [`listing/`](listing), one folder per language, each text in a file of its own.

| Field | File | Most characters |
|---|---|---|
| App name | `title.txt` | 30 |
| Short description | `short-description.txt` | 80 |
| Full description | `full-description.txt` | 4,000 |

To check the lengths after a change, from this folder:

```sh
python3 - <<'PY'
import pathlib
limits = {"title": 30, "short-description": 80, "full-description": 4000}
for path in sorted(pathlib.Path("listing").glob("*/*.txt")):
    length = len(path.read_text(encoding="utf-8").strip())
    print(path, length, "OK" if length <= limits[path.stem] else "TOO LONG")
PY
```

| Picture | File |
|---|---|
| App icon, 512 × 512 | `icon-512.png` |
| Feature graphic, 1024 × 500 | `feature-graphic.png` |
| Phone screenshots, 1080 × 1920 | `screenshots/en-US/` and `screenshots/pt-BR/` |

`feature-graphic.png` is made from `feature-graphic.svg`. The screenshots show the real app on the Android emulator. Their
people are invented: `python3 play/demo.py <language> <file>` writes them as a database that the app can import.

Suggested category: app, Productivity. The listing also needs a contact email address, which Google Play shows to
everyone.

## Forms

| Form | Answer | Reason |
|---|---|---|
| Privacy policy | <https://rrgmc.github.io/peopleface/privacy.html> | It is in English and Portuguese, and the app links to it in About. |
| App access | All functions are available without special access. | There are no accounts, and nothing is locked. |
| Ads | No ads. | The app has no advertising code. |
| Advertising ID | Not used. | The manifest does not ask for `AD_ID`. |
| Content rating | Category: all other app types. Answer no to every question. | The app has no such content, no purchases, no online content and no contact between users. |
| Target audience | 13 and over: the groups 13-15, 16-17, and 18 and over. | People store pictures of children in it, but they are not its users. The listing must not look aimed at children. |
| Data safety | No data collected, no data shared. | See [below](#data-safety). |
| Foreground service | None to declare. | The app has no foreground service. |
| Permission declarations | None to fill in. | The app asks for no permission. Pictures come from the photo picker, the file picker or the camera app. |
| News, government, financial features, health | No to all. | The app keeps names and faces. |

### Data safety

Google counts data as collected when the app sends it off the device. PeopleFace cannot: its manifest removes the
`INTERNET` permission, also from the libraries.

- ML Kit finds the faces with a model inside the app. The library normally sends usage statistics to Google, which needs
  the internet permission.
- A shared group or an exported database goes only where the person sends it, by their own action.
- Android's backup is on (`allowBackup`). It is a function of the phone that the person controls, not a transfer by the
  app to its author. The privacy policy, the listing and the README say what it copies.

## Licenses

The code, icon and drawings are MIT. The libraries, mostly Apache 2.0, are listed in the app under **Settings > About >
Licenses**; the `oss-licenses` plugin collects their texts for every release build. ML Kit and the Google Play services
libraries follow Google's own terms, which allow their use in apps.
