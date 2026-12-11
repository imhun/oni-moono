# macOS Intel Reproducible Build Script Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a tested, reproducible, incremental Intel macOS build script that bootstraps Pixi and discovers paths dynamically.

**Architecture:** A standalone Bash entry point owns orchestration and caching. A committed Pixi workspace pins native build dependencies. Python unit tests exercise the script through stable configuration and dry-run interfaces.

**Tech Stack:** Bash, Pixi/conda-forge, .NET 10, CMake/Ninja, clang, Python unittest.

**Spec:** `docs/superpowers/specs/2026-12-11-macos-intel-build-script-design.md`

## Global Constraints

- No Homebrew dependency.
- No hard-coded user, repository, game, or Steam library paths.
- Default behavior builds the current checkout; `--update` performs fast-forward only.
- A missing Pixi is installed automatically under the project cache.
- The final output contains an x86_64 player and every Mach-O file includes an x86_64 slice.

## Review Focus

- A fresh clone must resolve every path relative to itself.
- A game in a non-default Steam library must be found.
- A dirty or diverged checkout must not be modified by `--update`.
- A missing Pixi must not require a shell restart or edit shell startup files.
- Re-running without source or pin changes must skip expensive native rebuilds.

---

### Task 1: Configuration and CLI Tests

**Files:**
- Create: `tests/scripts/test_build_macos_intel.py`
- Create: `scripts/build-macos-intel.sh`

**Interfaces:**
- Produces: `scripts/build-macos-intel.sh --print-config`, which prints `key=value` lines.
- Produces: `--dry-run`, which resolves dependencies and prints commands without building.

- [x] **Step 1: Write failing tests**

Tests assert exact values for repository-relative defaults, environment overrides, `--game`
precedence, Steam `libraryfolders.vdf` discovery, and `--update` rejection on divergence.

- [x] **Step 2: Run the tests and verify they fail**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Expected: failure because the script does not exist.

- [x] **Step 3: Add the CLI and configuration resolver**

Implement argument parsing, repository-relative defaults, environment overrides, game discovery,
and a side-effect-free `--print-config` mode.

- [x] **Step 4: Run the tests**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Expected: PASS.

### Task 2: Pixi Bootstrap and Locked Environment

**Files:**
- Create: `scripts/macos-intel/pixi.toml`
- Generate: `scripts/macos-intel/pixi.lock`
- Modify: `scripts/build-macos-intel.sh`
- Modify: `tests/scripts/test_build_macos_intel.py`

**Interfaces:**
- Produces: `ensure_pixi`, using `ONI_PIXI_HOME` and `ONI_PIXI_INSTALL_URL`.
- Produces: `ensure_pixi_environment`, installing with `--locked`.

- [x] **Step 1: Add failing tests for missing Pixi and locked installation**

Use a local fake installer and fake Pixi executable. Assert that installation stays under the
temporary cache and that `install --locked` is requested.

- [x] **Step 2: Run the focused tests**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Expected: FAIL because bootstrap is not implemented.

- [x] **Step 3: Add the Pixi workspace and bootstrap**

Pin `osx-64`, `cmake`, `ninja`, `pkg-config`, `freetype`, `harfbuzz`, `libpng`, `zlib`, and `sdl3`.
Download the official installer only when no usable Pixi exists.

- [x] **Step 4: Run the focused tests**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Expected: PASS.

### Task 3: Incremental Native Builds and Player Publication

**Files:**
- Modify: `scripts/build-macos-intel.sh`
- Modify: `tests/scripts/test_build_macos_intel.py`

**Interfaces:**
- Produces: `stamp_matches NAME INPUT...` and `write_stamp NAME INPUT...`.
- Produces: cached GLFW, SDL3_ttf, AccessKit, native-host, and Steam stand-in stages.

- [x] **Step 1: Verify the real build reports cached native stages on a second run**

Run the script twice and confirm GLFW, SDL3_ttf, stb, AccessKit, the native host and the Steam
stand-in report cached on the second run.

- [x] **Step 2: Run the second build**

Run: `scripts/build-macos-intel.sh`

Expected: the managed publish runs, and unchanged native stages report cached.

- [x] **Step 3: Implement stamps and build orchestration**

Build dependencies with the Pixi CMake/Ninja environment, publish the host for `osx-x64`, and run
the existing native host and Steam generator scripts.

- [x] **Step 4: Run the focused tests**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Expected: PASS.

### Task 4: Verification and Real Build

**Files:**
- Modify: `scripts/build-macos-intel.sh`
- Modify: `tests/scripts/test_build_macos_intel.py`

**Interfaces:**
- Produces: architecture verification for every Mach-O file.
- Produces: the final Steam launch command.

- [x] **Step 1: Verify every real output Mach-O file**

Inspect the player, app bundle and Steam stand-in with `file` and `lipo -archs`.

- [x] **Step 2: Run signature and Steam generator checks**

Run: `codesign --verify --strict --deep ...` and `python3 -I tools/SteamBroker/gen.py --check`.

Expected: signatures verify and the generated files are current.

- [x] **Step 3: Implement verification**

Use `file` and `lipo -archs` to check every Mach-O file under the output.

- [x] **Step 4: Run unit tests and shell syntax checks**

Run: `python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v`

Run: `bash -n scripts/build-macos-intel.sh`

Expected: both PASS.

- [x] **Step 5: Run the real build**

Run: `scripts/build-macos-intel.sh --game "$HOME/Library/Application Support/Steam/steamapps/common/OxygenNotIncluded"`

Expected: the player builds into `out/macos-intel/player`, and the final verification reports
every Mach-O file as x86_64-capable.
