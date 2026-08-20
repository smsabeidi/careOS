import { BRAND_MARK_PATH, BRAND_MARK_VIEWBOX } from "./brand-mark.generated";

/** The Selmou AI mark.
 *
 *  One closed path, traced from brand/selmou-mark-source.png by
 *  scripts/brand/generate.py. Vector-native, so it stays crisp from the 16px
 *  favicon to hero size, and the geometry is verified against the source
 *  silhouette on every regeneration rather than eyeballed.
 *
 *  SURFACES. The mark paints in `currentColor`, so it takes the colour of the
 *  text it sits beside — light on the sign-in art panel, ink on a card, and it
 *  follows the appearance switch with no variant to pick. That is also why
 *  there is no `<defs>` block here: the previous cross carried two gradients,
 *  and SVG ids are document-global, so two instances on one page resolved
 *  `url(#id)` to whichever defs came FIRST in document order — which rendered
 *  the visible mark colourless whenever the first instance sat in a
 *  `display:none` subtree (exactly the sign-in layout). A single currentColor
 *  fill cannot have that class of bug.
 *
 *  It is `aria-hidden` because every placement pairs it with the product name
 *  or a page heading; announcing it would only stutter.
 */
export function BrandLogo({ size = 30 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox={BRAND_MARK_VIEWBOX}
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden
    >
      <path d={BRAND_MARK_PATH} fill="currentColor" />
    </svg>
  );
}
