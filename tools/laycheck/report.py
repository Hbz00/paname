"""python3 tools/laycheck/report.py DIRECTORY [BASELINE] reads SEED.log files.

Distances are absolute skin clearances, including small penetrations. A toe
support has the forefoot within 15 mm and the heel over 30 mm higher.
Count a fall once across the physical checks. Keep CPU limits per seed and
pool the original timed frames in one-microsecond bins for the overall p99.
"""
import sys
from collections import Counter, defaultdict
from math import sqrt
from pathlib import Path
from statistics import pvariance


def report(site, rows):
    # RMS distance between corresponding joints in two falls of the same person,
    # facing the same way. Translation and heading were removed when sampling.
    groups = defaultdict(list)
    for key, values in rows:
        groups[key].append(values[21:])
    pairs = sum(len(v) * (len(v) - 1) for v in groups.values())
    total = sum(2 * len(v)**2 * sum(pvariance(a) for a in zip(*v)) for v in groups.values())
    spread = round(100 * sqrt(total / (8 * pairs)), 2) if pairs else None

    def mean(f):
        return sum(f(v) for _, v in rows) / len(rows)

    def percent(f):
        return round(100 * mean(f), 3)

    def angles(f):
        return round(mean(lambda v: f(v[12], v[14])), 2)

    print(site, len(rows), 'head/chest/bent/similar/toes %',
          percent(lambda v: abs(v[0]) <= .015), percent(lambda v: abs(v[1]) <= .02),
          percent(lambda v: max(v[12], v[14]) >= 25), percent(lambda v: abs(v[12] - v[14]) <= 10),
          percent(lambda v: v[19]))
    print('mean absolute cm, skull/chest/belly/hips/elbows/hands/knees/shoes',
          [round(mean(lambda v: abs(v[i])) * 100, 2) for i in range(12)])
    print('knees L R short long difference', angles(lambda a, b: a), angles(lambda a, b: b),
          angles(min), angles(max), angles(lambda a, b: abs(a - b)))
    print('mean |yaw| |nod| tilt, peak |yaw| tilt, paired spread cm',
          *[round(mean(lambda v: abs(v[i])), 2) for i in (16, 17, 18)],
          *[round(max(abs(v[i]) for _, v in rows), 2) for i in (16, 18)], spread)


def stops(lines):
    return [s for s in lines if s.startswith('rest ') and s.split()[1].isdigit()]


folder = Path(sys.argv[1])
sites = ['road', 'kerb', 'stairs', 'wall', 'ramp']
data = defaultdict(list)
bins = Counter()
cost = frames = runs = 0
failures = set()
for log in sorted(folder.glob('*.log')):
    lines = log.read_text().splitlines()
    seed = int(log.stem)
    assert len(stops(lines)) == 100 and 'skinned fall depths' in lines[-1], log
    if len(sys.argv) > 2:
        reference = (Path(sys.argv[2]) / log.name).read_text().splitlines()
        assert stops(lines) == stops(reference), f'scooter stop changed at {seed}'
    runs += 1
    for s in lines:
        w = s.split()
        if not w:
            continue
        if w[0] == 'pose':
            trial = int(w[1])
            person = (trial % 40 // 2) % 9
            data[sites[trial // 40]].append(((person, w[2]), list(map(float, w[3:]))))
        elif w[0] == 'bad':
            failures.add((seed, int(w[2])))
        elif w[0] == 'unbalanced':
            failures.add((seed, int(w[2][1:])))
        elif w[0] == 'trial':
            failures.add((seed, int(w[1])))
        elif w[0] == 'usec':
            hist = list(map(int, w[1:]))
            bins.update(dict(enumerate(hist)))
            ticks = sum(hist)
            frames += ticks
        elif w[0] == 'thread':
            cost += ticks * float(w[3])
        elif w[0] == 'FAIL':
            print(seed, s)

assert frames and sum(map(len, data.values())) == 200 * runs
for site, rows in data.items():
    report(site, rows)
report('all', sum(data.values(), []))
rank = frames * 99 // 100
for us in sorted(bins):
    rank -= bins[us]
    if rank < 0:
        break
print(runs, 'seeds', runs * 100, 'stops', len(failures), 'failed',
      sum(400 <= s <= 699 for s, i in failures), 'in 400–699')
print(frames, 'frames, mean ms', cost / frames, 'p99 us', us)
print(sorted(failures))
