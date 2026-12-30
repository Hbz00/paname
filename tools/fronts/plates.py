"""Make measuring or proof plates. Run from the PANAME checkout."""
import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
from statistics import median, quantiles
import subprocess
import sys
import time

TOOLS = Path('tools/fronts')
WORK = Path('.out/fronts')
CACHE = WORK / 'camera'
EXE = WORK / 'plates'
CHECK = Path('.out/check/Settings')
INDEX = WORK / 'index.txt'
BOOK = Path(os.environ.get('PANAME_FRONTS', 'content/fronts'))
PERIOD = {1: 'before 1800', 2: '1800–1850', 3: '1851–1914', 5: '1915–1939', 6: '1940–1967', 7: 'after 1967'}


def line(*values):
    return ' '.join(map(str, values)) + '\n'


def quote(path):
    return json.dumps(str(path), ensure_ascii=False)


def stamp(path):
    return path.stat().st_mtime_ns if path.is_file() else 0


def digest(data):
    return hashlib.sha256(repr(data).encode()).hexdigest()[:24]


def native(mode, data):
    result = subprocess.run([EXE, mode], input=data, capture_output=True, text=True)
    if result.returncode:
        raise ValueError(result.stderr.strip() or f'{mode} failed ({result.returncode})')
    return result.stdout.splitlines()


def build(plan, proofs):
    # Only the selected meshes need a roof. Metadata still uses the same
    # repaired plan and pin attachment as --fronts, including across tile edges.
    sources = [TOOLS / name for name in ('plates.cpp', 'fit.cpp', 'camera.hpp')]
    if stamp(EXE) < max(map(stamp, sources)):
        turbo = []
        header = Path('/opt/homebrew/include/turbojpeg.h')
        if (header.is_file() and Path('/opt/homebrew/lib/libturbojpeg.dylib').is_file()
                and 'tj3SetScalingFactor' in header.read_text()):
            turbo = ['-DUSE_TURBOJPEG', '-I/opt/homebrew/include', '-L/opt/homebrew/lib', '-lturbojpeg']
        subprocess.run(['clang++', '-std=c++17', '-O3', *turbo, *sources[:2], '-framework', 'CoreGraphics',
                        '-framework', 'CoreFoundation', '-framework', 'CoreText', '-framework', 'ImageIO',
                        '-o', EXE], check=True)
    if stamp(CHECK) < max(map(stamp, [*Path('Sources').glob('*.swift'), TOOLS / 'FrontCheck.swift'])):
        subprocess.run(['zsh', 'tools/check.sh', '--fronts-only'], check=True)
    signature = digest([plan.resolve(), stamp(plan), str(BOOK), [(p.name, stamp(p)) for p in pages()], stamp(CHECK)])
    state = WORK / 'export.json'
    previous = json.loads(state.read_text()) if state.exists() else {}
    fresh = INDEX.is_file() and previous.get('signature') == signature
    available = set(previous['meshes']) if fresh else set()
    request = {k for k in proofs if k not in available or not (WORK / (k+'.mesh')).is_file()}
    if request or not fresh or not (WORK/'runs').is_file():
        file = WORK / 'request'
        file.write_text(''.join(line(k) for k in sorted(request)))
        subprocess.run([CHECK, '--fronts', plan, '--plates', file, '--all'], check=True)
        state.write_text(json.dumps(dict(signature=signature, meshes=sorted(available | request))))
    return signature


def pages():
    return sorted(BOOK.glob('*.txt'))


def metadata():
    blocks = {}
    for page in pages():
        for no, raw in enumerate(page.read_text().splitlines(), 1):
            value = raw.partition('#')[0].strip()
            if value.split()[:1] == ['front']:
                block = blocks[f'{page.name}:{no}'] = []
            if value:
                block.append(value)
    result = {}
    for row in INDEX.read_text().splitlines():
        key, year, period, floors, match, *points = row.split()
        result[key] = (year if year != '0' else PERIOD.get(int(period), 'unknown'), floors,
                       blocks.get(match, []), [tuple(map(float, q.split(','))) for q in points])
    return result


def wall(s):
    return line(*s[4:6], *s[2:4], s[7])


