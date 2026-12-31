"""Writes invented people with drawn faces as a PeopleFace database, for the Google Play screenshots.

Import the file in the app (Settings > Import database). Needs Python 3.9 and Pillow:
python play/demo.py en-US demo.db
"""

import io
import json
import sqlite3
import sys
from pathlib import Path

from PIL import Image, ImageDraw

SCHEMAS = Path(__file__).resolve().parent.parent / "app/schemas/com.rrgmc.peopleface.data.db.AppDatabase"
CREATED_AT = 1_700_000_000_000  # milliseconds since 1970
GREEN, ORANGE, PURPLE = 0xFF43A047, 0xFFFB8C00, 0xFF8E24AA

BACKGROUNDS = ["#F8BBD0", "#BBDEFB", "#FFECB3", "#C8E6C9", "#D1C4E9", "#B2EBF2", "#FFCCBC"]
SKINS = ["#FFDBC4", "#E8B98F", "#C98F5E", "#8D5A3A", "#F2C9A1"]
HAIRS = ["#2B211E", "#5D3A24", "#D9B36C", "#B5613C", "#7A7A7A"]
SHIRTS = ["#E53935", "#1E88E5", "#00796B", "#7B1FA2", "#F57C00", "#455A64"]

# Each family: name, tag (index or None), people as (name, long hair, child, hair color, skin). A name in
# brackets is a placeholder for a name not known yet.
TEXTS = {
    "en-US": {
        "groups": [("Maple Street School", "Kids' school, class of 2026", "#1E88E5"),
                   ("Riverside Tennis Club", "Saturday mornings", "#43A047"), ("Office", "Third floor", "#8E24AA")],
        "tags": ["Class A", "Bus", "Class B"], "note": "Works at the library. Likes gardening.",
        "school": [
            ("Carter", 0, [("Emma Carter", 1, 0, 2, 0), ("James Carter", 0, 0, 0, 1), ("Lily Carter", 1, 1, 2, 0)]),
            ("Nguyen", 1, [("Linh Nguyen", 1, 0, 0, 4), ("Daniel Nguyen", 0, 0, 0, 4), ("Mai Nguyen", 1, 1, 0, 4)]),
            ("Okafor", 2, [("Grace Okafor", 1, 0, 0, 3), ("Samuel Okafor", 0, 1, 0, 3)]),
            ("Rossi", 0, [("Giulia Rossi", 1, 0, 1, 1), ("[Dad]", 0, 0, 1, 1), ("Marco Rossi", 0, 1, 3, 1)]),
            ("Schmidt", None, [("Anna Schmidt", 1, 0, 3, 0), ("Felix Schmidt", 0, 1, 2, 0)]),
        ],
        "club": ["Oliver Reed", "Sofia Marin", "Hassan Ali", "Nora Lind"],
        "office": ["Priya Shah", "Tom Baker", "Elena Petrova"],
    },
    "pt-BR": {
        "groups": [("Escola Jardim Azul", "Escola das crianças, turma de 2026", "#1E88E5"),
                   ("Clube de Tênis", "Sábados de manhã", "#43A047"), ("Escritório", "Terceiro andar", "#8E24AA")],
        "tags": ["Turma A", "Ônibus", "Turma B"], "note": "Trabalha na biblioteca. Gosta de jardinagem.",
        "school": [
            ("Almeida", 0, [("Helena Almeida", 1, 0, 2, 0), ("Paulo Almeida", 0, 0, 0, 1), ("Lia Almeida", 1, 1, 2, 0)]),
            ("Barros", 1, [("Camila Barros", 1, 0, 0, 2), ("Diego Barros", 0, 0, 0, 2), ("Nina Barros", 1, 1, 0, 2)]),
            ("Lima", 2, [("Teresa Lima", 1, 0, 0, 3), ("Samuel Lima", 0, 1, 0, 3)]),
            ("Rocha", 0, [("Júlia Rocha", 1, 0, 1, 1), ("[Pai]", 0, 0, 1, 1), ("Marcos Rocha", 0, 1, 3, 1)]),
            ("Tavares", None, [("Ana Tavares", 1, 0, 3, 0), ("Felipe Tavares", 0, 1, 2, 0)]),
        ],
        "club": ["Otávio Reis", "Sofia Martins", "Heitor Pires", "Lara Nunes"],
        "office": ["Priscila Sá", "Tomás Braga", "Elisa Prado"],
    },
}


def jpeg(image, side):
    out = io.BytesIO()
    image.resize((side, side), Image.Resampling.LANCZOS).save(out, "JPEG", quality=90)
    return out.getvalue()


