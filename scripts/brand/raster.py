"""Flatten cubic beziers and scanline-fill, for verifying a trace. stdlib only."""
def flatten(start, segs, steps=16):
    pts = [start]
    cur = start
    for c1, c2, p in segs:
        for i in range(1, steps+1):
            t = i/steps; mt = 1-t
            x = mt**3*cur[0] + 3*mt*mt*t*c1[0] + 3*mt*t*t*c2[0] + t**3*p[0]
            y = mt**3*cur[1] + 3*mt*mt*t*c1[1] + 3*mt*t*t*c2[1] + t**3*p[1]
            pts.append((x, y))
        cur = p
    return pts

def fill_mask(polys, w, h, ss=2):
    """Even-odd scanline fill with ss x ss supersampling -> coverage 0..1 per pixel."""
    W, H = w*ss, h*ss
    acc = bytearray(W*H)
    edges = []
    for poly in polys:
        n = len(poly)
        for i in range(n):
            x0, y0 = poly[i]; x1, y1 = poly[(i+1) % n]
            if y0 != y1:
                edges.append((x0*ss, y0*ss, x1*ss, y1*ss))
    for yy in range(H):
        yc = yy + 0.5
        xs = []
        for x0, y0, x1, y1 in edges:
            if (y0 <= yc < y1) or (y1 <= yc < y0):
                xs.append(x0 + (yc - y0) * (x1 - x0) / (y1 - y0))
        xs.sort()
        for i in range(0, len(xs) - 1, 2):
            a = max(0, int(xs[i] + 0.5)); b = min(W, int(xs[i+1] + 0.5))
            for x in range(a, b):
                acc[yy*W + x] = 1
    cov = [0.0]*(w*h)
    inv = 1.0/(ss*ss)
    for y in range(h):
        for x in range(w):
            s = 0
            for dy in range(ss):
                base = (y*ss+dy)*W + x*ss
                for dx in range(ss):
                    s += acc[base+dx]
            cov[y*w+x] = s*inv
    return cov
