# Feeder Scoring vs Tree Planting — Balance Analysis

Written 2026-07-31 while deciding how far the stocked feeder bonus should reach. No code changes are
proposed here yet; this records what the formulas currently do so the design choice can be made on
numbers rather than feel.

## The two goals in tension

1. Feeders should be the early-game counterbalance to unavoidable logging.
2. Planting trees should stay the real path to region health, so the player is still motivated to
   reforest later instead of just placing more feeders.
3. Squirrel theft should keep happening, because feeder-spam-versus-thieving is where the observed fun
   came from. Suppress theft too well and squirrels disengage from the base entirely.

Goals 1 and 3 pull toward strong feeders. Goal 2 pulls against it. The important finding below is that
these live in **different score channels**, so they can be separated instead of traded off.

## What feeders currently do

`stocked_feeder_bonus` (12 per wooden, 18 per steel, capped 36) enters four formulas in
`scripts/regions/recompute.lua`:

| Score | Line | Feeder effect at cap |
| --- | --- | --- |
| `forest_health` | 245 | **+36** (direct term) |
| `squirrel_unrest` | 256 | **−36** (direct term) |
| `squirrel_trust` | 265 | **+36** (direct term) |
| `habitat_pressure` | 283 | **−14.4** (`× 0.4`) |

## The compounding problem

`habitat_pressure` is what actually gates theft — `targeting.lua:235` requires
`habitat_pressure >= squirrel_chest_pressure_threshold` (70) before a squirrel will raid a chest, and
`targeting.lua:170,195` scale belt-theft weighting by pressure too.

Feeders reach pressure through four paths, not one. Differentiating the formulas with respect to the
feeder bonus `F`:

```
∂health/∂F   = +1
∂unrest/∂F   = −1 − 0.15 × (∂health/∂F)              = −1.15
∂pressure/∂F = −0.55 × (∂health/∂F)
               + 0.65 × (∂unrest/∂F)
               − 0.4                                  = −1.6975
```

At the cap of 36 that is **≈ −61 pressure**, against a theft threshold of 70. Feeders alone can carry
a region from thieving to peaceful with room to spare. That is almost certainly why heavy feeder
building read as an effective anti-theft strategy in playtesting — and it is the mechanism that would
make theft vanish entirely if feeders got any stronger.

An earlier revision of this document put the figure at −34 by counting only the direct pressure term
and the health path, omitting the `unrest → pressure` path (`0.65 × −1.15`), which is the single
largest contributor. The corrected figure strengthens rather than weakens the case for cutting the
health term.

## Why the health term is the one to cut

The `forest_health` contribution is the term that undermines goal 2. It is also the term doing the
least honest work:

- It is unconditional. A pristine untouched region, a clearcut one, and a late-game base that has not
  felled a tree in hours all receive the same +36.
- It never expires, unlike `recent_tree_loss_penalty`, which decays on
  `recent_tree_loss_window`.
- It lets a treeless region with three steel feeders (health 36) outscore a genuinely forested region
  of 26 trees (canopy 36) — feeders reading as ecology rather than as mitigation.
- It is the source of the −19.8 indirect pressure suppression above, i.e. most of the theft
  suppression comes from this term rather than from the intended `× 0.4` pressure term.

Cutting or shrinking it costs nothing against goals 1 and 3, because unrest, trust, and pressure all
have their own direct feeder terms that remain untouched.

## Options

Ordered by how much they disturb the current tuning.

### A. Shrink the health term only

Give feeders a reduced weight in `forest_health` (for example `stocked_feeder_bonus * 0.35`, so cap 36
contributes ~13) while leaving unrest, trust, and pressure exactly as they are.

- Goal 2 restored: canopy and nut trees dominate health again; tree planting stays the real lever.
- Goal 3 preserved: theft suppression drops from ~34 to ~22, so feeders still help but no longer
  single-handedly end thieving.
- Goal 1 mostly preserved via the unrest and trust terms, which are what the player feels as squirrel
  behaviour.
- Smallest change: one weighting in one formula.

### B. Remove feeders from health entirely

Same as A with weight 0. Cleanest conceptual split — feeders are behaviour, trees are ecology — but
stocked feeders stop being able to improve a healthy region's headline number at all, which may read
as feeders "not counting."

### C. Feeders absorb the tree-loss penalty

Replace the flat health bonus with
`effective_tree_loss_penalty = max(0, recent_tree_loss_penalty - stocked_feeder_credit)`.

Most faithful to goal 1 as originally described: feeders pay for logging specifically, and contribute
nothing when nothing is being logged. Self-limiting by construction. But it is the largest change, it
removes the permanent goodwill feeders currently provide, and it interacts with the open nut-harvest
penalty question (`docs/playtest-triage-2026-07-31.md`, item 12) — both are really "what should cost
the player ecological standing."

### D. Make feeder suppression local rather than region-wide

Feeders currently move a whole 64×64 region's pressure. Making suppression radius-based would let
theft continue at the edges of a base while feeders hold specific hotspots, keeping squirrels visibly
involved. Largest scope of all: it changes where pressure is evaluated, not just its value.

## Decision: option B, implemented

Feeders were removed from `forest_health` entirely (`recompute.lua`). Rationale: a feeder is a
diversion tool, and a placed feeder says nothing about the health of a forest. Only canopy, nut trees,
and saplings raise health; feeders act on unrest, trust, and habitat pressure, which is where the
player feels squirrel behaviour.

Effect on theft suppression, recomputing the derivative with `∂health/∂F = 0`:

```
∂unrest/∂F   = −1
∂pressure/∂F = 0.65 × (−1) − 0.4 = −1.05
```

At the cap of 36 that is **≈ −38 pressure**, down from ≈ −61. Feeders remain a meaningful answer to
theft without being able to end it single-handedly, and they can no longer make a clearcut region
report as healthy.

Option C (feeders absorbing the tree-loss penalty) remains the more elegant model for the "logging is
sometimes unavoidable" problem and is worth revisiting alongside the nut-harvest penalty decision in
`docs/playtest-triage-2026-07-31.md` item 12. It was deliberately not adopted in the same pass — the
two changes move the same numbers and would make playtest feedback impossible to attribute.

Follow-up to watch in playtesting: whether theft still occurs often enough to feel alive at ~38 points
of suppression, and whether losing the flat health bonus makes stocked feeders feel like they "don't
count" in a stable late-game sanctuary.
