# Squirrel sprite artwork

These instructions apply to the squirrel artwork in this directory. Follow the
repository-wide agent instructions and read the
[art style reference](../../../../docs/factorio-art-style-reference.md) and
[asset requirements](../../../../docs/asset-requirements.md) before making art.
Use the [source inventory](README.md) to identify current and historical files.

## Match the current squirrel

- Start with the visible body art in `sq_sit.png`. Use the east-facing view for
  the profile and the southeast-facing view for the face, chest, and forepaws.
  Use the last two rows of `sq.png` for the full 16-direction reference.
  `squirrel.png` previews the body and shadow together.
- Keep the same natural red squirrel anatomy across poses. The muzzle is
  narrow, the eye is small and dark, the ears are modest, the feet are fine,
  and the tail is bushy and curved. Keep the head and tail in proportion to
  the body. Give the run a long, low body and the sit grounded haunches with
  lifted forepaws.
- Use an elevated orthographic camera, roughly 45 degrees above the ground,
  and light from the upper left. Keep the camera, light, body scale, and
  direction convention consistent across poses. North faces away from the
  viewer. South faces toward the viewer.
- Render mottled copper-brown fur with a darker underside and restrained
  highlights. Keep detail fine enough to read as fur when reduced, with a
  readable silhouette at normal gameplay zoom. Avoid thick outlines,
  oversized eyes, large cream patches, glow, floor, and scenery.
- Use the packed sheets as the scale reference. The visible art typically
  occupies about 45–65 pixels along its longest axis, depending on pose and
  direction. Each frame has its own transparent padding. Preserve the pivot
  across a cycle and check how the paws meet the ground when switching
  between sitting and running.

## Fur palette

These swatches are channel-wise medians sampled from the 16 sitting frames
in `sq.png`. The sample includes pixels with alpha of at least 210 on a
0–255 scale. Here `Y = 0.2126R + 0.7152G + 0.0722B` is a brightness measure
computed from the stored sRGB values. The colors are anchors for grading and
comparison. Retain the continuous shading and fur texture between them.

| Brightness band | sRGB | Hex | Typical role |
| --- | --- | --- | --- |
| 20–34 | 40, 28, 19 | `#281C13` | Deep fur shadow |
| 35–54 | 64, 43, 29 | `#402B1D` | Dark underside and tail folds |
| 55–79 | 97, 62, 41 | `#613E29` | Shaded body fur |
| 80–104 | 132, 83, 53 | `#845335` | Copper-brown midtone |
| 105–129 | 166, 107, 69 | `#A66B45` | Lit back and haunches |
| 130–154 | 192, 131, 90 | `#C0835A` | Warm fur highlights |
| 155–184 | 212, 152, 113 | `#D49871` | Sparse bright fur tips |

### Match or extend the palette

1. Compare frames facing the same direction. Gather the five run frames for
   that direction as one sample so a single phase does not drive the grade.
   Check median brightness separately from hue. The amount of lit fur
   naturally changes with pose and heading.
2. Compare `R − G` and `G − B` within the same brightness bands to check
   color tone. Grade the fur toward the seated reference with smooth
   interpolation between bands. Keep deep neutrals such as the eye readable,
   preserve highlight detail, and preserve alpha exactly during a color pass.
   Apply one grade to the whole cycle for each direction to avoid flicker.
3. Use the existing run-to-sit comparison as a reference. After grading,
   the mean absolute difference between direction-paired median brightnesses
   was about 3 levels on the 0–255 scale. Keep similar exposure while
   allowing directional lighting to remain visible.
4. To extend the palette, choose the intended fur midtone and build a ramp
   around it. Compare each new shadow, midtone, and highlight to the existing
   swatch at similar brightness. Make the intended hue shift coherent across
   the ramp. Preserve the dark-to-light ordering and keep the eye, muzzle,
   paws, flank, and tail legible at native size. Apply the same palette to
   every pose and to the icon for that design.
5. Review the result on muted grass and dirt colors and over a representative
   belt. A large transparent preview can hide a silhouette or tone problem
   that shows up at gameplay scale.

## Rebuild and pack

1. Create or render each pose against genuine transparency. If using image
   generation, supply the current sitting reference for identity and
   `sq.png` for gait, framing, and view order. A reference image outside the
   repository is optional. For each running view, request compression,
   push-off, airborne extension, forefeet landing, and hind-leg tuck in that
   order. Use a generous gutter between every source sprite.
