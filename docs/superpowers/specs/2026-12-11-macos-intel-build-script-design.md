# macOS Intel Reproducible Build Script Design

## Intent

Provide one project-local command that builds the Intel macOS player on any compatible Intel Mac,
including after upstream updates, without Homebrew and without hard-coded user, repository, game,
or Steam library paths.

## Goals

- Reproduce the verified `osx-x64` build from a fresh clone.
- Rebuild incrementally by default.
- Update upstream only when `--update` is passed, and only by fast-forward.
- Install Pixi automatically when it is missing.
- Discover Oxygen Not Included through an explicit path, `ONI_GAME_DIR`, or every Steam library.
- Keep toolchains, caches, and outputs inside the repository by default, with environment overrides.
- Print the Steam launch command for the machine that performed the build.

## Non-goals

- Changing Steam launch options automatically.
- Building or running the player.
- Supporting Apple Silicon or non-macOS hosts.
- Replacing the existing release and Apple Silicon build scripts.

## Constraints

- No Homebrew dependency.
- No hard-coded `/Users/...`, repository path, game path, or Steam library path.
- `--update` never stashes, resets, rebases, or overwrites local changes.
- Build outputs go under `out/macos-intel` by default.
- Build caches go under `cache/macos-intel` by default.
- A missing Pixi is installed into `cache/macos-intel/pixi` and affects only the script process.

## Approaches Considered

1. Extend the existing `build.sh`.
   It currently hard-codes `osx-arm64`, invokes `setup.sh`, and rejects Intel Macs. Extending it
   would mix release/setup behavior with this fork's Intel verification flow.

2. Add a standalone Intel script with a committed Pixi workspace and lock file.
   This keeps the Intel flow isolated, reproducible, and testable without changing upstream build
   semantics. This is the chosen approach.

3. Keep the current manual commands in documentation only.
   This does not provide dependency bootstrapping, caching, game discovery, or safe updates.

## Interface

```sh
scripts/build-macos-intel.sh [--update] [--clean] [--dry-run] [--print-config] [--game PATH]
```

Environment overrides:

- `ONI_GAME_DIR`: game folder or `OxygenNotIncluded.app`.
- `ONI_MOONO_CACHE_DIR`: toolchains and build caches.
- `ONI_MOONO_OUTPUT_DIR`: final player output.
- `ONI_PIXI_HOME`: auto-installed Pixi home.
- `ONI_PIXI_VERSION`: pinned auto-install version.
- `ONI_PIXI_INSTALL_URL`: Pixi installer URL, for mirrors and tests.

## Build Flow

1. Resolve the repository root from the script location.
2. Resolve cache and output paths.
3. Check macOS, `x86_64`, Xcode command-line tools, `curl`, and `shasum`.
4. Find or install Pixi, then install the locked `osx-64` environment.
5. Find and validate the macOS Oxygen Not Included bundle.
6. Find or install the .NET SDK version pinned by `global.json`.
7. Build cached x86_64 native dependencies: GLFW and SDL3_ttf.
8. Build or reuse x86_64 AccessKit.
9. Publish `src/OniMoono.Host` for `osx-x64`.
10. Build or reuse the native host and `OniMoono.app`.
11. Generate or verify the universal Steam stand-in.
12. Verify every Mach-O file contains `x86_64`.
13. Print the output path and Steam launch command.

## Incremental Behavior

- MSBuild and `dotnet publish` retain their normal incremental state.
- Pixi and NuGet environments are reused.
- GLFW, SDL3_ttf, AccessKit, native host, and Steam stand-in builds use input stamps.
- `--clean` removes only output and generated build directories, preserving downloaded sources,
  Pixi, .NET, Rust, and NuGet caches.
- Dependency or pin changes invalidate only the affected stamp.

## Testing

- Python `unittest` tests exercise configuration resolution, Steam library discovery, path
  overrides, Pixi bootstrap, safe update behavior, and dry-run output.
- The real build is verified on the current Intel Mac, including Mach-O architecture checks.

