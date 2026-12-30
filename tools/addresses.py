"""House numbers for the town, from the address points of the City of Paris.

python3 tools/addresses.py adresse_paris.geojson > content/addresses.txt

The file is the dataset `adresse_paris` of opendata.paris.fr (Open Database License 1.0), cut to the
box of the town. The game puts each number on the nearest door, see Sources/HouseNumbers.swift.
"""
import collections
import json
import math
import re
import sys

KINDS = {
    'R': 'RUE', 'BD': 'BOULEVARD', 'AV': 'AVENUE', 'PL': 'PLACE', 'SQ': 'SQUARE', 'IMP': 'IMPASSE', 'PAS': 'PASSAGE', 'PASS': 'PASSAGE',
    'QU': 'QUAI', 'Q': 'QUAI', 'VLA': 'VILLA', 'CRS': 'COURS', 'ALL': 'ALLEE', 'GAL': 'GALERIE', 'CAR': 'CARREFOUR', 'CARR': 'CARREFOUR',
    'RLE': 'RUELLE', 'CR': 'COUR', 'PRT': 'PORT', 'ESP': 'ESPLANADE'}
SUFFIX = {'b': 'bis', 't': 'ter', 'q': 'quater'}

# Lambert-93 on the GRS80 ellipsoid, as in tools/import/Geo.swift. The town: x = east - 650,000, z = 6,862,000 - north.
A, F = 6378137.0, 1 / 298.257222101
E = math.sqrt(2 * F - F * F)


def m(p): return math.cos(p) / math.sqrt(1 - (E * math.sin(p)) ** 2)
def t(p): return math.tan(math.pi / 4 - p / 2) / ((1 - E * math.sin(p)) / (1 + E * math.sin(p))) ** (E / 2)


P1, P2, P0 = (math.radians(d) for d in (44, 49, 46.5))
N = (math.log(m(P1)) - math.log(m(P2))) / (math.log(t(P1)) - math.log(t(P2)))
G = m(P1) / (N * t(P1) ** N)


def place(lon, lat):
    r, th = A * G * t(math.radians(lat)) ** N, N * math.radians(lon - 3)
    return 50_000 + r * math.sin(th), 262_000 - A * G * t(P0) ** N + r * math.cos(th)


def main():
    streets, seen = collections.defaultdict(list), set()
    for f in json.load(open(sys.argv[1], encoding='utf-8'))['features']:
        q = f['properties']
        # Letters of their own mark side entrances and exits that carry no plate. Paths in the gardens have codes, not names.
        if (q['c_suf2'] or q['c_suf3']) and not (q['c_suf2'] or '') in tuple('ABCD') or not q['n_voie'] or not q['l_adr']: continue
        name = re.sub(r'^\d+\S*\s+(BIS\s+|TER\s+|QUATER\s+|[A-Z]\s+)*', '', q['l_adr']).strip()
        kind, _, rest = name.partition(' ')
        name = f'{KINDS.get(kind, kind)} {rest}'.strip()
        if '/' in name: continue
        number = f"{q['n_voie']}{SUFFIX.get(q['c_suf1'], '') or q['c_suf2'] or ''}"
        if (name, number) in seen: continue
        seen.add((name, number))
        x, z = place(*f['geometry']['coordinates'])
        streets[name].append((q['n_voie'], number, x, z))
    print('''# House numbers of the 6th arrondissement and the streets at its edge.
# From the dataset "adresse_paris" of the City of Paris, opendata.paris.fr, Open Database License 1.0. This list stays under that licence.
# Under each street: number, metres east, metres south. Made by tools/addresses.py; a wrong number may be corrected here by hand.''')
    for name in sorted(streets):
        print(f'\nstreet {name}')
        for _, number, x, z in sorted(streets[name]): print(f'{number} {x:.2f} {z:.2f}')


main()
