# Release Checklist — squirrel_madness

Follow these steps to build a release of the mod.

1. Raise `version` in `squirrel_madness/info.json`. Saves run `on_configuration_changed` only when something like the version changes.
2. Check for changed prototype names since the last release. Each one needs a JSON file in `squirrel_madness/migrations/`. Never rename or reuse a migration file that is already released, because saves remember them by name.
3. Add a section for the version to `squirrel_madness/changelog.txt`. Factorio reports format errors only in its log file. The format:
   - a line of exactly 99 dashes, then `Version: 0.2.0`, then `Date: ` and a date
   - categories with two spaces in front and a colon at the end, such as `  Features:`
   - entries with four spaces in front, such as `    - Squirrels ride belts.`, and six spaces for further lines of an entry
   - no tabs and no spaces at the end of a line
4. Run `npm test`.
5. Build the zip from a list of files, without `tests/` and `scripts/tests.lua`. Name it `squirrel_madness_<version>.zip`. It must contain one folder with the mod files.
6. Install the zip in place of the working folder. Start a new game and load a save from the previous release. Then read the Factorio log for errors.
