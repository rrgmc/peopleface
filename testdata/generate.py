"""Writes the sample files in this folder. See README.md.

Uses neither app's code, so reading the samples checks an app against the file formats, not against
itself. Needs Python 3.9 and Pillow: python testdata/generate.py
"""

import io
import json
import shutil
import sqlite3
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
SCHEMAS = HERE.parent / "app/schemas/com.rrgmc.peopleface.data.db.AppDatabase"
CREATED_AT = 1_700_000_000_000  # milliseconds since 1970

# One entry per picture: background, skin, hair, shirt.
FACES = [
    ("#CFE8FC", "#F1C27D", "#4E342E", "#1E88E5"),
    ("#FFE0B2", "#8D5524", "#212121", "#43A047"),
    ("#E1BEE7", "#FFDBAC", "#D84315", "#FDD835"),
    ("#C8E6C9", "#C68642", "#3E2723", "#8E24AA"),
    ("#FFCDD2", "#E0AC69", "#9E9E9E", "#00897B"),
    ("#D7CCC8", "#FFDBAC", "#FBC02D", "#3949AB"),
]


def argb(value):
    """A color as both apps store it: ARGB in a signed 32-bit integer."""
    return value - (1 << 32) if value >= 1 << 31 else value


def person(name, role, photos=(), thumbnail=None, notes="", placeholder=False, old_role=None, label=""):
    """`old_role` and `label` are what database version 1 had instead of adult / child."""
    return {
        "name": name, "role": role, "notes": notes, "placeholder": placeholder,
        "photos": list(photos), "thumbnail": thumbnail, "old_role": old_role, "label": label,
    }


# Families are in the order set by hand, which is not the order by name. The people of a family are in
# the order they were added; children are listed after adults whatever that order is.
GROUPS = [
    {
        "name": "Colégio Aurora",
        "notes": "Gate opens at 7:30",
        "icon": True,
        "tags": [("Art", 0xFF43A047), ("Bus", 0xFF1E88E5)],
        "families": [
            {
                "name": "Silva", "notes": "Moved here in May", "tag": 1,
                "people": [
                    person("Caio", "CHILD", old_role="KID"),
                    person("Dad", "ADULT", placeholder=True, old_role="FATHER"),
                    person("Bia", "CHILD", photos=[0, 1], thumbnail=1, notes="Likes chess", old_role="KID"),
                    person("Márcia", "ADULT", photos=[2], thumbnail=2, old_role="MOTHER"),
                ],
            },
            {
                "name": "Costa", "notes": "", "tag": None,
                "people": [
                    person("João", "ADULT", notes='Plays "tennis" 🎾\non Sundays', old_role="OTHER", label="Coach"),
                    person("José", "CHILD", photos=[3], thumbnail=3, old_role="KID"),
                ],
            },
            {
                "name": "", "notes": "", "tag": 0,
                "people": [person("Ângela", "ADULT", photos=[4], thumbnail=4, old_role="OTHER", label="Grandma")],
            },
        ],
    },
    {
        "name": "Tennis club",
        "notes": "",
        "icon": False,
        "tags": [],
        "families": [
            {
                "name": "", "notes": "", "tag": None,
                "people": [person("Wilson", "ADULT", photos=[5], thumbnail=5, old_role="FATHER")],
            },
        ],
    },
]


def jpeg(image, side):
    out = io.BytesIO()
    image.resize((side, side), Image.Resampling.LANCZOS).save(out, "JPEG", quality=75, optimize=True)
    return out.getvalue()


def draw_face(background, skin, hair, shirt):
    image = Image.new("RGB", (1024, 1024), background)
    draw = ImageDraw.Draw(image)
    draw.ellipse((160, 800, 864, 1400), fill=shirt)
    draw.rectangle((440, 700, 584, 860), fill=skin)
    draw.ellipse((262, 150, 762, 640), fill=hair)
    draw.ellipse((292, 230, 732, 790), fill=skin)
    for x in (420, 604):
        draw.ellipse((x - 24, 460, x + 24, 508), fill="#212121")
    draw.arc((412, 540, 612, 690), 20, 160, fill="#212121", width=14)
    return image


def draw_icon():
    image = Image.new("RGB", (1024, 1024), "#1E88E5")
    draw = ImageDraw.Draw(image)
    draw.polygon([(512, 200), (160, 480), (864, 480)], fill="#FFFFFF")
    draw.rectangle((240, 480, 784, 820), fill="#FFFFFF")
    draw.rectangle((442, 600, 582, 820), fill="#1E88E5")
    return image


def write_pictures():
    """Returns ([(image, thumbnail)], icon), the bytes used in every sample."""
    folder = HERE / "pictures"
    folder.mkdir()
    pictures = []
    for number, colors in enumerate(FACES):
        face = draw_face(*colors)
        pictures.append((jpeg(face, 512), jpeg(face, 192)))
        (folder / f"{number}.jpg").write_bytes(pictures[-1][0])
        (folder / f"{number}-thumb.jpg").write_bytes(pictures[-1][1])
    icon = jpeg(draw_icon(), 192)
    (folder / "icon.jpg").write_bytes(icon)
    return pictures, icon


