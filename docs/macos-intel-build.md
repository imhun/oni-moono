# macOS Intel 构建说明

本文说明如何在 Intel Mac 上构建 Moono 的 `osx-x64` 播放器。

构建主流程与上游 `build.sh` / `setup.sh` 一致；fork 只增加宿主架构识别、x86_64 AccessKit、universal2 Steam 替身和便于更新/清理的薄封装。

## 适用范围

- 目标平台：macOS 15 或更高版本，Intel `x86_64`
- 播放器输出：`out/player`
- 上游主入口：`./build.sh`
- Intel 薄封装：`./scripts/build-macos-intel.sh`
- 游戏版本：Steam 当前版 Oxygen Not Included
- 不使用 Homebrew
- 不自动写入 Steam 启动选项

Apple Silicon 直接使用上游 `./build.sh`。

## 快速开始

上游标准流程：

```bash
./build.sh --no-menu
```

需要额外使用 `--update`、`--clean`、项目内缓存、AccessKit 和 Steam 替身校验时：

```bash
./scripts/build-macos-intel.sh
```

两种方式都会把播放器构建到 `out/player`，并在结束时运行 `setup.sh` 输出 Steam 启动选项。

## 前置条件

只需要：

- Intel Mac
- macOS 15 或更高版本
- Xcode Command Line Tools
- Steam 已安装 Oxygen Not Included
- 能访问 GitHub、NuGet、Rust 和 Pixi 依赖源

安装 Xcode 命令行工具：

```bash
xcode-select --install
```

上游 `build.sh` 会按 `global.json` 安装或使用 .NET SDK；原生库、Rust 和 Pixi 由首次构建自动准备到标准目录或项目缓存。

## 命令

```bash
# 上游标准流程
./build.sh

# Intel 增量构建
./scripts/build-macos-intel.sh

# 从 upstream 快进更新后构建
./scripts/build-macos-intel.sh --update

# 清理生成产物后完整构建
./scripts/build-macos-intel.sh --clean

# 只解析环境和路径
./scripts/build-macos-intel.sh --dry-run

# 打印最终配置
./scripts/build-macos-intel.sh --print-config

# 手动指定游戏目录
./scripts/build-macos-intel.sh --game "/path/to/OxygenNotIncluded"
```

### `--update`

薄封装执行：

1. 优先使用 `upstream` remote；不存在时使用 `origin`。
2. 执行 `git fetch --prune`。
3. 只接受 `master` 的 fast-forward。
4. fast-forward 后继续构建。

它不会 stash、reset、rebase 或覆盖本地修改。上游已分叉时直接停止。

### `--clean`

`--clean` 清理：

- `out/player`
- `out/native/libs/macos-x86_64`
- `out/native-libs`
- `cache/macos-intel/native-libs`
- `cache/macos-intel/accesskit`

以下缓存保留：

- Pixi 与 Python 环境
- .NET SDK 和 NuGet
- Rust/Cargo
- 原生依赖源码与固定 CMake 压缩包

## 与上游的分工

核心构建不再由 Intel 脚本重复实现，而是统一交给上游：

| 步骤 | 实现 |
| --- | --- |
| 游戏目录检查 | 上游 `setup.sh` |
| .NET SDK 选择/安装 | 上游 `build.sh` |
| 选择 `osx-x64` / `osx-arm64` | 上游 `build.sh`，按 `uname -m` 自动判断 |
| 原生库源码、CMake 和缓存 | 上游 `NativeLibs.props`、`build-native-libs-unix.sh`、`sources.sh` |
| 自包含托管播放器构建 | 上游 `dotnet build` |
| 原生 `OniMoono` 和 `OniMoono.app` | 上游 `build-native-host-mac.sh` |
| Steam 启动选项输出 | 上游 `setup.sh` |

Intel fork 保留的差异只有：

- `build.sh` 支持 Intel 的 `osx-x64`
- `setup.sh` 接受 `x86_64`
- x86_64 AccessKit 构建
- universal2 `libmoono_steam_api.dylib`
- `scripts/build-macos-intel.sh` 提供的更新、清理和项目缓存薄封装

## 架构与依赖

上游原生库由 `src/OniMoono.NativeLibs/sources.sh` 固定源码提交和 SHA-256：

- GLFW
- stb
- FreeType
- VMA
- shaderc
- SPIRV-Tools
- SDL3
- SDL3_ttf

CMake 由上游脚本下载固定版本 4.5.2，并使用 Xcode `clang` 编译。`NativeLibs.props` 会在 `RuntimeIdentifier=osx-x64` 时选择 `ARCH=x86_64`。

`scripts/macos-intel/pixi.toml` 只固定 Python 3.13，用于验证 universal2 Steam 替身；不再承担 CMake 或游戏运行库构建。

AccessKit 仍由 `scripts/build-accesskit.sh` 使用 Rust 1.94.0 构建 x86_64 版本。

