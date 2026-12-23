# FactorioTest mod for GitHub Actions

`factorio-test_3.2.0.zip` is the unchanged release of the [FactorioTest](https://github.com/GlassBricks/FactorioTest) mod by GlassBricks from the [mod portal](https://mods.factorio.com/mod/factorio-test), under the MIT license in `LICENSE`. The zip also contains luassert and say, with their own MIT licenses inside.

The mod portal needs a Factorio login for downloads. With this copy, the `Runtime tests` job in `.github/workflows/checks.yml` needs no secret, and it also runs for pull requests from forks. Local test runs do not use this copy.

To update it, replace the zip with the new version, for example from `../.factorio-test/mods/` after a local run. Keep only one zip in this folder. The command line tool `factorio-test-cli` must support the new version.