def group_json(group, version):
    """What an app must show for `group` after opening a database of `version`: the JSON of a group file."""
    tags = group["tags"] if version >= 3 else []
    families = group["families"]
    if version < 6:
        families = sorted(families, key=lambda family: family["name"])  # no order by hand yet
    result = {
        "format": "peopleface-group", "version": 1,
        "name": group["name"], "notes": group["notes"],
        "icon": group["icon"] and version >= 4,
        "tags": [{"name": name, "color": argb(color)} for name, color in tags],
        "families": [],
    }
    for family in families:
        item = {"name": family["name"], "notes": family["notes"]}
        if version >= 3 and family["tag"] is not None:
            item["tag"] = family["tag"]
        item["people"] = []
        for p in sorted(family["people"], key=lambda p: p["role"] == "CHILD"):
            notes = p["notes"]
            if version == 1 and p["label"]:
                notes = " · ".join(text for text in (p["label"], notes) if text)
            entry = {
                "name": p["name"], "role": p["role"], "notes": notes,
                "placeholder": p["placeholder"] and version >= 5,
                "photos": p["photos"],
            }
            if p["thumbnail"] is not None:
                entry["thumbnail"] = p["thumbnail"]
            item["people"].append(entry)
        result["families"].append(item)
    return result


def insert(db, table, **values):
    columns = ", ".join(values)
    marks = ", ".join("?" * len(values))
    return db.execute(f"INSERT INTO {table} ({columns}) VALUES ({marks})", list(values.values())).lastrowid


def write_database(version, pictures, icon):
    schema = json.loads((SCHEMAS / f"{version}.json").read_text(encoding="utf-8"))["database"]
    path = HERE / "db" / f"v{version}.db"
    db = sqlite3.connect(path)
    # Android adds this table to every database it opens.
    db.execute("CREATE TABLE android_metadata (locale TEXT)")
    db.execute("INSERT INTO android_metadata VALUES ('en_US')")
    for entity in schema["entities"]:
        for item in [entity, *entity.get("indices", [])]:
            db.execute(item["createSql"].replace("${TABLE_NAME}", entity["tableName"]))
    for query in schema["setupQueries"]:
        db.execute(query)
    db.execute(f"PRAGMA user_version = {version}")

    for group in GROUPS:
        extra = {"icon": icon if group["icon"] else None} if version >= 4 else {}
        group_id = insert(
            db, "origin_groups", name=group["name"], notes=group["notes"], created_at=CREATED_AT, **extra)
        tag_ids = [
            insert(db, "tags", group_id=group_id, name=name, color=argb(color), created_at=CREATED_AT)
            for name, color in group["tags"]
        ] if version >= 3 else []
        for position, family in enumerate(group["families"], 1):
            extra = {}
            if version >= 3:
                extra["tag_id"] = None if family["tag"] is None else tag_ids[family["tag"]]
            if version >= 6:
                extra["sort_order"] = position
            family_id = insert(
                db, "families", group_id=group_id, name=family["name"], notes=family["notes"],
                created_at=CREATED_AT, **extra)
            for order, p in enumerate(family["people"], 1):
                extra = {"is_placeholder": int(p["placeholder"])} if version >= 5 else {}
                person_id = insert(
                    db, "persons", family_id=family_id, name=p["name"],
                    role=p["old_role"] if version == 1 else p["role"],
                    role_label=p["label"] if version == 1 else "",
                    notes=p["notes"], sort_order=order, created_at=CREATED_AT, **extra)
                for number in p["photos"]:
                    image, thumb = pictures[number]
                    photo_id = insert(
                        db, "photos", person_id=person_id, image=image, thumb=thumb, created_at=CREATED_AT + number)
                    if number == p["thumbnail"]:
                        db.execute("UPDATE persons SET thumbnail_photo_id = ? WHERE id = ?", (photo_id, person_id))
    db.commit()
    db.close()

    expected = {"groups": [group_json(group, version) for group in GROUPS]}
    write_json(HERE / "db" / f"v{version}.json", expected)


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")


class Stream(io.RawIOBase):
    """A file that cannot seek, so the zip gets its sizes after each entry, as Android writes them."""

    def __init__(self, file):
        self.file = file

    def writable(self):
        return True

    def write(self, data):
        return self.file.write(data)


def write_group_file(version, pictures, icon):
    """The first group, whose photos have numbers 0 to 4 both here and in pictures/."""
    group = group_json(GROUPS[0], version)

    def add(name, data):
        info = zipfile.ZipInfo(name, (2024, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        archive.writestr(info, data)

    with open(HERE / "sample.peopleface", "wb") as file, zipfile.ZipFile(Stream(file), "w") as archive:
        for number in sorted(n for f in group["families"] for p in f["people"] for n in p["photos"]):
            add(f"photos/{number}.jpg", pictures[number][0])
            add(f"thumbs/{number}.jpg", pictures[number][1])
        add("icon.jpg", icon)
        add("group.json", json.dumps(group, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))


def main():
    for folder in ("pictures", "db"):
        shutil.rmtree(HERE / folder, ignore_errors=True)
    pictures, icon = write_pictures()
    (HERE / "db").mkdir()
    versions = sorted(int(path.stem) for path in SCHEMAS.glob("*.json"))
    for version in versions:
        write_database(version, pictures, icon)
    write_group_file(versions[-1], pictures, icon)


if __name__ == "__main__":
    main()
