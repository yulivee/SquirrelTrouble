# squirrel_madness

A Factorio mod about squirrels living in the forests around a growing factory, and how the engineer's industry and choices change their behaviour.

## Language

**Skittishness**:
How easily the squirrels in an area are scared by the engineer and the factory. It falls as squirrels get used to the factory.
_Avoid_: Schreckhaft-Score, fear level, shyness score

**Shy distance**:
The distance a squirrel keeps from the engineer when it can.
_Avoid_: fear radius, avoidance radius, flee distance

**Incident**:
Something between the engineer and a squirrel that the region remembers: a squirrel killed, hurt by rough handling, or relocated. Kills and rough handling lower trust and can start retaliation. A relocation raises trust.
_Avoid_: conflict event, offence

**Rough handling**:
Damage the engineer does to a squirrel without killing it. Stepping near or onto a squirrel is not rough handling.
_Avoid_: stepping penalty, harm

**Theft**:
A squirrel takes an item from a belt or a chest. Eating from a feeder is not theft.
_Avoid_: raid, scavenge

**Living tree**:
A grown tree that squirrels can live in: any living vanilla tree, a nut tree, or a picked nut tree. Saplings and dead trunks are not living trees.
_Avoid_: canopy tree, forest tree

**Variant**:
One of the forms in which the same squirrel or feeder appears, such as a walking and a sitting squirrel, or a filled and an empty feeder. When the variant changes, it is still the same squirrel or feeder. A wooden and a steel feeder are not variants of each other.
_Avoid_: swap, pose, skin

**Protection radius**:
The distance around a stocked feeder within which squirrels do not steal from belts.
_Avoid_: peace radius, feeder range

**Loot**:
The stolen items that a squirrel carries. The squirrel brings them to a forest stash.
_Avoid_: cargo, haul

**Forest stash**:
The place in the forest where squirrels put their loot. The engineer can take the items back out. Squirrels do not steal from it, so taking items from a stash is not theft.
_Avoid_: stash chest, hoard
