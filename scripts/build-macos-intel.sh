#!/usr/bin/env bash
# 在 Intel Mac 上增量构建 Moono，并自动准备可复现的构建依赖。
#
# 默认只构建当前检出；--update 才 fetch upstream 并 fast-forward。
# 不修改 Steam 配置，不依赖 Homebrew，不写死用户、仓库或游戏目录。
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
  ONI_MOONO_OUTPUT_DIR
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
output="${ONI_MOONO_OUTPUT_DIR:-$root/out/macos-intel/player}"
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

[ -f "$root/global.json" ] && [ -d "$root/src/OniMoono.Host" ] || die "$root is not a Moono source checkout"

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
    printf 'game=%s\n' "$game"
    printf 'pixi_home=%s\n' "$pixi_home"
    printf 'pixi_manifest=%s\n' "$pixi_manifest"
    exit 0
fi

[ "$(uname -s)" = Darwin ] || die "this build needs macOS"
[ "$(uname -m)" = x86_64 ] || die "this build targets Intel x86_64; this Mac is $(uname -m)"

mkdir -p "$cache" "$output" "$cache/tmp"
export TMPDIR="$cache/tmp"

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
export CMAKE_PREFIX_PATH="$pixi_env"
export PKG_CONFIG_PATH="$pixi_env/lib/pkgconfig:$pixi_env/share/pkgconfig"
export DYLD_FALLBACK_LIBRARY_PATH="$pixi_env/lib:${DYLD_FALLBACK_LIBRARY_PATH:-}"

if [ "$dry_run" -eq 1 ]; then
    say "pixi-env: $pixi_env"
    say "game: $game"
    say "output: $output"
    say "cache: $cache"
    say "plan: install locked Pixi packages, prepare .NET, build x86_64 natives, publish osx-x64, verify Mach-O"
    exit 0
fi

if [ "$clean" -eq 1 ]; then
    say "clean: $output and generated native build directories"
    rm -rf "$output" "$cache/build" "$cache/native" "$cache/stamps"
    mkdir -p "$output"
fi

command -v xcrun >/dev/null 2>&1 && xcrun --find clang >/dev/null 2>&1 || die "Xcode command-line tools are required (xcode-select --install)"
for tool in curl git shasum otool lipo file install_name_tool codesign; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required"
done

sha256() {
    shasum -a 256 | awk '{print $1}'
}

digest() {
    printf '%s\n' "$@" | sha256
}

stamp_matches() {
    local name="$1" want="$2"
    [ -f "$cache/stamps/$name" ] && [ "$(cat "$cache/stamps/$name")" = "$want" ]
}

has_rpath() {
    local file="$1" rpath="$2"
    otool -l "$file" | awk -v want="$rpath" '
        /cmd LC_RPATH/ {
            getline
            getline
            if ($1 == "path" && $2 == want) found = 1
        }
        END { exit found ? 0 : 1 }
    '
}

verify_player_rpath() {
    has_rpath "$output/OniMoono" @executable_path \
        || die "$output/OniMoono has no LC_RPATH @executable_path; its launcher cannot find SDL's @rpath dependencies"
}

ensure_player_rpath() {
    local player="$output/OniMoono"
    has_rpath "$player" @executable_path && return
    say "player: adding @executable_path rpath for SDL"
    install_name_tool -add_rpath @executable_path "$player" \
        || die "$player could not take the @executable_path rpath"
    codesign --force --sign - "$player" >/dev/null 2>&1 \
        || die "$player could not be signed again after its rpath changed"
}

write_stamp() {
    local name="$1" want="$2"
    mkdir -p "$cache/stamps"
    printf '%s\n' "$want" > "$cache/stamps/$name"
}

ensure_source() {
    local name="$1" url="$2" commit="$3"
    local dir="$cache/src/$name"
    if [ ! -d "$dir/.git" ]; then
        mkdir -p "$(dirname "$dir")"
        git clone -q "$url" "$dir"
    fi
    if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" != "$commit" ]; then
        git -C "$dir" fetch -q origin "$commit"
        git -C "$dir" switch -q --detach "$commit"
    fi
}

