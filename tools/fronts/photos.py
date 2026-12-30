"""Rank outward, unblocked views and send wall planes to the rectifier."""
import argparse
import collections
from html import escape
import json
import math
from pathlib import Path
import subprocess

CELL = 32


def cells(x, z, r):
    for i in range(int((x-r)//CELL), int((x+r)//CELL)+1):
        for j in range(int((z-r)//CELL), int((z+r)//CELL)+1):
            yield i, j


def inventory(path):
    sides, obstacles = {}, collections.defaultdict(list)
    for line in path.read_text().splitlines():
        row = line.split()
        if row[0] == 'ring':
            points = [tuple(map(float, p.split(','))) for p in row[2:]]
            for (x,z),(u,v) in zip(points, points[1:]+points[:1]):
                for key in cells((x+u)/2, (z+v)/2, max(abs(u-x),abs(v-z))/2+45):
                    obstacles[key].append((x,z,u-x,v-z,row[1]))
        elif row[0].isdigit():
            sides['.'.join(row[:2])] = list(map(float,row[2:10]))
    return sides, obstacles


def visible(x, z, dx, dz, obstacles):
    # Test the open segment. The last few cm belong to the target wall.
    for a,b,u,v in obstacles:
        det = dx*v-dz*u
        if abs(det) < 1e-6:
            continue
        t = ((a-x)*v-(b-z)*u)/det
        if .005 < t < .993 and 0 <= ((a-x)*dz-(b-z)*dx)/det <= 1:
            return False
    return True


def rank(side, grid, walls, host):
    cx,cz,bx,bz,ax,az,w,h = side
    length = math.hypot(bx-ax,bz-az)
    if length < .1:
        return []
    ux,uz = (bx-ax)/length,(bz-az)/length
    candidates = []
    for cell in cells(cx,cz,w/2+42):
        for p in grid.get(cell, ()):
            x,z = p['at']
            normal = (z-az)*ux-(x-ax)*uz
            if not 1.5 < normal < 42:
                continue
            pano = p['fov']==360
            yaw = math.radians(p['azimuth'])
            f = p['size'][0]/(2*math.pi if pano else 2*math.tan(math.radians(p['fov']/2)))
            samples = []
            for k in range(7):
                d = length*(k+.5)/7
                dx,dz = ax+d*ux-x, az+d*uz-z
                r = math.hypot(dx,dz)
                incidence = normal/r
                if r > 45 or incidence < .24:
                    continue
                forward = dx*math.sin(yaw)-dz*math.cos(yaw)
                if not pano and forward/r < math.cos(math.radians(p['fov']*.48)):
                    continue
                # Resolution across the wall, and fraction of its height in frame.
                density = f*incidence/r
                height = 1 if pano else min(1,(2.4+forward*p['size'][1]/(2*f))/h)
                if density < 12:
                    continue
                samples.append((k,dx,dz,min(100,density)*height*incidence,height))
            if samples:
                candidates.append((sum(q[3] for q in samples),p,samples))
    best = []
    for upper,p,samples in sorted(candidates, key=lambda q:-q[0]):
        if len(best)>=12 and upper <= best[-1][0]:
            break
        x,z = p['at']
        mx,mz=(x+cx)/2,(z+cz)/2
        reach=math.hypot(x-cx,z-cz)/2+w/2
        near = [e[:4] for e in walls.get((int(x//CELL),int(z//CELL)),())
                if e[4]!=host and abs(e[0]-mx)<reach+abs(e[2]) and abs(e[1]-mz)<reach+abs(e[3])]
        clear = [q for q in samples if visible(x,z,q[1],q[2],near)]
        if clear:
            best.append((sum(q[3] for q in clear),p,clear))
            best.sort(key=lambda q:-q[0])
            best = best[:12]
    return best


def choose(best, number):
    covered = set()
    for _ in range(min(number,len(best))):
        q = max(best,key=lambda b:sum(s[3]*(.15 if s[0] in covered else 1) for s in b[2]))
        yield q
        covered.update(s[0] for s in q[2])
        best.remove(q)


def gallery(out, sheets):
    # Keep the source and provenance beside the preview, never in a game asset.
    html = ["""<!doctype html><meta charset="utf-8"><title>Street elevations</title>
<style>body {font:16px system-ui; max-width:1550px; margin:auto; padding:2rem}
article {break-inside:avoid; border-top:1px solid #bbb; padding:1rem 0 2rem}
section {display:flex; align-items:end; gap:2%} figure {margin:0; width:49%}
img {display:block; max-height:75vh; width:100%; object-fit:contain}
small,figcaption {display:block; margin-top:.5rem; color:#555}</style>
<h1>Street elevations</h1><p>Metres from the left end, facing the wall.
Check corners and eaves before using a scale. Black marks missing coverage.</p>"""]
    for name, x, z, width, height, views in sheets:
        game = out / (name + '-game.svg')
        if out != Path('.out/fronts').resolve():
            original = Path('.out/fronts') / game.name
            if original.exists():
                game.write_bytes(original.read_bytes())
        html.append(f'<article id="{name}"><b>front {x:.2f} {z:.2f}</b>'
                    f' · {width:.2f} m wide · eaves {height:.2f} m · {name}')
        if not views:
            html.append('<p>No clear view in these files.</p>')
        for path, photo in views:
            credit = ', '.join(photo.get('by', []))
            caption = ' · '.join([photo['name'], photo.get('taken', '')[:10],
                                  credit, photo.get('licence', '')])
            html.append(f'<section><figure><a href="{escape(path.name)}.jpg">'
                        f'<img loading="lazy" src="{escape(path.name)}.jpg"></a>'
                        f'<figcaption>{escape(caption)}</figcaption></figure>')
            if game.exists():
                html.append(f'<figure><img loading="lazy" src="{game.name}">'
                            '<figcaption>Current painted mesh</figcaption></figure>')
            html.append('</section>')
        html.append('</article>')
    (out / 'index.html').write_text('\n'.join(html), encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('catalog',nargs='+',type=Path)
    parser.add_argument('--out',default='.out/fronts',type=Path)
    parser.add_argument('--box',type=float,nargs=4,default=(-1e6,-1e6,1e6,1e6))
    parser.add_argument('--only',nargs='+')
    parser.add_argument('--views',type=int,default=3)
    parser.add_argument('--scale',type=int,default=30)
    parser.add_argument('--list',action='store_true')
    parser.add_argument('--poses',type=Path,help='JSON file mapping filenames to [x,z,yaw,eye,pitch up]')
    args = parser.parse_args()
    out = args.out.resolve()
    if not out.is_relative_to(Path('.out').resolve()):
        parser.error('use a directory under .out')
    if args.scale <= 0 or args.views <= 0:
        parser.error('scale and views must be positive')
    out.mkdir(parents=True, exist_ok=True)
    work = Path('.out/fronts')
    sides,walls = inventory(work/'runs')
    sheets = []
    grid = collections.defaultdict(list)
    poses = json.loads(args.poses.read_text()) if args.poses else {}
    for file in args.catalog:
        for i,p in enumerate(json.loads(file.read_text())):
            if not p.get('fov') or p.get('azimuth') is None or not p.get('size'):
                continue
            p['name'] = file.parent.name+str(i)
            if 'file' in p:
                p['path'] = file.parent/p['file']
                if not args.list and not p['path'].is_file():
                    continue
                if p['file'] in poses:
                    x,z,p['azimuth'],p['eye'],p['up'] = poses[p['file']]
                    p['at'] = x,z
            grid[next(cells(*p['at'],0))].append(p)
    jobs = collections.defaultdict(list)
    total = any_view = good = 0
    x0,z0,x1,z1=args.box
    for name,side in sorted(sides.items(),key=lambda q:q[1][1]):
        x,z,bx,bz,ax,az,w,h = side
        if not (x0<=x<=x1 and z0<=z<=z1) or (args.only and name not in args.only):
            continue
        total += 1
        best = rank(side,grid,walls,name.split(".")[0])
        any_view += bool(best)
        usable = any(len(q)>=4 and s>=100 and max(t[4] for t in q)>=.6 for s,_,q in best)
        good += usable
        print(name, '%.2f %.2f %.2fx%.2f'%(x,z,w,h), '+' if usable else '-',
              *['%s/%d'%(p['name'],s) for s,p,q in best[:4]])
        views = []
        sheets.append((name, x, z, w, h, views))
        for j,(score,p,q) in enumerate(choose(best,args.views)):
            if args.list or 'path' not in p:
                continue
            path = out/(name+'-'+str(j)+'-'+p['name'])
            views.append((path, p))
            jobs[p['path']].append([path,*p['at'],p['azimuth'],p.get('eye',1.9 if p['fov']==360 else 2.5),
                                     p.get('up',0),p['fov'],ax,az,bx,bz,w,h,args.scale,int('eye' not in p)])
    print(total,'fronts,',any_view,'partial or better,',good,'usable by geometry')
    for photo,batch in jobs.items():
        subprocess.run([work/'sheet',photo],input=''.join(' '.join(map(str,q))+'\n' for q in batch),
                       text=True,check=True)
    if not args.list:
        gallery(out, sheets)


if __name__=='__main__':
    main()