def draw_face(number, long_hair, child, hair, skin):
    """A face in the middle of a 1024 x 1024 picture. A child is drawn smaller."""
    image = Image.new("RGB", (1024, 1024), BACKGROUNDS[number % len(BACKGROUNDS)])
    draw = ImageDraw.Draw(image)
    scale, top = (0.84, 150) if child else (1.0, 0)
    skin, hair, shirt = SKINS[skin], HAIRS[hair], SHIRTS[number % len(SHIRTS)]

    def box(x0, y0, x1, y1):
        return [512 + x0 * scale, top + y0 * scale, 512 + x1 * scale, top + y1 * scale]

    if long_hair:
        draw.rounded_rectangle(box(-235, 170, 235, 790), 210 * scale, fill=hair)
    draw.rounded_rectangle(box(-330, 780, 330, 1400), 190 * scale, fill=shirt)
    draw.rounded_rectangle(box(-80, 620, 80, 850), 70 * scale, fill=skin)
    draw.ellipse(box(-190, 220, 190, 720), fill=skin)
    draw.pieslice(box(-205, 170, 205, 620), 180, 360, fill=hair)
    for side in (-1, 1):
        draw.ellipse(box(side * 78 - 17, 450, side * 78 + 17, 490), fill="#2B211E")
        draw.arc(box(side * 78 - 38, 405, side * 78 + 38, 455), 200, 340, fill=hair, width=9)
    draw.arc(box(-60, 540, 60, 630), 20, 160, fill="#A8443A", width=12)
    return image


def draw_icon(color, letter_box):
    image = Image.new("RGB", (1024, 1024), color)
    draw = ImageDraw.Draw(image)
    for x, y, r in letter_box:
        draw.ellipse([x - r, y - r, x + r, y + r], fill="white")
        draw.pieslice([x - r * 1.9, y + r * 1.25, x + r * 1.9, y + r * 5], 180, 360, fill="white")
    return image


def write(language, path):
    texts = TEXTS[language]
    version = max(int(p.stem) for p in SCHEMAS.glob("*.json"))
    schema = json.loads((SCHEMAS / f"{version}.json").read_text())["database"]
    path.unlink(missing_ok=True)
    db = sqlite3.connect(path)
    for entity in schema["entities"]:
        for sql in [entity["createSql"]] + [i["createSql"] for i in entity.get("indices", [])]:
            db.execute(sql.replace("${TABLE_NAME}", entity["tableName"]))
    for sql in schema["setupQueries"]:
        db.execute(sql)
    db.execute(f"PRAGMA user_version = {version}")

    def insert(table, **values):
        values["created_at"] = CREATED_AT
        names = ", ".join(values)
        return db.execute(
            f"INSERT INTO {table} ({names}) VALUES ({', '.join('?' * len(values))})", list(values.values())
        ).lastrowid

    count = 0

    def add_family(group, name, tag, people, order, notes=""):
        nonlocal count
        family = insert("families", group_id=group, name=name, notes="", tag_id=tag, sort_order=order)
        for i, (person_name, *look) in enumerate(people):
            placeholder = person_name.startswith("[")
            person = insert(
                "persons", family_id=family, name=person_name.strip("[]"), role="CHILD" if look[1] else "ADULT",
                role_label="", notes=notes if i == 0 else "", sort_order=i, is_placeholder=int(placeholder),
            )
            picture = draw_face(count, *look)
            photo = insert("photos", person_id=person, image=jpeg(picture, 512), thumb=jpeg(picture, 192))
            db.execute("UPDATE persons SET thumbnail_photo_id = ? WHERE id = ?", (photo, person))
            count += 1

    groups = [
        insert("origin_groups", name=name, notes=notes, icon=jpeg(draw_icon(color, [(360, 380, 90), (664, 380, 90)]), 192))
        for name, notes, color in texts["groups"]
    ]
    tags = [
        insert("tags", group_id=groups[0], name=name, color=color - (1 << 32))
        for name, color in zip(texts["tags"], (GREEN, ORANGE, PURPLE))
    ]
    for order, (name, tag, people) in enumerate(texts["school"]):
        add_family(groups[0], name, None if tag is None else tags[tag], people, order, texts["note"] if order == 0 else "")
    for group, key in ((groups[1], "club"), (groups[2], "office")):
        for order, name in enumerate(texts[key]):
            add_family(group, "", None, [(name, order % 2, 0, (order + 1) % 5, (order * 2) % 5)], order)
    db.commit()
    db.close()


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in TEXTS:
        sys.exit(f"Usage: python play/demo.py {'|'.join(TEXTS)} <file>")
    write(sys.argv[1], Path(sys.argv[2]))
