#!/usr/bin/env bash
# Intel Mac 薄封装：工具与缓存准备后，把实际构建完全交给上游 build.sh 和 setup.sh。
#
# 额外功能仅保留：--update 安全更新、--clean 清理项目内构建缓存、--dry-run、--print-config，
# Pixi 自动安装、项目内原生依赖缓存、universal Steam 替身校验和 x86_64 AccessKit 后处理。
set -euo pipefail

usage() {
    cat <<'EOF'
usage: scripts/build-macos-intel.sh [--update] [--clean] [--dry-run] [--print-config] [--game PATH]

  --update        fetch upstream and fast-forward this checkout, then build
  --clean         remove generated build outputs, then build
  --dry-run       resolve tools and paths, print the plan, build nothing
  --print-config  print resolved key=value configuration and exit
  --game PATH     OxygenNotIncluded folder or OxygenNotIncluded.app

Environment:
  ONI_GAME_DIR
  ONI_MOONO_ROOT
  ONI_MOONO_CACHE_DIR
  ONI_PIXI_HOME
  ONI_PIXI_INSTALL_URL
  ONI_PIXI_VERSION
  ONI_STEAM_ROOT
EOF
}

say() { printf '%s\n' "$*"; }
die() { printf 'build-macos-intel: %s\n' "$*" >&2; exit 1; }

root="${ONI_MOONO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cache="${ONI_MOONO_CACHE_DIR:-$root/cache/macos-intel}"
output="$root/out/player"
build_script="$root/build.sh"
pixi_home="${ONI_PIXI_HOME:-$cache/pixi}"
pixi_manifest="$root/scripts/macos-intel/pixi.toml"
pixi_lock="$root/scripts/macos-intel/pixi.lock"
pixi_workspace="$cache/pixi-workspace"
update=0
clean=0
dry_run=0
print_config=0
game_arg=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --update) update=1 ;;
        --clean) clean=1 ;;
        --dry-run) dry_run=1 ;;
        --print-config) print_config=1 ;;
        --game)
            [ "$#" -ge 2 ] || die "--game needs a path"
            game_arg="$2"
            shift
            ;;
        -h | --help) usage; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
    shift
done

[ -f "$root/global.json" ] && [ -d "$root/src/OniMoono.Host" ] \
    || die "$root is not a Moono source checkout"

normalize_game() {
    local path="$1"
    [ -n "$path" ] || return 0
    path="${path%/}"
    if [ "$(basename "$path")" = "OxygenNotIncluded.app" ]; then
        path=$(dirname "$path")
    fi
    (cd "$path" && pwd -P)
}

game_ok() {
    [ -d "$1/OxygenNotIncluded.app/Contents/Resources/Data/Managed" ]
}

find_game() {
    local roots=() extra=() steam lib path
    if [ -n "${ONI_STEAM_ROOT:-}" ]; then
        IFS=':' read -r -a extra <<< "$ONI_STEAM_ROOT"
        roots+=("${extra[@]}")
    fi
    roots+=("$HOME/Library/Application Support/Steam")
    for steam in "${roots[@]}"; do
        for lib in "$steam"; do
            path="$lib/steamapps/common/OxygenNotIncluded"
            if game_ok "$path"; then
                printf '%s\n' "$path"
                return 0
            fi
        done
        while IFS= read -r lib; do
            [ -n "$lib" ] || continue
            path="$lib/steamapps/common/OxygenNotIncluded"
            if game_ok "$path"; then
                printf '%s\n' "$path"
                return 0
            fi
        done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$steam/steamapps/libraryfolders.vdf" 2>/dev/null)
    done
    return 1
}

if [ "$update" -eq 1 ]; then
    git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$root is not a Git checkout"
    remote=upstream
    git -C "$root" remote get-url upstream >/dev/null 2>&1 || remote=origin
    git -C "$root" fetch --prune "$remote"
    ref="$remote/master"
    git -C "$root" rev-parse --verify "$ref" >/dev/null 2>&1 || die "$remote has no master branch"
    if ! git -C "$root" merge-base --is-ancestor HEAD "$ref"; then
        die "$ref cannot be applied as a fast-forward; local changes or commits were left untouched"
    fi
    git -C "$root" merge --ff-only "$ref" || die "$ref could not be applied as a fast-forward"
fi

[ -f "$build_script" ] || die "$build_script is missing; update to a source tree that has build.sh"

if [ -n "$game_arg" ]; then
    game=$(normalize_game "$game_arg")
elif [ -n "${ONI_GAME_DIR:-}" ]; then
    game=$(normalize_game "$ONI_GAME_DIR")
else
    game=$(find_game) || die "Oxygen Not Included was not found; pass --game PATH or set ONI_GAME_DIR"
    game=$(normalize_game "$game")
