# Release Checklist — squirrel_madness

Follow these steps in order. `<version>` is the new version, and `<last>` is the tag of the previous release. For the first release, skip everything that needs a previous one.

1. Raise `version` in `squirrel_madness/info.json`.
2. Compare the prototype names with the previous release: `git diff <last> -- squirrel_madness/prototypes squirrel_madness/scripts/constants.lua`. Every renamed prototype needs a JSON file in `squirrel_madness/migrations/`. Give each migration file a new name, because saves remember the applied ones by name. Done when each removed name is either in a migration or removed on purpose.
3. Add a section for the version to `squirrel_madness/changelog.txt`:
   - a line of exactly 99 dashes, then `Version: <version>`, then `Date: ` and a date
   - categories with two spaces in front and a colon at the end, such as `  Features:`
   - entries with four spaces in front, such as `    - Squirrels ride belts.`, and six spaces for further lines of an entry
   - no tabs and no spaces at the end of a line
4. Run `npm test`. Done when all tests pass.
5. Commit, merge to `main` through a pull request, and check out the merged `main`.
6. Build the zip with FMTK. It leaves out the files listed under `package.ignore` in `info.json`:

   ```bash
   (cd squirrel_madness && node ../node_modules/factoriomod-debug/dist/fmtk-cli.js package --outdir ..)
   ```

   Done when `squirrel_madness_<version>.zip` is in the repo root. Do not commit it.
7. Ask the user to check the zip in the game, installed in place of the working folder: start a new game, load a save from the previous release, and open the changelog in the mod list. Then read `factorio-current.log`. Done when the user confirms all three and the log has no error about the mod or its changelog.
8. Ask the user before you publish. Then tag the commit with `v<version>` and push the tag. The user uploads the zip to the mod portal.
