# Brand source

`selmou-mark-source.png` is the **source of truth** for the Selmou AI mark: the
logo as delivered, 1261×1247, black silhouette on a genuine alpha channel.

Nothing in the app references this file at runtime. Every shipped asset is
derived from it by:

```bash
python3 scripts/brand/generate.py
```

which writes, and owns:

| Output | Used by |
|---|---|
| `apps/web/src/components/brand-mark.generated.ts` | `<BrandLogo>` — one path, `fill="currentColor"` |
| `apps/web/public/icon.svg` | `layout.tsx` metadata + `manifest.webmanifest` |
| `apps/web/public/icon-{180,192,512}.png` | Apple touch icon, home-screen and maskable icons |

Do not hand-edit any of those. Replace the source PNG (or change the generator's
constants) and re-run — the run fails if the traced path drifts from the source
silhouette, so a bad source is caught rather than shipped.

The generator has no third-party dependencies: `scripts/brand/png.py` decodes and
encodes PNG with `zlib` alone, because this machine's Pillow build is x86-only.
