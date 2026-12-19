# Sample files

Files that every PeopleFace app must read the same way. The Android tests (`SharedTestDataTest`) and the
iOS tests (`ios/Core/Tests`) read them. The people are invented and their faces are drawn.

| File | What it is |
|---|---|
| `sample.peopleface` | A group file with the first sample group |
| `db/vN.db` | A backup as database version N made it, with two groups |
| `db/vN.json` | What an app must show after opening `db/vN.db` and migrating it to the newest version |
| `ios/backup.db` | A backup that the iOS code made, with the content of the newest `db/vN.json` |
| `ios/group.peopleface` | A group file that the iOS code made, with the content of `sample.peopleface` |
| `pictures/` | The pictures inside the files above, to compare byte by byte |

`db/vN.json` holds a list of groups, each written like `group.json` in a group file. Its photo numbers
are the file names in `pictures/`: photo 3 is `3.jpg`, with the thumbnail `3-thumb.jpg`.
`sample.peopleface` holds the first group of the newest version, with the same photo numbers.

The versions differ in what they can store: adults and children instead of family roles from 2, tags from 3,
group icons from 4, placeholder names from 5, and families ordered by hand from 6.

## Changing them

Every file except those in `ios/` comes from a script. Edit and run `generate.py` (Python 3.9 or later,
with Pillow), then commit what it writes:

```
python testdata/generate.py
```

A new database version needs this too: add its new data to the script, so `db/` gets a sample of it. The
script uses no code from the apps on purpose.

The files in `ios/` are different: they show that Android can read what the iOS code writes. Write them again
after a new database version, after a change to the group file format, or after changing the pictures or
groups. This needs a Mac:

```
cd ios/Core
PEOPLEFACE_WRITE_SAMPLE=1 swift test --filter ForAndroidIsWhatThisAppWrites
```

Never replace a sample with a file an app exported just to make a failing test pass.