ensure_dotnet() {
    local version installer dotnet_dir
    version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$root/global.json")
    [ -n "$version" ] || die "global.json names no SDK version"
    dotnet_dir="$cache/dotnet"
    dotnet="$dotnet_dir/dotnet"
    if ! [ -x "$dotnet" ] || ! "$dotnet" --list-sdks 2>/dev/null | grep -q "^$version "; then
        installer="$cache/dotnet-install.sh"
        say "dotnet: installing SDK $version into $dotnet_dir"
        curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$installer"
        bash "$installer" --version "$version" --install-dir "$dotnet_dir" --no-path
    fi
    [ -x "$dotnet" ] || die ".NET SDK installation failed"
    export DOTNET_ROOT="$dotnet_dir"
    export DOTNET_CLI_HOME="$cache/dotnet-home"
    export NUGET_PACKAGES="$cache/nuget"
    export DOTNET_CLI_TELEMETRY_OPTOUT=1
    export DOTNET_NOLOGO=1
}

ensure_rustup() {
    export RUSTUP_HOME="$cache/rustup"
    export CARGO_HOME="$cache/cargo"
    if ! [ -x "$CARGO_HOME/bin/rustup" ]; then
        say "rustup: installing into $CARGO_HOME"
        curl -fsSL https://sh.rustup.rs -o "$cache/rustup-init.sh"
        RUSTUP_HOME="$RUSTUP_HOME" CARGO_HOME="$CARGO_HOME" \
            sh "$cache/rustup-init.sh" -y --profile minimal --default-toolchain none --no-modify-path
    fi
    export PATH="$CARGO_HOME/bin:$PATH"
}

native_stage="$cache/native"
build_root="$cache/build"
mkdir -p "$native_stage" "$build_root"

build_glfw() {
    local commit="d02a9def75dc5e03411d7f7fc5e0fbad506d2938"
    local src="$cache/src/glfw" build="$build_root/glfw" install="$native_stage"
    local want
    want=$(digest glfw "$commit" "$(sha256 < "$pixi_lock")" x86_64 shared)
    if stamp_matches glfw "$want" && [ -f "$install/lib/libglfw.3.5.dylib" ]; then
        say "native: GLFW cached"
        cp -L "$install/lib/libglfw.3.5.dylib" "$install/"
        ln -sfn libglfw.3.5.dylib "$install/libglfw.3.dylib"
        ln -sfn libglfw.3.5.dylib "$install/libglfw.dylib"
        return
    fi
    say "native: building GLFW x86_64"
    ensure_source glfw https://github.com/RocketWerkz/glfw.git "$commit"
    rm -rf "$build"
    cmake -S "$src" -B "$build" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_OSX_ARCHITECTURES=x86_64 \
        -DCMAKE_INSTALL_PREFIX="$install" \
        -DBUILD_SHARED_LIBS=ON \
        -DGLFW_BUILD_EXAMPLES=OFF \
        -DGLFW_BUILD_TESTS=OFF \
        -DGLFW_BUILD_DOCS=OFF
    cmake --build "$build" --target install
    cp -L "$install/lib/libglfw.3.5.dylib" "$install/"
    ln -sfn libglfw.3.5.dylib "$install/libglfw.3.dylib"
    ln -sfn libglfw.3.5.dylib "$install/libglfw.dylib"
    write_stamp glfw "$want"
}

