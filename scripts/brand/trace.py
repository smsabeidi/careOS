"""Trace an alpha mask into smooth SVG cubic paths. stdlib only."""
import math
from collections import deque

def mask_from(w, h, rgba, thr=128):
    return bytearray(1 if rgba[i*4+3] >= thr else 0 for i in range(w*h))

def label(w, h, m, target):
    """4-connected components of cells equal to `target`. Returns (labels, count)."""
    lab = [0]*(w*h)
    n = 0
    for s in range(w*h):
        if m[s] != target or lab[s]:
            continue
        n += 1
        q = deque([s]); lab[s] = n
        while q:
            p = q.popleft()
            x, y = p % w, p // w
            for nx, ny in ((x-1,y),(x+1,y),(x,y-1),(x,y+1)):
                if 0 <= nx < w and 0 <= ny < h:
                    q2 = ny*w+nx
                    if m[q2] == target and not lab[q2]:
                        lab[q2] = n; q.append(q2)
    return lab, n

def rings_from_mask(w, h, m):
    """All closed boundary rings of the solid region, as integer corner points.

    Emits one directed unit edge per solid-cell side whose neighbour is empty,
    oriented so solid stays on the left, then chains edges head-to-tail. O(n),
    no search, no stopping-criterion subtleties.
    """
    edges = {}          # start corner -> list of end corners
    def add(a, b):
        edges.setdefault(a, []).append(b)
    def solid(x, y):
        return 0 <= x < w and 0 <= y < h and m[y*w+x] == 1
    for y in range(h):
        row = y*w
        for x in range(w):
            if m[row+x] != 1:
                continue
            # corners: (x,y) tl, (x+1,y) tr, (x+1,y+1) br, (x,y+1) bl
            if not solid(x, y-1): add((x, y), (x+1, y))          # top: left to right
            if not solid(x+1, y): add((x+1, y), (x+1, y+1))      # right: down
            if not solid(x, y+1): add((x+1, y+1), (x, y+1))      # bottom: right to left
            if not solid(x-1, y): add((x, y+1), (x, y))          # left: up
    rings = []
    while edges:
        a = next(iter(edges))
        ring = [a]
        cur = a
        while True:
            outs = edges.get(cur)
            if not outs:
                break
            nxt = outs.pop()
            if not outs:
                del edges[cur]
            if nxt == a:
                break
            ring.append(nxt)
            cur = nxt
        if len(ring) > 8:
            rings.append(ring)
    rings.sort(key=len, reverse=True)
    return rings

def collapse(pts):
    """Drop collinear runs."""
    out = []
    n = len(pts)
    for i in range(n):
        a, b, c = pts[i-1], pts[i], pts[(i+1) % n]
        if (b[0]-a[0])*(c[1]-b[1]) != (b[1]-a[1])*(c[0]-b[0]):
            out.append(b)
    return out

def rdp(pts, eps):
    """Ramer-Douglas-Peucker on a closed ring."""
    def seg(points):
        if len(points) < 3:
            return points
        a, b = points[0], points[-1]
        ax, ay = a; bx, by = b
        dx, dy = bx-ax, by-ay
        nrm = math.hypot(dx, dy) or 1.0
        best, bi = -1.0, 0
        for i in range(1, len(points)-1):
            px, py = points[i]
            d = abs(dy*px - dx*py + bx*ay - by*ax) / nrm
            if d > best:
                best, bi = d, i
        if best <= eps:
            return [a, b]
        return seg(points[:bi+1])[:-1] + seg(points[bi:])
    # split the ring at two far-apart anchors so RDP has stable endpoints
    n = len(pts)
    half = n // 2
    a = seg(pts[:half+1])
    b = seg(pts[half:] + [pts[0]])
    return a[:-1] + b[:-1]

def to_bezier(pts, tension=1.0):
    """Closed Catmull-Rom through pts -> cubic bezier segments."""
    n = len(pts)
    segs = []
    for i in range(n):
        p0 = pts[(i-1) % n]; p1 = pts[i]; p2 = pts[(i+1) % n]; p3 = pts[(i+2) % n]
        c1 = (p1[0] + (p2[0]-p0[0])/6.0*tension, p1[1] + (p2[1]-p0[1])/6.0*tension)
        c2 = (p2[0] - (p3[0]-p1[0])/6.0*tension, p2[1] - (p3[1]-p1[1])/6.0*tension)
        segs.append((c1, c2, p2))
    return pts[0], segs

def fmt(v, prec=2):
    s = f'{v:.{prec}f}'.rstrip('0').rstrip('.')
    return s if s not in ('-0', '') else '0'

def path_d(rings, prec=2):
    parts = []
    for ring in rings:
        start, segs = to_bezier(ring)
        parts.append(f'M{fmt(start[0],prec)} {fmt(start[1],prec)}')
        for c1, c2, p in segs:
            parts.append(f'C{fmt(c1[0],prec)} {fmt(c1[1],prec)} {fmt(c2[0],prec)} {fmt(c2[1],prec)} {fmt(p[0],prec)} {fmt(p[1],prec)}')
        parts.append('Z')
    return ''.join(parts)
