# Milestone 0 Manual Playtest

Default start: new scenario on Nauvis  
Recommended checkpoint save: none  
Scope: load quality, visible scaffold presentation, and basic player-facing affordances.  
Automated coverage already exists for: prototype registration, recipe unlock wiring, remote interface smoke, and base region math.

## Fresh Start Load

Preconditions:
- `squirrel_madness` is enabled.
- Start a brand-new Nauvis freeplay.

Checklist:
- [X] Reach the game world without a startup error dialog.
- [X] Open the in-game chat or recent log messages.
- [X] Confirm there are no missing locale keys such as `item-name.*`, `entity-name.*`, or `message.*`.
- [X] Open the inventory and crafting UI.
- [X] Confirm the mod does not introduce obviously broken placeholder text into the normal early-game UI.

Pass condition:
- The mod loads cleanly and reads like intentional content rather than a broken scaffold.

## Controls And Research Presentation

Preconditions:
- Remain in the same fresh scenario.

Checklist:
- [X] Open `Settings -> Controls -> Mods`.
- [X] Find `Survey local forest region`.
- [X] Find `Relocate selected squirrel`.
- [X] Confirm both control names are localized and readable.
- [X] Confirm the default bindings are `ALT+S` and `ALT+R`.
- [X] Open the technology screen.
- [X] Find `Arboriculture`, `Wildlife Diversion`, `Forest Surveying`, `Wildlife Relocation`, and `Ecological Stabilization`.
- [X] Confirm each entry has a readable name, description, and icon.

Pass condition:
- The scaffolded controls and technology branch are discoverable and visually sane.

## Scaffold Entity Placement

Preconditions:
- Use the same scenario.

Setup shortcuts:

```lua
/c game.player.force.research_all_technologies()
/c game.player.insert{name="squirrel-feeder", count=1}
/c game.player.insert{name="forest-survey-station", count=1}
/c game.player.insert{name="solar-panel", count=1}
/c game.player.insert{name="small-electric-pole", count=2}
```

Checklist:
- [X] Place a `Squirrel Feeder` on open ground near spawn.
- [X] Confirm the feeder has visible art, a sensible footprint, and a readable selection box.
- [X] Open the feeder and confirm the UI feels like a one-slot wildlife container, not a broken chest clone.
- [X] Place a `Forest Survey Station` nearby.
- [X] Confirm the survey station uses the animated radio-station art, has a grounded readable shadow, occupies a larger radar-like footprint, and can be selected reliably.
- [X] Click the survey station and confirm it does not open a chest inventory. Expected result: it behaves like a selectable survey structure, and selecting it now outlines the local forest footprint it will survey.
- [X] While the survey station stays selected, confirm a survey information panel appears with exact local forest metrics instead of relying only on chat output.
- [X] Place the `Solar Panel` and a `Small Electric Pole` so the survey station is powered.
- [X] Press `ALT+S` while the survey station is selected or while standing nearby.
- [X] Confirm `ALT+S` prints an exact multi-line regional report in the lower-left message log, including region coordinates plus health, unrest, trust, habitat pressure, and the main scoring inputs.
- [X] Press `ALT+R`.
- [X] Confirm a readable relocation message appears instead of a script error.
  Expected result: if no squirrel is selected, the game should tell you to select a squirrel before using `ALT+R`.

## Custom entity art

The sprite details of the nut tree and the squirrel corpse cannot be asserted from the Factorio
runtime API — `LuaEntityPrototype` exposes neither `animation` nor `corpse`, so the automated tests
only verify that a squirrel death produces a `squirrel-corpse` entity. The visuals themselves need
in-game eyes.

Setup:

```
/c game.player.insert{name="nut-sapling", count=5}
```

Checklist:
- [ ] Locate a mature `Nut Tree` and confirm it uses the custom trunk, leaf, and shadow art rather than the vanilla `tree-05` sprites.
- [ ] Confirm the nut tree reads as visibly larger than the surrounding vanilla trees, with its selection and collision boxes matching the drawn canopy.
- [ ] Mine the nut tree and confirm the remaining stump uses the custom stump art.
- [ ] Kill a squirrel and confirm the corpse uses the custom dead-squirrel sprite with a grounded shadow, not a recoloured biter corpse.
- [ ] Confirm the squirrel corpse sits at the correct scale relative to a live squirrel and does not drift off its death position.
- [ ] Confirm the corpse does not play a decay animation or shuffle direction as it fades.

Pass condition:
- The milestone-0 placeables and basic inputs behave like stable scaffolding in a live save.
- The custom nut tree and squirrel corpse art render correctly in a live save.
