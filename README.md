# SquirrelTrouble

Factorio 2.1 mod workspace for `squirrel_madness`.

## Getting Started

This repo uses a split workflow:

- do coding, scripting, and test runs from **WSL**, from **Windows** without WSL, or from **Linux**
- do in-game debugging from **VS Code on the system where the game runs**: Windows for Windows and WSL, Linux for Linux

The tests run on all three systems, while the `factoriomod-debug` VS Code extension needs to launch the full game. On Windows without WSL, the Lua checks and the mutation tests of the Lua scripts run only on GitHub: see [docs/quality-gates.md](docs/quality-gates.md#setup).

### Prerequisites

Install these first:

- optional: **WSL** with this repo checked out on the Windows filesystem, typically at `C:\Code\SquirrelTrouble` and visible in WSL as `/mnt/c/Code/SquirrelTrouble`
- **Node.js + npm**, in WSL, on Windows, or on Linux, where you run the tests
- **Factorio 2.1** installed on Windows, or on Linux if you work there
- **VS Code** on the same system as the game
- the VS Code extensions `justarandomgeek.factoriomod-debug` and `tangzx.emmylua`

The repo already includes:

- `.vscode/launch.json` with Factorio debug launch entries
- `.vscode/settings.json.example` with Factorio version entries, to copy to your personal `.vscode/settings.json`
- `scripts/test-factorio.js` for Factorio test runs on Windows, WSL, and Linux
- `scripts/factorio-debug-wrapper.sh` for Windows `factorio.exe` launch compatibility

### Contributor Workflow

- Use WSL, Windows, or Linux terminals for `git`, editing support tools, `npm install`, and `npm test`.
- Use the VS Code on the system where the game runs for live in-game debugging.
- If you open VS Code from WSL, the debugger path handling will break on Windows-vs-WSL path translation for `config.ini`, `modsPath`, and related debug arguments.

### Install Dependencies

In the repo root:

```bash
npm install
```

This installs the local Node dependencies. `factorio-test-cli` finds the local `factoriomod-debug` (fmtk) by itself; no patch is needed.

### Configure Factorio Test Runs

Create a local `.env.local` in the repo root with your Factorio path.

Typical WSL setup:

```bash
FACTORIO_PATH="/mnt/c/Program Files/Factorio/bin/x64/factorio.exe"
```

If your Windows install lives somewhere else, point `FACTORIO_PATH` at that `factorio.exe`. The lines for Windows without WSL and for Linux are in [docs/quality-gates.md](docs/quality-gates.md#setup).

Notes:

- `npm test` calls `scripts/test-factorio.js`
- when `FACTORIO_PATH` points to a Windows `.exe` from WSL, the script starts the tests with the Node.js of Windows, so install Node.js there too
- write the whole path into `.env.local`: the script does not replace variables such as `$HOME`
- the Factorio test scratch directory is `../.factorio-test`

Run the full suite with:

```bash
npm test
```

Useful variants:

```bash
npm run test:watch
npm run test:gui
```

### Get The Factorio Tests Running

1. Install Windows Factorio.
2. Install the Node.js dependencies with `npm install`.
3. Set `FACTORIO_PATH` in `.env.local`.
4. Run `npm test`.

If tests fail because the Factorio path is wrong, fix `FACTORIO_PATH` first. The test script already handles the WSL-to-Windows launch path once the executable path is correct.

### Quality Gates

The [dashboard](https://yulivee.github.io/SquirrelTrouble/metrics/) shows their state on `main`. Setup and use on Windows, WSL and Linux: [docs/quality-gates.md](docs/quality-gates.md).

### Get The Factorio Debugger Running

The debugger needs the full game, because the headless server refuses to start with it. Which VS Code to use depends on where the game runs:

| You work on | VS Code | Game |
|---|---|---|
| Windows | on Windows | `factorio.exe` |
| WSL | **on Windows, not through WSL**, because it starts `factorio.exe` and both must use Windows paths. Open the same checkout: `/mnt/c/Code/SquirrelTrouble` is `C:\Code\SquirrelTrouble` | `factorio.exe` |
| Linux | on Linux | `factorio` |

The game always starts with its default profile, which holds the config, mods, saves, and log. The extension does not pass `configPath` from `.vscode/settings.json` to the game, so the debugger does not use the test profile in `../.factorio-test`.

| Game | Default profile on Windows | Default profile on Linux |
|---|---|---|
| standalone (zip or tar.xz) | the game folder | the game folder |
| Steam or installer | `%AppData%\Factorio` | `~/.factorio` |

Prefer a standalone game: it keeps debug sessions away from your own saves and mods.

1. Open the repo in the VS Code from the first table, and install the recommended extensions. Disable `sumneko.lua` for this repo: EmmyLua replaces it.
2. Copy `.vscode/settings.json.example` to `.vscode/settings.json`, and follow the comments in it. Git ignores the copy. Done when `factorioPath` points to your game, and the Factorio extension has created `.luarc.json` in the repo root. That file gives EmmyLua the types of the Factorio API. If it is missing, select your game again in the status bar. The API docs are found next to the game, so `docsPath` and `protosPath` are only needed if yours are elsewhere.
3. Start that game once without the debugger. Done when the profile contains `config/config.ini`, which the extension needs.
4. Link the mod into the `mods` folder of the profile. Replace `<profile>`, and the repo path if yours is different. The game then always loads the files of the repo, so there is no copy to update.

   Windows and WSL, in PowerShell on Windows:

   ```powershell
   New-Item -ItemType Junction -Path "<profile>\mods\squirrel_madness" -Target "C:\Code\SquirrelTrouble\squirrel_madness"
   ```

   Linux, in the root of the repo:

   ```bash
   mkdir -p "<profile>/mods"
   ln -s "$PWD/squirrel_madness" "<profile>/mods/squirrel_madness"
   ```

5. Select your game in the status bar, set a breakpoint on line 1 of `squirrel_madness/data.lua`, and start `Factorio Mod Debug`. Done when VS Code stops at the breakpoint while the game loads.

`.vscode/launch.json` has two more launch configs: `hook Debug Console` also hooks the debug console, and `trace DAP` logs the messages between VS Code and the game.

If the game does not stop at the breakpoint, `factorio-current.log` in the profile shows which profile the game used (`Write data path`) and which mods it loaded.

The entry `Factorio (WSL wrapper)` in the example starts `factorio.exe` from a VS Code that runs in WSL, through `scripts/factorio-debug-wrapper.sh`. It is not confirmed to work with the current extension, so use VS Code on Windows.

### Repository Paths

Most repo documentation assumes this layout:

- Windows repo path: `C:\Code\SquirrelTrouble`
- WSL repo path: `/mnt/c/Code/SquirrelTrouble`

## Verification

Run the integration suite with:

```bash
npm test
```