build_sdlttf() {
    local commit="a1ce3670aec736ecbf0936c43f2f0cc53aa61e5b"
    local src="$cache/src/SDL_ttf" build="$build_root/SDL_ttf"
    local want
    want=$(digest sdlttf "$commit" "$(sha256 < "$pixi_lock")" x86_64 shared)
    if stamp_matches sdlttf "$want" && [ -f "$native_stage/lib/libSDL3_ttf.0.dylib" ]; then
        say "native: SDL3_ttf cached"
        cp -L "$native_stage/lib/libSDL3_ttf.0.dylib" "$native_stage/"
        return
    fi
    say "native: building SDL3_ttf x86_64"
    ensure_source SDL_ttf https://github.com/libsdl-org/SDL_ttf.git "$commit"
    rm -rf "$build"
    cmake -S "$src" -B "$build" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_OSX_ARCHITECTURES=x86_64 \
        -DCMAKE_PREFIX_PATH="$pixi_env" \
        -DCMAKE_INSTALL_PREFIX="$native_stage" \
        -DSDLTTF_VENDORED=OFF \
        -DSDLTTF_HARFBUZZ=ON \
        -DSDLTTF_SAMPLES=OFF \
        -DSDLTTF_INSTALL_CPACK=OFF
    cmake --build "$build" --target install
    cp -L "$native_stage/lib/libSDL3_ttf.0.dylib" "$native_stage/"
    cp -L "$pixi_env/lib/libSDL3.0.dylib" "$native_stage/"
    write_stamp sdlttf "$want"
}

build_stb() {
    local commit="6b5799bae8a1fe3792691ef4b72ae26434c3e799"
    local src="$cache/src/stb" want
    mkdir -p "$src"
    if [ ! -f "$src/stb_image.h" ] || [ "$(sha256 < "$src/stb_image.h")" != "dfc2aadda6295f67f677587773f25e5bf8c8ad427ed0db7c518525c91e72e020" ]; then
        curl -fsSL "https://raw.githubusercontent.com/nothings/stb/$commit/stb_image.h" -o "$src/stb_image.h"
    fi
    if [ ! -f "$src/stb_image_write.h" ] || [ "$(sha256 < "$src/stb_image_write.h")" != "5d89edc8bffd848f3e138b2a1dbec67aadbed591894bde16ade7c83dc233af9b" ]; then
        curl -fsSL "https://raw.githubusercontent.com/nothings/stb/$commit/stb_image_write.h" -o "$src/stb_image_write.h"
    fi
    want=$(digest stb "$commit" "$(sha256 < "$src/stb_image.h")" "$(sha256 < "$src/stb_image_write.h")" "$(sha256 < "$root/scripts/macos-intel/stb.c")")
    if stamp_matches stb "$want" && [ -f "$native_stage/libstb.dylib" ]; then
        say "native: stb cached"
        return
    fi
    say "native: building stb x86_64"
    xcrun clang -dynamiclib -arch x86_64 -O2 -DNDEBUG -I"$src" \
        "$root/scripts/macos-intel/stb.c" -o "$native_stage/libstb.dylib"
    write_stamp stb "$want"
}

copy_runtime_libraries() {
    local name
    for name in \
        libSDL3.0.dylib libfreetype.6.dylib libharfbuzz.0.dylib libpng16.16.dylib \
        libglib-2.0.0.dylib libgraphite2.3.dylib libiconv.2.dylib libintl.8.dylib \
        libpcre2-8.0.dylib libz.1.dylib; do
        [ -f "$pixi_env/lib/$name" ] || die "Pixi environment is missing $name"
        cp -L "$pixi_env/lib/$name" "$output/"
    done
    ln -sfn libfreetype.6.dylib "$output/libfreetype.dylib"
    cp -L "$native_stage/libglfw.3.5.dylib" "$output/"
    ln -sfn libglfw.3.5.dylib "$output/libglfw.3.dylib"
    ln -sfn libglfw.3.5.dylib "$output/libglfw.dylib"
    cp -L "$native_stage/libSDL3.0.dylib" "$output/"
    cp -L "$native_stage/libSDL3_ttf.0.dylib" "$output/"
    cp -L "$native_stage/libstb.dylib" "$output/"
}

build_accesskit() {
    local want cached="$cache/accesskit/libaccesskit.dylib"
    want=$(digest accesskit x86_64 "$(sha256 < "$root/src/OniMoono.NativeLibs/sources.sh")" "$(sha256 < "$root/scripts/build-accesskit.sh")")
    if stamp_matches accesskit "$want" && [ -f "$cached" ]; then
        say "native: AccessKit cached"
        cp "$cached" "$output/libaccesskit.dylib"
        return
    fi
    say "native: building AccessKit x86_64"
    ensure_rustup
    export ONI_NATIVE_SOURCES="$cache/native-sources"
    ARCH=x86_64 "$root/scripts/build-accesskit.sh" macos "$output"
    mkdir -p "$(dirname "$cached")"
    cp "$output/libaccesskit.dylib" "$cached"
    write_stamp accesskit "$want"
}

