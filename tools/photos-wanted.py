#!/usr/bin/env python3
"""Write PHOTOS-WANTED.md from the notes in content/fronts and the numbers in content/addresses.txt.

Run python3 tools/photos-wanted.py from the project folder.
"""
import math
import pathlib
import re

FAR = 22.0          # metres: a wall farther than this from every door number of its street is listed without a number
HIDDEN = re.compile(r"guess|unseen|no photo", re.I)

doors, street = {}, None
for line in pathlib.Path("content/addresses.txt").read_text(encoding="utf8").splitlines():
    part = line.split()
    if line.startswith("street "):
        street = re.sub(r"[-' ]+", " ", line[7:].strip())
    elif street and len(part) == 3 and not line.startswith("#"):
        doors.setdefault(street, []).append((part[0], float(part[1]), float(part[2])))


def order(number):
    return (int(re.match(r"\d+", number).group()), number) if number[0].isdigit() else (9999, number)


rows, houses, lost = [], 0, 0
for path in sorted(pathlib.Path("content/fronts").glob("*.txt")):
    title, note, found, nameless = None, "", set(), 0
    known = doors.get(path.stem.replace("-", " ").upper(), [])
    for line in path.read_text(encoding="utf8").splitlines():
        if line.startswith("#"):
            title = title or line[1:].split(". ")[0].strip()
            note = line
        elif line.startswith("front "):
            if HIDDEN.search(note):
                x, y = map(float, line.split()[1:3])
                near = min(known, key=lambda d: math.hypot(d[1] - x, d[2] - y), default=None)
                if near and math.hypot(near[1] - x, near[2] - y) <= FAR:
                    found.add(near[0])
                else:
                    nameless += 1
            note = ""
    if found or nameless:
        rows.append((title, sorted(found, key=order), nameless))
        houses += len(found)
        lost += nameless

rows.sort(key=lambda r: (-len(r[1]), r[0]))
out = [
    "# Photos wanted",
    "",
    "We described these house fronts from street photos, sometimes with a van or tree in the way.",
    f"The list covers {len(rows)} streets. It includes {houses:,} door numbers and {lost} walls with no number nearby.",
    "",
    "## Photograph a house",
    "",
    "Pick a street below. From a public pavement opposite the house, take a straight view of the whole front",
    "and a closer view of the ground floor. A phone is fine. A sketch or a written correction helps too.",
    "",
    "1. Take your own pictures. Leave people out and cover faces and number plates. Check the file for private details",
    "   such as location data before you share it. Leave out pictures from commercial street views.",
    "2. Open a [public issue](https://github.com/Paul-HenriBJT/paname/issues/new) titled “Photo: street, number”.",
    "   Attach the photos or link to your own pictures on [Panoramax](https://panoramax.fr). Give the date and say",
    "   that you took the pictures and we may use them to measure the house.",
    "3. Tell us which bit was hidden. We put the measurements in [content/fronts](content/fronts).",
    "   The pictures stay out of the game and out of Git. You can also [correct the house yourself](CONTRIBUTING.md#correct-a-house).",
    "",
    "## Where to look",
    "",
    "Each number is the nearest one in the same street within 22 metres. Several walls can share a number.",
    "A corner may be listed under a neighbour. Check the door when you get there.",
    "Run `python3 tools/photos-wanted.py` from the project folder to refresh this list.",
    "",
    "| Street | Doors |",
    "| --- | --- |",
]
for title, found, nameless in rows:
    more = f"{nameless} more wall{'s' if nameless > 1 else ''} without a number" if nameless else ""
    out.append(f"| {title} | {', '.join(found)}{' · ' if found and more else ''}{more} |")
pathlib.Path("PHOTOS-WANTED.md").write_text("\n".join(out) + "\n", encoding="utf8")
print(houses, "doors in", len(rows), "streets,", lost, "walls without a number")