2. Inspect the artwork in the requested view order. Remove stray matter
   outside the connected silhouette and clean any matte fringe before
   resampling. Retain natural antialiasing. Downsample at a consistent scale
   within each direction, then align a stable body pivot and paw contact
   point. Account for the airborne phase when setting its height.
3. Pack body and shadow as matching 1056 × 936 RGBA PNGs. Each cell is
   132 × 78, with eight columns. Use the zero-based direction index
   `d = 0…15` with the direction order N, NNE, NE, ENE, E, ESE, SE, SSE,
   S, SSW, SW, WSW, W, WNW, NW, NNW.
   - Run slots are `5 × d + phase`, with phases 0–4. Pack these into rows
     0–9 in row-major order. A direction can continue on the next row.
   - Sitting slots are `80 + d`. Pack these into rows 10–11 starting at
     `y = 780`. The approved sitting pose uses a common ground line near
     local `y = 55`. Use the haunches to align it horizontally.
   - For a full-sheet slot `i`, the cell origin is
     `x = 132 × (i mod 8)`, `y = 78 × floor(i / 8)`.
   - The separate belt theft sheets are 528 × 234, using the same 132 × 78
     cell size and ground line. Rows are crouch, reach, and hold. Columns
     are N, E, S, W in each row. Keep the braced feet and body pivot aligned
     so only the grabbing pose changes while the squirrel rides.
4. Keep body and shadow separate. For a silhouette change, rebuild the
   corresponding shadow in the same frame slot. Project the silhouette onto
   the ground plane, compress its height, and cast it toward the right.
   Start with horizontal shear of about 0.45 pixels per pixel of elevation,
   vertical compression to about 43%, about 0.8 pixels of blur, and up to
   roughly 60% source alpha. These are starting settings for this artwork.
   Adjust contact and softness against nearby Factorio shadows. Check that
   planted paws meet the shadow, airborne poses lift away from it, and every
   shadow fits inside its own cell. Use black RGB with shape and opacity in
   alpha. On a palette-only change, retain the shadow masks.
5. Render a corpse using the same anatomy, palette, and camera. Keep the
   existing 137 × 78 body and 119 × 74 shadow canvases. Use a low, soft
   shadow under the body. For a full redesign, update the 64 × 64 transparent
   [in-game icon](../../icons/squirrel.png) as well.
6. Refresh `squirrel.png` by compositing the body over the shadow.
   Refresh `sq_sit.png` when the main sitting views change. Its 528 × 156
   preview has N, NE, E, SE in the top row and S, SW, W, NW below. Use
   `squirrel.pdn`, `rotations/`, `run/`, and `run-strips/` only as
   historical references.

### Image-generation prompt starter

Attach the current sitting reference and fill in the requested directions,
poses, and grid. The generated grid is source art for the packing step.

> Draw the same copper-brown woodland squirrel shown in the reference as
> small game sprites. Preserve its narrow muzzle, small dark eye, natural
> anatomy, and curved bushy tail. Use a 45-degree elevated orthographic
> camera and upper-left lighting. Render restrained mottled fur with a
> darker underside. Draw [poses] facing [directions] in [grid order], using
> one complete centered squirrel per cell and wide clear gutters. Match the
> reference's proportions and scale across cells. Use clean alpha
> transparency with no ground, cast shadow, text, guides, or glow.

## Verify before handing off

- Confirm all 96 body and 96 shadow cells are populated, in order, and free
  of clipping and spillover. For a color-only edit, compare alpha masks
  against the input. Verify the corpse and icon sizes and transparency.
- Inspect the five run phases as a loop for each heading, concentrating on
  head scale, tail continuity, contact, and flicker. Compare side-by-side
  running, sitting, and corpse poses at native size. Check the icon at its
  actual UI size.
- Match the layout expected by
  [the entity prototypes](../../../prototypes/entities.lua). If the frame
  geometry, atlas offset, or counts change, update those definitions and the
  [asset test](../../../../tools/tests/squirrel-animation.test.js) together.
- From the repository root, run `npm run test:node` for sprite-only changes
  or `npm test` if prototype code changed. Follow the repository Lua checks
  for code changes. Report whether the visuals were checked in-game.
