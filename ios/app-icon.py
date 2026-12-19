"""Draws the app icon in its three iOS appearances, and its picture for the About screen, from the Android launcher icon.

Run it after changing the Android icon. Needs rsvg-convert (librsvg) and Pillow: python ios/app-icon.py
"""

import io
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops
from PIL.PngImagePlugin import PngInfo

HERE = Path(__file__).resolve().parent
RES = HERE.parent / "app/src/main/res"
ASSETS = HERE / "PeopleFace/Assets.xcassets"
OUT = ASSETS / "AppIcon.appiconset"
SIZE = 1024
VIEW_BOX = "18 18 72 72"  # the part of the 108 dp Android canvas that a launcher shows
A = "{http://schemas.android.com/apk/res/android}"
GAP = "@color/ic_launcher_background"  # the gap around a person is drawn in the background color
ATTRIBUTES = {
    "fillAlpha": "fill-opacity", "strokeColor": "stroke", "strokeWidth": "stroke-width",
    "strokeLineCap": "stroke-linecap", "strokeLineJoin": "stroke-linejoin",
}


def svg(node):
    """The SVG text of one Android <path> or clipped <group>."""
    if node.tag == "group":
        clip = node.find("clip-path").get(A + "pathData")
        paths = "".join(svg(child) for child in node if child.tag != "clip-path")
        return f'<clipPath id="c"><path d="{clip}"/></clipPath><g clip-path="url(#c)">{paths}</g>'
    style = "".join(f' {to}="{node.get(A + name)}"' for name, to in ATTRIBUTES.items() if node.get(A + name))
    return f'<path d="{node.get(A + "pathData")}" fill="{node.get(A + "fillColor", "none")}"{style}/>'


def draw(drawable):
    """The people on a transparent background, with the gaps around them cut out."""
    group = ET.parse(RES / "drawable" / drawable).getroot().find("group")
    pivot_x, pivot_y, scale_x, scale_y, y = (
        float(group.get(A + name)) for name in ("pivotX", "pivotY", "scaleX", "scaleY", "translateY"))
    transform = f"translate({pivot_x} {pivot_y + y}) scale({scale_x} {scale_y}) translate({-pivot_x} {-pivot_y})"
    runs = []  # neighbouring nodes that are all gaps, or all not
    for node in group:
        gap = node.get(A + "fillColor") == GAP
        if not runs or runs[-1][0] != gap:
            runs.append((gap, []))
        runs[-1][1].append(svg(node).replace(GAP, "#000"))
    image = Image.new("RGBA", (SIZE, SIZE))
    for gap, shapes in runs:
        document = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{VIEW_BOX}">'
                    f'<g transform="{transform}">{"".join(shapes)}</g></svg>')
        png = subprocess.run(["rsvg-convert", "-w", str(SIZE), "-h", str(SIZE)],
                             input=document.encode(), stdout=subprocess.PIPE, check=True).stdout
        layer = Image.open(io.BytesIO(png)).convert("RGBA")
        if gap:
            image.putalpha(ImageChops.multiply(image.getchannel("A"), ImageChops.invert(layer.getchannel("A"))))
        else:
            image.alpha_composite(layer)
    return image


def save(image, name, background=None, folder=OUT):
    """With a background, the picture is opaque and has no alpha channel."""
    if background:
        image = Image.alpha_composite(Image.new("RGBA", image.size, background), image).convert("RGB")
    info = PngInfo()
    info.add(b"sRGB", b"\0")
    image.save(folder / name, optimize=True, pnginfo=info)


colors = ET.parse(RES / "values/colors.xml").getroot()
people = draw("ic_launcher_foreground.xml")
background = colors.find("color[@name='ic_launcher_background']").text
save(people, "AppIcon.png", background)
# An app cannot load its own icon in a good size.
save(people.resize((384, 384)), "AboutIcon.png", background, ASSETS / "AboutIcon.imageset")
save(people, "AppIcon-Dark.png")  # iOS puts its own dark background behind it
save(draw("ic_launcher_monochrome.xml"), "AppIcon-Tinted.png", "#000000")  # grayscale, colored by iOS
