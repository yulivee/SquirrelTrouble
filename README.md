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

1. Start **Windows VS Code**, not WSL VS Code.
2. Open the repo at `C:\Code\SquirrelTrouble`.
3. Install the recommended extension `justarandomgeek.factoriomod-debug` if VS Code has not already done so.
4. Copy `.vscode/settings.json.example` to `.vscode/settings.json` (git ignores the copy) and set the paths for your machine:
   - `factorioPath`
   - `configPath`
   - optional `docsPath` and `protosPath`
5. Use one of the checked-in launch configs from `.vscode/launch.json`:
   - `Factorio Mod Debug`
   - `Factorio Mod Debug (Settings & Data)`
   - `Factorio Mod Debug (Profile)`

Important:

- the debugger should be launched from Windows VS Code because it starts the Windows `factorio.exe`
- this repo already points the WSL-wrapper entry at `scripts/factorio-debug-wrapper.sh`, but the normal contributor path is still to launch VS Code from Windows
- if your repo is not at `C:\Code\SquirrelTrouble`, update `.vscode/settings.json` accordingly

### How Debug Launches Use The Mod

The checked-in VS Code debug setup does **not** use your normal `%AppData%\Factorio` profile.

It uses the test profile instead, in the folder `.factorio-test` next to the repo:

- `.vscode/settings.json` points `configPath` at `C:\Code\.factorio-test\config.ini`
- that config sets Factorio `write-data` to `C:\Code\.factorio-test`
- the active debug mod directory is therefore `C:\Code\.factorio-test\mods`

If you also run the tests in WSL with a Linux Factorio, give the debugger its own folder and `config.ini`, because those test runs write Linux paths into this one.

That means:

- the debugger will not load `squirrel_madness` from `%AppData%\Factorio\mods`
- seeing no `squirrel_madness` in `%AppData%\Factorio\mods` is expected during this workflow
- the live debug copy of the mod is the folder at `../.factorio-test/mods/squirrel_madness`

Why that works:

- `.vscode/launch.json` uses `manageMod: true`
- the `factoriomod-debug` extension copies or manages the repo mod into `../.factorio-test/mods`
- launching the checked-in debug configs runs Factorio against that isolated profile

Practical consequence:

- if you are debugging and want to verify what the game is actually loading, inspect `../.factorio-test/mods/squirrel_madness`
- if behavior in the debug game does not match the repo, compare the repo files to the copy in `../.factorio-test/mods/squirrel_madness`

### Repository Paths

Most repo documentation assumes this layout:

- Windows repo path: `C:\Code\SquirrelTrouble`
- WSL repo path: `/mnt/c/Code/SquirrelTrouble`

## Verification

Run the integration suite with:

```bash
npm test
```
