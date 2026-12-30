#!/usr/bin/env python3 -I
"""Draws what TRACE=x,z,radius wrote down (Sources/TownTrace.swift): trace.py <run folder> <out.png> t0 [step [pictures]] : several moments side by side, north up."""
import sys, os, math, subprocess
d, out, t0 = sys.argv[1], sys.argv[2], float(sys.argv[3]); step = float(sys.argv[4]) if len(sys.argv) > 4 else 5; n = int(sys.argv[5]) if len(sys.argv) > 5 else 4
box = [float(x) for x in os.environ.get("BOX", "").split(",")] if os.environ.get("BOX") else None
g, E, N = [], [], {}
for l in open(d + "/ground.txt"):
    p = l.split()
    if l[0] == 'g': g.append(l[2:].rstrip("\n"))
    elif l[0] == 'e': E.append(p)
    elif l[0] == 'n': N[int(p[1])] = p
cx, cz, far = [float(x) for x in os.environ.get("AT", "1055,-247,75").split(",")]
cars = {}
for l in open(d + "/cars.txt"):
    p = l.split(" ", 10); cars.setdefault(round(float(p[0]) * 2) / 2, []).append(l)
col = {'.': '#8a8a8a', '=': '#b9b9b9', ':': '#8f8578', 'w': '#e6dfc8', 'i': '#d9c98a', 'q': '#e9e2d2', 'H': '#6b4f3a', 'm': '#a0a0b0', '#': '#444444', '?': '#ffffff'}
k = 9.0; x0, z0, x1, z1 = box or (cx - far, cz - far, cx + far, cz + far); w, h = (x1 - x0) * k, (z1 - z0) * k; cols = 2 if n > 1 else 1; rows = (n + cols - 1) // cols
s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w*cols:.0f}" height="{h*rows:.0f}" font-family="Helvetica">']
for i in range(n):
    t = min(cars, key=lambda q: abs(q - (t0 + i * step))); ox, oy = (i % cols) * w, (i // cols) * h
    s.append(f'<svg x="{ox}" y="{oy}" width="{w}" height="{h}">')
    X = lambda x: (x - x0) * k
    Y = lambda z: (z - z0) * k
    for r, row in enumerate(g):
        z = cz - far + r * 0.5; a = 0
        if z < z0 - 1 or z > z1 + 1: continue
        while a < len(row):
            b = a
            while b < len(row) and row[b] == row[a]: b += 1
            s.append(f'<rect x="{X(cx-far+a*0.5-0.25):.1f}" y="{Y(z-0.25):.1f}" width="{(b-a)*0.5*k+0.5:.1f}" height="{0.5*k+0.5:.1f}" fill="{col.get(row[a],"#fff")}"/>'); a = b
    for p in E:
        ax, az, bx, bz, half, sh = map(float, p[6:12]); L = math.hypot(bx - ax, bz - az) or 1; dx, dz = (bx - ax) / L, (bz - az) / L; ones = p[5] == '1'
        s.append(f'<line x1="{X(ax):.1f}" y1="{Y(az):.1f}" x2="{X(bx):.1f}" y2="{Y(bz):.1f}" stroke="#ffffff" stroke-width="1"/>')
        for o in [float(q) for q in p[15].split(",")]:
            for sgn in ([1] if ones or o == 0 else [1, -1]):
                f = o * sgn + sh; s.append(f'<line x1="{X(ax-dz*f):.1f}" y1="{Y(az+dx*f):.1f}" x2="{X(bx-dz*f):.1f}" y2="{Y(bz+dx*f):.1f}" stroke="{"#1f6fff" if sgn > 0 else "#ff8c1a"}" stroke-width="1" stroke-dasharray="4,4"/>')
        s.append(f'<text x="{X((ax+bx)/2):.1f}" y="{Y((az+bz)/2):.1f}" font-size="9" fill="#ffffff">{p[1]}</text>')
    for m in N.values(): s.append(f'<circle cx="{X(float(m[2])):.1f}" cy="{Y(float(m[3])):.1f}" r="{4 if m[4]=="1" else 2}" fill="{"#ff3030" if m[4]=="1" else "#ffffff"}"/>')
    for l in cars[t]:
        p = l.split(" ", 21); id, x, z, hd, sp, hl, hw, who = p[1], *map(float, p[3:9]), p[9].strip(); fx, fz = math.sin(hd), math.cos(hd)
        c = {'me': '#ff2fd0', 'parked': '#cfcfcf', 'cruise': '#39d353'}.get(who, '#ffffff'); more = ""
        if who in ('me', 'cruise') and len(p) > 19:
            if float(p[11]) > 4: c = '#ff2fd0' if who == 'me' else '#ffd21f'
            if p[18] != '-1': c = '#ff6a3d'
            more = (f' b{p[17]}' if p[17] != '-1' else '') + (f' G{p[18]}' if p[18] != '-1' else '') + (' J' if p[14] == '1' else '') + (f' back{p[15]}' if p[15] != '0' else '') + (f' {float(p[11]):.0f}s' if float(p[11]) > 4 else '')
        q = [(x + fx * a * hl - fz * b * hw, z + fz * a * hl + fx * b * hw) for a, b in ((1.0, 0), (0.6, 1), (-1, 1), (-1, -1), (0.6, -1))]
        s.append(f'<polygon points="{" ".join(f"{X(a):.1f},{Y(b):.1f}" for a, b in q)}" fill="{c}" stroke="#000" stroke-width="0.8"/>')
        if who != 'parked': s.append(f'<text x="{X(x)-8:.1f}" y="{Y(z)+3:.1f}" font-size="11" font-weight="bold" fill="#000">{id}</text><text x="{X(x)+12:.1f}" y="{Y(z)-8:.1f}" font-size="10" fill="#002">{more}</text>')
        if who in ('me', 'cruise') and len(p) > 21:
            pts = [q.split(",")[:2] for q in p[21].split(" |")[0].split(";") if q]
            if pts and (who == 'me' or float(p[6]) < 9): s.append(f'<polyline points="{X(x):.1f},{Y(z):.1f} ' + " ".join(f'{X(float(a)):.1f},{Y(float(b)):.1f}' for a, b in pts) + f'" fill="none" stroke="{c}" stroke-width="1.4" opacity="0.8"/>')
    s.append(f'<text x="6" y="18" font-size="16" font-weight="bold" fill="#000">t {t}</text></svg>')
s.append('</svg>'); open(out + ".svg", "w").write("\n".join(s)); subprocess.run(["sips", "-s", "format", "png", out + ".svg", "--out", out], capture_output=True); os.remove(out + ".svg")