def catalogue(root):
    """Use the same sight lines as the survey sheets for volunteers' own JPEGs."""
    sys.dont_write_bytecode = True
    from photos import inventory, rank, choose, cells
    sides, walls = inventory(WORK/'runs')
    photos = {}
    grid = defaultdict(list)
    for i, r in enumerate(json.loads((root/'photos.json').read_text())):
        path = (root/r['file']).resolve()
        if not path.is_file():
            print(f'Missing {path}',file=sys.stderr)
            continue
        key = str(i)
        photos[key] = dict(r, id=key)
        grid[next(cells(*r['at'], 0))].append(photos[key])
    records = {}
    for k, side in sides.items():
        best = rank(side, grid, walls, k.split('.')[0])
        views = [[p['id'], score, [x[0] for x in samples]] for score,p,samples in choose(best,3)]
        records[k] = dict(side=side, views=views)
    return dict(photos=photos, sides=records, tiles={})


class Store:
    def __init__(self, directory):
        self.root = directory.resolve()
        custom = not (directory/'plan.json').is_file() and (directory/'photos.json').is_file()
        data = catalogue(directory) if custom else json.loads((directory / 'plan.json').read_text())
        self.sides = data['sides']
        self.photos = data['photos']
        self.tiles = data['tiles']
        self.assigned = defaultdict(list)
        self.nearby = defaultdict(list)
        self.ends = [defaultdict(list), defaultdict(list)]
        for key, item in self.sides.items():
            for photo, *_ in item['views']:
                self.assigned[photo].append(key)
            x, z, bx, bz, ax, az, w, h = item['side']
            for i, p in enumerate(((ax, az), (bx, bz))):
                self.ends[i][math.floor(p[0]), math.floor(p[1])].append((p, key))
            for i in range(math.floor((x-w/2-40)/40), math.floor((x+w/2+40)/40)+1):
                for j in range(math.floor((z-w/2-40)/40), math.floor((z+w/2+40)/40)+1):
                    self.nearby[i, j].append(key)
        self.drives = defaultdict(list)
        self.times = {}
        self.files = {}
        # Snapshot the growing store. Only stat tiles for the requested
        # cameras, and only once per invocation.
        folders = set(os.listdir(self.root/'tiles')) if (self.root/'tiles').is_dir() else set()
        whole = set(os.listdir(self.root/'whole')) if (self.root/'whole').is_dir() else set()
        for photo, r in self.photos.items():
            if Path(photo).name != photo or photo in ('.', '..'):
                continue
            if custom:
                path = self.root/r['file']
            elif photo in self.tiles:
                folder = self.root/'tiles'/photo
                if photo not in folders:
                    continue
                path = folder
            else:
                path = self.root/'whole'/(photo+'.jpg')
                if path.name not in whole:
                    continue
            self.files[photo] = path
            try:
                # Only intervals within a drive matter. Avoid a trip through
                # the local timezone for each photo without a UTC offset.
                when = datetime.fromisoformat(r['taken'].replace('Z', '+00:00'))
                if when.tzinfo is None:
                    when = when.replace(tzinfo=timezone.utc)
                t = when.timestamp()
            except (KeyError, ValueError, TypeError, AttributeError):
                continue
            self.times[photo] = t
            drive = (str(r.get('by')), tuple(r['size']), int(t//30))
            self.drives[drive].append((t, photo))
        self.peers = {}
        for (by, size, bucket), group in list(self.drives.items()):
            local = sum((self.drives.get((by, size, b), []) for b in range(bucket-1, bucket+2)), [])
            for t, photo in group:
                candidates = []
                for u, other in local:
                    if photo == other or abs(u-t)>18:
                        continue
                    d = math.dist(self.photos[photo]['at'], self.photos[other]['at'])
                    if d<26:
                        candidates.append((d, other))
                self.peers[photo] = [k for _, k in sorted(candidates)[:2]]
        self.inputs = {}
        self.fits = {}
        self.extra = {}
        self.errors = []

    def error(self, key, error):
        self.errors.append(key)
        print(f'{key}  {error}', file=sys.stderr)

    def neighbours(self, key):
        s = self.sides[key]['side']
        names = []
        for i, p in enumerate((s[4:6], s[2:4])):
            near = []
            for x in range(math.floor(p[0])-2, math.floor(p[0])+3):
                for z in range(math.floor(p[1])-2, math.floor(p[1])+3):
                    for other, name in self.ends[1-i][x,z]:
                        d = math.dist(other, p)
                        if name != key and d<1.6:
                            near.append((d, name))
            names.append(min(near)[1] if near else '–')
        return names

    def visible(self, photo):
        # Angular depth buffer, so a block behind another block doesn't
        # vote for the same pixels. Always retain the catalogue sight lines.
        x,z = self.photos[photo]['at']
        front = {}
        for key in self.nearby[math.floor(x/40),math.floor(z/40)]:
            cx,cz,bx,bz,ax,az,w,h = self.sides[key]['side']
            if math.hypot(x-cx,z-cz)>36+w/2 or w<.2:
                continue
            d = ((z-az)*(bx-ax)-(x-ax)*(bz-az))/w
            if d<1.2:
                continue
            steps = int(w/.22)+1
            for k in range(steps):
                f = (k+.5)/steps
                u, v = ax-x+f*(bx-ax), az-z+f*(bz-az)
                r = math.hypot(u,v)
                if r>38 or r>3.8*d:
                    continue
                a = round(math.atan2(v,u)*90/math.pi)%180
                if a not in front or r<front[a][0]:
                    front[a] = (r,key)
        visible = set(self.assigned[photo])
        counts = defaultdict(int)
        for _,key in front.values():
            counts[key] += 1
            if counts[key]>=3:
                visible.add(key)
        return ''.join(wall(self.sides[k]['side']) for k in sorted(visible))

    def prepare(self, photo):
        r = self.photos[photo]
        path = self.files[photo]
        tiles = self.tiles.get(photo, [])
        available = []
        times = []
        if tiles:
            for x,y in tiles:
                t = stamp(path/f'{x}_{y}.jpg')
                if t:
                    available.append((x,y))
                    times.append(t)
            if not available:
                return
        else:
            times.append(stamp(path))
        source = line(quote(path), r['fov'], r['size'][0], len(available), *(x for q in available for x in q))
        height = r.get('eye', 2.45 if tiles or r['fov']!=360 else 1.85)
        start = [*r['at'], r['azimuth'], height, r.get('up', 0), r.get('roll', 0)]
        walls = self.visible(photo)
        signature = digest((source, times, start, walls, stamp(EXE)))
        self.inputs[photo] = source, start, walls, signature

    def rough(self, photo):
        try:
            source, start, walls, signature = self.inputs[photo]
            path = CACHE / (signature+'.fit')
            if path.is_file():
                output = path.read_text()
            else:
                output = native('fit', source+line(*start)+walls)[0]
                path.write_text(output)
            self.fits[photo] = list(map(float, output.split()))
        except Exception as error:
            self.error(photo, error)

    def fill_gap(self, key):
        # Some long runs were sampled only at their ends. A whole panorama
        # from the same pass, taken between those stations, can cover the
        # missing middle. Keep its original bundle so its pose never depends
        # on which names the user requested.
        item = self.sides[key]
        cx,cz,bx,bz,ax,az,w,h = item['side']
        if w<=26 or len(item['views'])!=2:
            return
        ids = [i for i,*_ in item['views']]
        if any(i not in self.files or i in self.tiles or self.photos[i]['fov']!=360 for i in ids):
            return
        def local(i):
            x,z = self.photos[i]['at']
            return ((x-ax)*(bx-ax)+(z-az)*(bz-az))/w, ((z-az)*(bx-ax)-(x-ax)*(bz-az))/w
        (lo,d0),(hi,d1) = sorted(map(local,ids))
        if hi-lo<14 or min(d0,d1)<1.5:
            return
        t,u = map(self.times.get,ids)
        if t is None or u is None or abs(t-u)>20:
            return
        candidates = []
        for i in self.files:
            r = self.photos[i]
            if i in self.tiles or r['fov']!=360 or r.get('by')!=self.photos[ids[0]].get('by'):
                continue
            s,d = local(i)
            if not lo+4<s<hi-4 or d<1.5 or abs(d-(d0+(d1-d0)*(s-lo)/(hi-lo)))>1.3:
                continue
            v = self.times.get(i)
            if v is not None and min(t,u)<=v<=max(t,u):
                samples = [j for j in range(7) if abs((j+.5)*w/7-s)<3*d]
                if samples:
                    candidates.append((abs(s-(hi+lo)/2),i,samples))
        if candidates:
            _,i,samples = min(candidates)
            self.extra[key] = [i,0,samples]

    def views(self,key):
        return self.sides[key]['views'] + ([self.extra[key]] if key in self.extra else [])

    def components(self, names):
        seen = set()
        for key in names:
            for i,*_ in self.views(key):
                if i in seen or i not in self.files:
                    continue
                group = set()
                queue = [i]
                while queue:
                    j = queue.pop()
                    if j in seen or j not in self.files:
                        continue
                    seen.add(j)
                    group.add(j)
                    for k in self.assigned[j]:
                        queue.extend(q[0] for q in self.sides[k]['views'])
                # A volunteer catalogue can link an entire drive. Bound
                # the number of simultaneous previews in the native solver.
                if len(group) <= 25:
                    yield sorted(group)
                else:
                    ordered = sorted(group, key=lambda k: (self.times.get(k, 0), self.photos[k]['at'], k))
                    for start in range(0, len(ordered), 25):
                        yield ordered[start:start+25]

    def prior(self, photo):
        source, start, walls, _ = self.inputs[photo]
        peers = [k for k in self.peers.get(photo, []) if k in self.fits and self.fits[k][6]>.24]
        eye = median([start[3],self.fits[photo][3]]+[self.fits[k][3] for k in peers])
        yaw = median([self.fits[k][2]-self.inputs[k][1][2] for k in [photo,*peers]])
        return source+line(*start)+line(eye,yaw,len(peers),*self.fits[photo][2:7])+line(len(walls.splitlines()))+walls

    def bundle(self, group):
        try:
            ids = [i for i in group if i in self.fits]
            if not ids:
                return
            ties = []
            for j, photo in enumerate(ids):
                for key in self.assigned[photo]:
                    for other,*_ in self.sides[key]['views']:
                        if other in ids and ids.index(other)>j:
                            drive = float(other in self.peers.get(photo, []) or photo in self.peers.get(other, []))
                            ties.append(line(j,ids.index(other),drive)+wall(self.sides[key]['side']))
            data = line(len(ids))+''.join(self.prior(i) for i in ids)+''.join(ties)
            path = CACHE/(digest((data,[self.inputs[i][3] for i in ids]))+'.json')
            if path.is_file():
                fitted = json.loads(path.read_text())
            else:
                result = native('bundle', data)
                fitted = {i:list(map(float,v.split())) for i,v in zip(ids,result)}
                if len(fitted)!=len(ids):
                    raise ValueError('incomplete camera solution')
                path.write_text(json.dumps(fitted))
            self.poses.update(fitted)
        except Exception as error:
            self.error(group[0], error)

    def fit(self, names, pool):
        self.extra = {}
        for key in names:
            try:
                self.fill_gap(key)
            except Exception as error:
                self.error(key, error)
        groups = list(self.components(names))
        ids = set(i for g in groups for i in g)
        ids.update({k for i in ids for k in self.peers.get(i, [])})
        for i in sorted(ids):
            try:
                self.prepare(i)
            except Exception as error:
                self.error(i, error)
        list(pool.map(self.rough, self.inputs))
        self.poses = {}
        list(pool.map(self.bundle, groups))

    def caption(self, key, meta, views, details):
        s = self.sides[key]['side']
        year, floors, entry, points = meta
        left, right = self.neighbours(key)
        same = all(n.split('.')[0] == key.split('.')[0] for n in (left, right))
        corner = 'no'
        if same and s[6]<10:
            corner = 'rounded' if len(points)>2 or any(self.sides[n]['side'][6]<5 for n in (left,right)) else 'cut'
        rows = [f'front {s[0]:.3f} {s[1]:.3f}',
                f'Width {s[6]:.2f} m · eaves {s[7]:.2f} m · plan {year}, {floors} storeys',
                f'Left {left} · right {right} · corner estimate {corner}']
        for part in details:
            n, ppm, *pairs = part.split()
            labels = []
            for i,q in zip(pairs[::2],pairs[1::2]):
                photo = views[int(i)]
                r = self.photos[photo]
                score = self.poses[photo][6] * min(1,math.sqrt(float(q)/.65))
                by = r.get('by', [])
                labels.append(f"{str(r.get('taken','?'))[:10]} confidence {score:.2f} "
                              f"{', '.join(by) if isinstance(by,list) else by} {r.get('licence','')} [{photo}]")
            rows.append(f'{n} · {float(ppm):.1f} px/m · ' + ' | '.join(labels))
        rows.extend(['Current entry', *entry] if entry else ['No entry'])
        return '\n'.join(rows)+'\n'

    def audit(self, key):
        try:
            item = self.sides[key]
            views = [i for i,*_ in self.views(key) if i in self.poses][:2]
            if len(views)<2:
                return []
            data = wall(item['side'])
            for i in views:
                data += line(*self.inputs[i][1],*self.poses[i][:6])
            data += ''.join(self.inputs[i][0] for i in views)
            return [list(map(float, row.split())) for row in native('audit', data)]
        except Exception as error:
            self.error(key,error)
            return []

    def rate(self, key, mode='rate'):
        """Where the game's edges lie on the photograph: see rate() and match() in plates.cpp."""
        try:
            item, meta = self.sides[key], self.index[key]
            views = [i for i,*_ in self.views(key) if i in self.poses]
            mesh = WORK/(key+'.mesh')
            if not views or not meta[2] or not mesh.is_file():
                return []
            points = meta[3]
            segments = [line(*a,*b,item['side'][7]) for a,b in zip(points,points[1:]) if math.dist(a,b)>.001]
            data = line(quote(mesh),len(segments))+''.join(segments)+line(len(views))
            for i, _, samples in self.views(key):
                if i in views:
                    data += line(*self.poses[i][:7],sum(1<<x for x in samples))+self.inputs[i][0]
            pin = meta[2][0].split()[1:3]
            if mode == 'match':
                return [' '.join([key,*pin,f"{item['side'][6]:.1f}",*row.split()[1:],views[int(row.split()[0])]]) for row in native('match', quote('')+' '+data)]
            rows = []
            for part in native('rate', quote('')+' '+data):
                q = part.split()
                k = len(q)-12
                sight = max(map(float,q[3:k:2]))
                rows.append(' '.join([key,q[0],*pin,f"{item['side'][6]:.1f}",f'{sight:.2f}',*(f'{float(v):.2f}' for v in q[k:])]))
            return rows
        except Exception as error:
            self.error(key,error)
            return []

    def render(self, key):
        try:
            item = self.sides[key]
            meta = self.index[key]
            views = [i for i,*_ in self.views(key) if i in self.poses]
            if not views:
                raise ValueError('no readable photographs yet')
            mesh = WORK/(key+'.mesh') if self.proof else ''
            if mesh and not mesh.is_file():
                raise ValueError('no game mesh')
            points = meta[3]
            segments = [line(*a,*b,item['side'][7]) for a,b in zip(points,points[1:]) if math.dist(a,b)>.001]
            data = line(quote(mesh),len(segments))+''.join(segments)+line(len(views))
            for i, _, samples in self.views(key):
                if i in views:
                    data += line(*self.poses[i][:7],sum(1<<x for x in samples))+self.inputs[i][0]
            out = self.out
            signature = digest((data, meta, item, self.neighbours(key), self.build_id if mesh else None,
                                stamp(Path(__file__)), [(self.inputs[i][3], self.photos[i]) for i in views]))
            status = CACHE / f'{out.name}-{key}'
            if status.is_file():
                old,*files = status.read_text().splitlines()
                if old==signature and all((out/f).is_file() for f in files):
                    return 'cached'
            tmp = out/f'.{key}-{os.getpid()}'
            try:
                details = native('render', quote(tmp)+' '+data)
            except Exception:
                for partial in out.glob(tmp.name+'*.jpg'):
                    partial.unlink()
                raise
            files = []
            for n in range(len(details)):
                suffix = (f'-{n+1}' if len(details)>1 else '')+'.jpg'
                Path(str(tmp)+suffix).replace(out/(key+suffix))
                files.append(key+suffix)
            txt = key+'.txt'
            (out/txt).write_text(self.caption(key,meta,views,details))
            files.append(txt)
            status.write_text('\n'.join([signature,*files]))
            print(' '.join(str(out/f) for f in files[:-1]), flush=True)
            return 'made'
        except Exception as error:
            self.error(key,error)
            return 'failed'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    which = parser.add_mutually_exclusive_group(required=True)
    which.add_argument('--names',nargs='+')
    which.add_argument('--near',nargs=3,metavar=('X','Z','COUNT'))
    which.add_argument('--file',type=Path)
    parser.add_argument('--store',type=Path,default=Path('.out/mine'))
    parser.add_argument('--proof',action='store_true')
    parser.add_argument('--audit',action='store_true',help='also compare the first two available views')
    parser.add_argument('--rate',type=Path,metavar='TABLE',help='write how well each entry fits its photographs, no pictures')
    parser.add_argument('--match',type=Path,metavar='TABLE',help='write how many windows of each entry are in its photographs')
    parser.add_argument('--jobs',type=int,default=4)
    args = parser.parse_args()
    if args.jobs<1:
        parser.error('--jobs must be positive')
    start = time.monotonic()
    CACHE.mkdir(parents=True,exist_ok=True)
    tmp = Path('.out/tmp').resolve()
    tmp.mkdir(exist_ok=True)
    os.environ['TMPDIR'] = str(tmp)
    plan = Path(os.environ.get('PANAME_PLAN') or 'plans/sixth-1.plan')
    if not (args.store/'plan.json').exists() and (args.store/'photos.json').exists():
        with (WORK/'plates.lock').open('w') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            build(plan, [])
    store = Store(args.store)
    if args.near:
        x,z,n = args.near
        if int(n)<1:
            parser.error('COUNT must be positive')
        names = sorted(store.sides,key=lambda k:math.dist(store.sides[k]['side'][:2],(float(x),float(z))))[:int(n)]
    elif args.file:
        names = [k for row in args.file.read_text().splitlines() for k in row.partition('#')[0].split()]
    else:
        names = args.names
    valid = []
    for k in dict.fromkeys(names):
        if k in store.sides and re.fullmatch(r'\d+\.\d+',k):
            valid.append(k)
        else:
            store.error(k,'unknown side')
    args.proof = args.proof or bool(args.rate or args.match)
    store.proof = args.proof
    store.out = Path('.out/proof' if args.proof else '.out/plates')
    store.out.mkdir(exist_ok=True)
    with (WORK/'plates.lock').open('w') as lock, ThreadPoolExecutor(args.jobs) as pool:
        fcntl.flock(lock,fcntl.LOCK_EX)
        proofs = [k for k in valid if any(i in store.files for i,*_ in store.sides[k]['views'])]
        store.build_id = build(plan,proofs if args.proof else [])
        store.index = metadata()
        store.fit(valid,pool)
        if args.rate or args.match:
            mode = 'rate' if args.rate else 'match'
            rows = [row for group in pool.map(lambda k: store.rate(k,mode),valid) for row in group]
            (args.rate or args.match).write_text('\n'.join(rows)+'\n')
            print(f'{len(rows)} parts rated, {len(store.errors)} errors in {time.monotonic()-start:.2f} s',file=sys.stderr)
            return 0
        results = list(pool.map(store.render,valid))
        if args.audit:
            matches = list(pool.map(store.audit,valid))
            rows = [row for group in matches for row in group]
            print(f'{len(rows)} matched patches across {sum(map(bool,matches))}/{len(matches)} sides',file=sys.stderr)
            if len(rows)>1:
                for label,col in zip(('before X','before Y','after X','after Y'),zip(*rows)):
                    p90 = quantiles(col,n=10,method='inclusive')[8]
                    print(f'{label} median {median(col):.3f} m, p90 {p90:.3f} m',file=sys.stderr)
    print(f"{results.count('made')} made, {results.count('cached')} up to date, "
          f"{len(store.errors)} errors in {time.monotonic()-start:.2f} s",file=sys.stderr)
    return int(bool(store.errors))


if __name__=='__main__':
    sys.exit(main())