build_host() {
    local game_stage="$cache/game"
    mkdir -p "$game_stage"
    ln -sfn "$game/OxygenNotIncluded.app/Contents/Resources/Data" "$game_stage/OxygenNotIncluded_Data"
    say "host: publishing osx-x64"
    (cd "$root" && "$dotnet" publish "$root/src/OniMoono.Host" \
        -c Release -r osx-x64 --self-contained true \
        -p:OniGameDir="$game_stage" \
        -p:MoonoTestHooks=false \
        -o "$output" -v q -nologo)
}

build_native_host() {
    local want
    want=$(digest native-host x86_64 \
        "$(find "$root/src/OniMoono.NativeHost" -maxdepth 1 -type f -exec shasum -a 256 {} + | sort | sha256)" \
        "$(sha256 < "$output/libaccesskit.dylib")" \
        "$(sha256 < "$native_stage/libSDL3.0.dylib")" \
        "$(sha256 < "$native_stage/libSDL3_ttf.0.dylib")")
    if stamp_matches native-host "$want" && [ -x "$output/OniMoono" ] && [ -d "$output/OniMoono.app" ]; then
        say "native: host and app bundle cached"
        return
    fi
    say "native: building host and app bundle"
    ARCH=x86_64 MAC_SDL_DIR="$native_stage" MOONO_TEST_HOOKS=0 \
        "$root/scripts/build-native-host-mac.sh" "$output/OniMoono"
    write_stamp native-host "$want"
}

build_steam_standin() {
    local commit="53d17180582752d7d8c9a757742da3a52dfc33d4"
    local src="$root/cache/steamworks.net" want
    if [ ! -d "$src/.git" ]; then
        mkdir -p "$(dirname "$src")"
        git clone -q https://github.com/rlabrecque/Steamworks.NET "$src"
    fi
    if [ "$(git -C "$src" rev-parse HEAD 2>/dev/null || true)" != "$commit" ]; then
        git -C "$src" fetch -q origin "$commit"
        git -C "$src" switch -q --detach "$commit"
    fi
    want=$(digest steam-standin "$commit" \
        "$(sha256 < "$root/tools/SteamBroker/gen.py")" \
        "$(sha256 < "$root/src/ThirdParty/Steamworks.NET/Runtime/autogen/NativeMethods.cs")" \
        "$(sha256 < "$src/CodeGen/steam/steam_api.json")")
    if stamp_matches steam-standin "$want" && [ -f "$output/libmoono_steam_api.dylib" ]; then
        say "steam: universal stand-in cached"
        return
    fi
    say "steam: generating universal stand-in"
    "$pixi_env/bin/python3" -I "$root/tools/SteamBroker/gen.py"
    cp "$root/src/OniMoono.Host/Sandbox/Steam/libmoono_steam_api.dylib" "$output/"
    write_stamp steam-standin "$want"
}

verify_architectures() {
    local file archs count=0
    while IFS= read -r -d '' file; do
        if file -b "$file" | grep -q 'Mach-O'; then
            archs=$(lipo -archs "$file" 2>/dev/null || true)
            case " $archs " in
                *" x86_64 "*) ;;
                *) die "$file has no x86_64 slice ($archs)" ;;
            esac
            count=$((count + 1))
        fi
    done < <(find "$output" -type f -print0)
    [ "$count" -gt 0 ] || die "no Mach-O files were found in $output"
    say "verify: $count Mach-O files include x86_64"
}

ensure_dotnet
build_glfw
build_sdlttf
build_stb
copy_runtime_libraries
build_accesskit
build_host
build_native_host
ensure_player_rpath
verify_player_rpath
build_steam_standin
verify_architectures

say "Built: $output"
say "Steam launch options:"
printf '"%s" --launcher off -- %%command%%\n' "$output/OniMoono"
