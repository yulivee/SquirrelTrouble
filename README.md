# SquirrelTrouble

Factorio 2.1 mod workspace for `squirrel_madness`.

## Getting Started

This repo uses a split workflow:

- do coding, scripting, and test runs from **WSL**, or from **Windows** without WSL
- do in-game debugging from **Windows VS Code**

The tests run on both systems, while the `factoriomod-debug` VS Code extension needs to launch the Windows `factorio.exe`. Without WSL, the Lua checks and the mutation tests run only on GitHub: see [docs/quality-gates.md](docs/quality-gates.md#setup).

### Prerequisites

Install these first:

- optional: **WSL** with this repo checked out on the Windows filesystem, typically at `C:\Code\SquirrelTrouble` and visible in WSL as `/mnt/c/Code/SquirrelTrouble`
- **Node.js + npm**, in WSL or on Windows, where you run the tests
- **Factorio 2.1** installed on Windows
- **VS Code on Windows**
- the VS Code extension `justarandomgeek.factoriomod-debug`

The repo already includes:

- `.vscode/launch.json` with Factorio debug launch entries
- `.vscode/settings.json.example` with Factorio version entries, to copy to your personal `.vscode/settings.json`
- `scripts/test-factorio.js` for Factorio test runs on Windows, WSL, and Linux
- `scripts/factorio-debug-wrapper.sh` for Windows `factorio.exe` launch compatibility

### Contributor Workflow

- Use WSL or Windows terminals for `git`, editing support tools, `npm install`, and `npm test`.
- Use Windows VS Code for live in-game debugging.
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

- `npm test` calls `scripts/test-factorio.js`, which uses `scripts/test-factorio.sh` on WSL and Linux
- when `FACTORIO_PATH` points to a Windows `.exe` from WSL, the wrapper switches to Windows path semantics automatically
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

If tests fail because the Factorio path is wrong, fix `FACTORIO_PATH` first. The test wrapper already handles the WSL-to-Windows launch path once the executable path is correct.

### Quality Gates

Setup and use on Windows, WSL and Linux: [docs/quality-gates.md](docs/quality-gates.md).

### Get The Factorio Debugger Running

The debugger starts the game with its default profile, which holds the config, mods, saves, and log:

| Game | Default profile |
|---|---|
| standalone (zip) | the game folder |
| Steam or installer | `%AppData%\Factorio` |

Prefer a standalone game: it keeps debug sessions away from your own saves and mods. The profile is fixed, because the extension does not pass `configPath` from `.vscode/settings.json` to the game.

1. Open the repo in **Windows VS Code** and install the recommended extension `justarandomgeek.factoriomod-debug`.
2. Copy `.vscode/settings.json.example` to `.vscode/settings.json`, and follow the comments in it. Done when `factorioPath` and `Lua.workspace.library` point to your game.
3. Start that game once without the debugger. Done when the profile contains `config/config.ini`, which the extension needs.
4. Link the mod into the profile, in PowerShell. The game then always loads the files of the repo:

   ```powershell
   New-Item -ItemType Junction -Path "<profile>\mods\squirrel_madness" -Target "C:\Code\SquirrelTrouble\squirrel_madness"
   ```

5. Select your game in the status bar, set a breakpoint on line 1 of `squirrel_madness/data.lua`, and start `Factorio Mod Debug`. Done when VS Code stops at the breakpoint while the game loads. Otherwise, `factorio-current.log` in the profile shows which mods the game loaded.

### Repository Paths

Most repo documentation assumes this layout:

- Windows repo path: `C:\Code\SquirrelTrouble`
- WSL repo path: `/mnt/c/Code/SquirrelTrouble`

## Verification

Run the integration suite with:

```bash
npm test
```