fi
game_ok "$game" || die "$game is not a macOS Oxygen Not Included install"

if [ "$print_config" -eq 1 ]; then
    printf 'root=%s\n' "$root"
    printf 'cache=%s\n' "$cache"
    printf 'output=%s\n' "$output"
    printf 'build_script=%s\n' "$build_script"
    printf 'game=%s\n' "$game"
    printf 'pixi_home=%s\n' "$pixi_home"
    printf 'pixi_manifest=%s\n' "$pixi_manifest"
    exit 0
fi

[ "$(uname -s)" = Darwin ] || die "this build needs macOS"
[ "$(uname -m)" = x86_64 ] || die "this build targets Intel x86_64; this Mac is $(uname -m)"

mkdir -p "$cache" "$cache/tmp"
export TMPDIR="$cache/tmp"
export ONI_NATIVE_LIBS_CACHE="$cache/native-libs"
export ONI_NATIVE_SOURCES="$cache/native-sources"
export DOTNET_CLI_HOME="$cache/dotnet-home"
export NUGET_PACKAGES="$cache/nuget"
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1

ensure_pixi() {
    local installer="$cache/pixi-install.sh"
    if [ -n "${PIXI_BIN:-}" ] && [ -x "$PIXI_BIN" ]; then
        pixi="$PIXI_BIN"
    elif command -v pixi >/dev/null 2>&1; then
        pixi=$(command -v pixi)
    elif [ -x "$pixi_home/bin/pixi" ]; then
        pixi="$pixi_home/bin/pixi"
    else
        say "Pixi: installing into $pixi_home"
        curl -fsSL "${ONI_PIXI_INSTALL_URL:-https://pixi.sh/install.sh}" -o "$installer"
        PIXI_VERSION="${ONI_PIXI_VERSION:-0.86.0}" PIXI_HOME="$pixi_home" PIXI_BIN_DIR="$pixi_home/bin" PIXI_NO_PATH_UPDATE=1 \
            sh "$installer"
        pixi="$pixi_home/bin/pixi"
    fi
    [ -x "$pixi" ] || die "Pixi is not executable: $pixi"
    export PATH="$(dirname "$pixi"):$PATH"
    say "pixi: $pixi"
}

ensure_pixi_environment() {
    mkdir -p "$pixi_workspace"
    if ! cmp -s "$pixi_manifest" "$pixi_workspace/pixi.toml"; then
        cp "$pixi_manifest" "$pixi_workspace/pixi.toml"
    fi
    if ! cmp -s "$pixi_lock" "$pixi_workspace/pixi.lock"; then
        cp "$pixi_lock" "$pixi_workspace/pixi.lock"
    fi
    "$pixi" install --locked --manifest-path "$pixi_workspace/pixi.toml" --color never --no-progress
    pixi_env="$pixi_workspace/.pixi/envs/default"
    [ -d "$pixi_env" ] || die "Pixi installed no default environment at $pixi_env"
}

ensure_pixi
ensure_pixi_environment
export PATH="$pixi_env/bin:$PATH"

if [ "$dry_run" -eq 1 ]; then
    say "pixi-env: $pixi_env"
    say "game: $game"
    say "output: $output"
    say "cache: $cache"
    say "build: $build_script"
    say "plan: prepare project caches, delegate osx-x64 build to upstream build.sh, verify and add Intel AccessKit"
    exit 0
fi

if [ "$clean" -eq 1 ]; then
    say "clean: $output and generated native libraries"
    rm -rf "$output" "$cache/native-libs" "$cache/accesskit" "$root/out/native/libs/macos-x86_64" "$root/out/native-libs"
fi

if [ -x "$cache/dotnet/dotnet" ]; then
    export DOTNET_ROOT="$cache/dotnet"
    export PATH="$cache/dotnet:$PATH"
fi

"$pixi_env/bin/python3" -I "$root/tools/SteamBroker/gen.py" --check > /dev/null \
    || die "Steam universal stand-in check failed"

say "build: delegating to $build_script"
bash "$build_script" --no-menu "$game"

export RUSTUP_HOME="$cache/rustup"
export CARGO_HOME="$cache/cargo"
if [ ! -x "$CARGO_HOME/bin/rustup" ] && ! command -v rustup >/dev/null 2>&1; then
    say "rustup: installing into $CARGO_HOME"
    curl -fsSL https://sh.rustup.rs -o "$cache/rustup-init.sh"
    RUSTUP_HOME="$RUSTUP_HOME" CARGO_HOME="$CARGO_HOME" \
        sh "$cache/rustup-init.sh" -y --profile minimal --default-toolchain none --no-modify-path
fi
export PATH="$CARGO_HOME/bin:$PATH"
ARCH=x86_64 "$root/scripts/build-accesskit.sh" macos "$output"

say "Built: $output"