## 路径与缓存

所有仓库内路径都相对于仓库自身，不写死用户或项目目录。

| 用途 | 路径 |
| --- | --- |
| 最终播放器 | `out/player` |
| 上游原生库产物 | `out/native/libs/macos-x86_64` |
| Pixi | `cache/macos-intel/pixi` |
| Pixi 环境 | `cache/macos-intel/pixi-workspace/.pixi/envs/default` |
| 原生库缓存 | `cache/macos-intel/native-libs` |
| 原生依赖源码 | `cache/macos-intel/native-sources` |
| Rust | `cache/macos-intel/rustup`、`cache/macos-intel/cargo` |
| NuGet | `cache/macos-intel/nuget` |
| .NET SDK（存在时优先使用） | `cache/macos-intel/dotnet` |

可通过环境变量覆盖：

| 环境变量 | 作用 |
| --- | --- |
| `ONI_MOONO_ROOT` | 仓库根目录 |
| `ONI_GAME_DIR` | Oxygen Not Included 目录 |
| `ONI_MOONO_CACHE_DIR` | 构建缓存目录 |
| `ONI_PIXI_HOME` | Pixi 自动安装目录 |
| `ONI_PIXI_VERSION` | Pixi 自动安装版本，默认 `0.86.0` |
| `ONI_PIXI_INSTALL_URL` | Pixi 安装器地址 |
| `ONI_STEAM_ROOT` | 额外 Steam 根目录，多个用 `:` 分隔 |
| `ONI_NATIVE_LIBS_CACHE` | 原生库产物缓存 |
| `ONI_NATIVE_SOURCES` | 原生依赖源码缓存 |

## 增量构建

- MSBuild 管理托管项目增量状态。
- `scripts/build-native-libs-unix.sh` 按源码、脚本和架构哈希复用原生库。
- AccessKit 按源码固定项和脚本哈希复用。
- `build.sh` 每次重新组装 `out/player`，不再维护第二套输出目录。

## 输出内容

```text
out/player/
```

主要文件：

- `OniMoono`：x86_64 原生启动器
- `OniMoono.app`：用于 Game Mode 和 Launch Services
- `libaccesskit.dylib`：x86_64 屏幕阅读器支持（薄封装构建时提供）
- `libmoono_steam_api.dylib`：`x86_64 + arm64` universal Steam 替身
- `libglfw.dylib`、`libstb.dylib`、`libfreetype.dylib`
- `libvma.dylib`、`libshaderc_shared.dylib`、`libSPIRV-Tools-shared.dylib`
- `libSDL3.0.dylib`、`libSDL3_ttf.0.dylib`
- 自包含 .NET 运行时和 Moono 托管程序集

## Steam 启动参数

构建结束后，`setup.sh` 会打印启动选项。当前输出路径为：

```text
"<仓库路径>/out/player/OniMoono" -- %command%
```

如果需要强制跳过 Moono 启动器：

```text
"<仓库路径>/out/player/OniMoono" --launcher off -- %command%
```

此前使用 `out/macos-intel/player` 的 Steam 配置需要改为 `out/player`。

## 验证

手动检查：

```bash
file out/player/OniMoono
lipo -archs out/player/libmoono_steam_api.dylib
lipo -archs out/player/libaccesskit.dylib
codesign --verify --strict --deep out/player/OniMoono.app
```

预期：

- `OniMoono` 为 `Mach-O 64-bit executable x86_64`
- Steam 替身为 `x86_64 arm64`
- AccessKit 包含 `x86_64`
- App Bundle 签名验证通过

脚本测试：

```bash
python3 -m unittest discover -s tests/scripts -p 'test_macos_build_scripts.py' -v
python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v
python3 -m unittest discover -s tests/scripts -p 'test_steam_broker.py' -v
python3 -I tools/SteamBroker/gen.py --check
```

## 常见问题

### 找不到游戏

```bash
./scripts/build-macos-intel.sh --game "/path/to/OxygenNotIncluded"
```

或：

```bash
ONI_GAME_DIR="/path/to/OxygenNotIncluded" \
  ./scripts/build-macos-intel.sh
```

### `--update` 无法 fast-forward

表示本地提交或修改已经与 upstream 分叉。脚本不会自动重置。先完成合并或清理本地修改后再执行。

### 原生缓存异常

```bash
./scripts/build-macos-intel.sh --clean
```

或只删除生成缓存：

```bash
rm -rf out/player out/native/libs/macos-x86_64 out/native-libs \
  cache/macos-intel/native-libs cache/macos-intel/accesskit
```

不要删除仓库外的工具目录。

## 当前限制

- `scripts/build-macos-intel.sh` 仅用于 Intel `x86_64`。
- Apple Silicon 应直接使用上游 `./build.sh`。
- 不自动写入 Steam 启动选项。
- 不使用 Homebrew 或系统 CMake。
