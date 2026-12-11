# macOS Intel 构建说明

本文说明如何在 Intel Mac 上，用仓库内的一键脚本构建 Moono 的 `osx-x64` 播放器，包括首次构建、增量构建、upstream 更新、依赖策略、路径发现、产物验证和常见故障。

## 适用范围

- 目标平台：macOS Intel，Mach-O `x86_64`
- 播放器输出：`out/macos-intel/player`
- 构建入口：`scripts/build-macos-intel.sh`
- 游戏版本：Steam 当前版 Oxygen Not Included
- 不使用 Homebrew
- 不自动修改 Steam 启动参数

Apple Silicon 原生 `arm64` 构建仍使用项目原有的 `build.sh` 和 macOS 发布流程，不属于本文范围。

## 快速开始

在仓库根目录执行：

```bash
./scripts/build-macos-intel.sh
```

第一次构建会自动准备缺失的工具和依赖。完成后脚本会打印播放器路径和 Steam 启动参数：

```text
Built: /path/to/oni-moono/out/macos-intel/player
Steam launch options:
"/path/to/oni-moono/out/macos-intel/player/OniMoono" --launcher off -- %command%
```

## 渲染缩放

Intel Mac 默认以窗口原生 backing pixels 的 `75%` 渲染，再放大到原生尺寸显示。这样窗口、Metal drawable 和指针映射仍保持原生大小，主要降低游戏渲染目标的 GPU 开销。

可以在以下位置调整：

- Moono Tweaks 或 Moono Launcher 的 `Graphics` 区：`Render scale`
- `settings.json`：`"renderScale": 0.75`
- 命令行：`--render-scale 0.25..1.0`

可选档位为 `100%`、`75%` 和 `50%`。Intel Mac 默认 `75%`，其他平台默认 `100%`。命令行优先级高于 `settings.json`，临时对比时可启动为：

```text
"/path/to/oni-moono/out/macos-intel/player/OniMoono" --launcher off --render-scale 1 -- %command%
```

## 前置条件

只需要预先准备：

- Intel Mac
- macOS 15 或更高版本
- Xcode Command Line Tools
- Steam 已安装 Oxygen Not Included
- 能访问 GitHub、NuGet、Rust 和 Pixi 依赖源

安装 Xcode 命令行工具：

```bash
xcode-select --install
```

以下工具会在缺失时自动安装到仓库缓存中：

- Pixi `0.86.0`
- `global.json` 指定的 .NET SDK
- Rust 和固定工具链
- CMake、Ninja、pkg-config
- SDL3、FreeType、HarfBuzz、libpng、zlib
- Python 3.13，仅用于 Pixi 构建环境和 Steam 替身生成

## 命令

```bash
# 增量构建当前代码
./scripts/build-macos-intel.sh

# 从 upstream 快进更新后构建
./scripts/build-macos-intel.sh --update

# 清理生成产物后完整构建
./scripts/build-macos-intel.sh --clean

# 只解析环境、依赖和路径，不执行构建
./scripts/build-macos-intel.sh --dry-run

# 打印最终解析出的配置
./scripts/build-macos-intel.sh --print-config

# 手动指定游戏目录
./scripts/build-macos-intel.sh --game "/path/to/OxygenNotIncluded"
```

### `--update`

`--update` 的行为：

1. 优先使用 `upstream` remote；不存在时使用 `origin`。
2. 执行 `git fetch --prune`。
3. 只接受 `master` 的 fast-forward。
4. fast-forward 后继续增量构建。

脚本不会执行以下操作：

- 不 stash
- 不 reset
- 不 rebase
- 不强制覆盖本地修改

如果本地提交已经与 upstream 分叉，或本地修改阻止 fast-forward，脚本会直接停止。

### `--clean`

`--clean` 只清理以下生成目录：

- `out/macos-intel/player`
- `cache/macos-intel/build`
- `cache/macos-intel/native`
- `cache/macos-intel/stamps`

以下下载和工具缓存会保留：

- Pixi
- .NET SDK
- Rust 工具链
- Cargo registry
- NuGet
- GLFW、SDL3_ttf、stb 等源码

## 依赖策略

脚本默认始终使用 Pixi 中的锁定构建环境，即使系统已经安装了 `cmake`、`ninja` 或 `pkg-config`。

这样做是为了保证不同机器上的构建结果一致。系统工具版本、头文件搜索路径和链接库版本都可能不同，直接混用会降低可复现性。

当前固定依赖位于：

- `scripts/macos-intel/pixi.toml`
- `scripts/macos-intel/pixi.lock`

主要版本包括：

| 依赖 | 版本 |
| --- | --- |
| CMake | 4.5.1 |
| Ninja | 1.13.2 |
| pkg-config | 0.29.2 |
| Python | 3.13 |
| FreeType | 2.15.0 |
| HarfBuzz | 12.x |
| libpng | 1.6.59 |
| zlib | 1.3.2 |
| SDL3 | 3.4.22 |

脚本没有提供“使用系统构建工具”模式。这样避免为了节省少量空间而引入 Homebrew、系统路径或版本不一致问题。

## 游戏目录发现

游戏目录按以下顺序解析：

1. `--game PATH`
2. `ONI_GAME_DIR`
3. Steam 的 `libraryfolders.vdf` 中列出的每个库

以下两种路径都可以：

```text
/path/to/OxygenNotIncluded
/path/to/OxygenNotIncluded.app
```

如果 Steam 使用多个库、库路径包含空格，脚本也能逐行解析并找到游戏。

也可以额外指定 Steam 根目录：

```bash
ONI_STEAM_ROOT="/path/to/Steam:/another/Steam" \
  ./scripts/build-macos-intel.sh
```

## 路径与缓存

所有默认路径都相对于仓库自身，不包含固定用户名、固定项目目录或固定 Steam 库路径。

| 用途 | 默认路径 |
| --- | --- |
| 构建缓存 | `cache/macos-intel` |
| 最终播放器 | `out/macos-intel/player` |
| 自动安装的 Pixi | `cache/macos-intel/pixi` |
| Pixi 环境 | `cache/macos-intel/pixi-workspace/.pixi/envs/default` |
| .NET SDK | `cache/macos-intel/dotnet` |
| Rust | `cache/macos-intel/rustup`、`cache/macos-intel/cargo` |
| NuGet | `cache/macos-intel/nuget` |
| 原生依赖源码 | `cache/macos-intel/src` |
| 原生依赖构建目录 | `cache/macos-intel/build` |
| 原生依赖产物 | `cache/macos-intel/native` |
| 增量标记 | `cache/macos-intel/stamps` |

可通过环境变量覆盖：

| 环境变量 | 作用 |
| --- | --- |
| `ONI_MOONO_ROOT` | 仓库根目录 |
| `ONI_GAME_DIR` | Oxygen Not Included 目录 |
| `ONI_MOONO_CACHE_DIR` | 构建缓存目录 |
| `ONI_MOONO_OUTPUT_DIR` | 最终播放器目录 |
| `ONI_PIXI_HOME` | Pixi 自动安装目录 |
| `ONI_PIXI_VERSION` | Pixi 自动安装版本，默认 `0.86.0` |
| `ONI_PIXI_INSTALL_URL` | Pixi 安装器地址，可替换为镜像 |
| `ONI_STEAM_ROOT` | 额外 Steam 根目录，多个用 `:` 分隔 |

## Pixi 自动安装

脚本会按以下顺序查找 Pixi：

1. `PIXI_BIN`
2. 当前 `PATH`
3. `cache/macos-intel/pixi/bin/pixi`
4. 以上都没有时，从官方安装器自动安装

自动安装时：

- 默认版本固定为 `0.86.0`
- 安装到项目缓存
- 设置 `PIXI_NO_PATH_UPDATE=1`
- 不修改 `.zshrc`、`.bashrc` 或其他 shell 启动文件
- 只对当前构建脚本进程加入 `PATH`

## 构建流程

脚本按以下顺序执行：

1. 从脚本位置解析仓库根目录。
2. 解析缓存、输出和游戏目录。
3. 检查 macOS 和 `x86_64`。
4. 检查 Xcode Command Line Tools。
5. 查找或安装 Pixi。
6. 按 `pixi.lock` 安装构建环境。
7. 查找或安装 `global.json` 指定的 .NET SDK。
8. 创建指向游戏 `Data` 目录的临时 `OniGameDir`。
9. 构建 x86_64 GLFW。
10. 构建 x86_64 SDL3_ttf。
11. 构建 x86_64 stb。
12. 构建或复用 x86_64 AccessKit。
13. 发布 `src/OniMoono.Host` 为 `osx-x64` 自包含播放器。
14. 构建原生 `OniMoono` 和 `OniMoono.app`。
15. 生成 universal2 Steam 替身 `libmoono_steam_api.dylib`。
16. 检查输出中的每个 Mach-O 是否包含 `x86_64`。

### 固定的原生源码

脚本固定以下上游提交，避免每次构建拉取到不同代码：

| 组件 | 来源 | 固定提交/版本 |
| --- | --- | --- |
| GLFW | RocketWerkz/glfw | `d02a9def75dc5e03411d7f7fc5e0fbad506d2938` |
| SDL3_ttf | libsdl-org/SDL_ttf | `a1ce3670aec736ecbf0936c43f2f0cc53aa61e5b`，3.2.2 |
| stb | nothings/stb | `6b5799bae8a1fe3792691ef4b72ae26434c3e799`，stb_image 2.34 |
| AccessKit | `src/OniMoono.NativeLibs/sources.sh` | 由项目自身固定 |
| Steamworks.NET | rlabrecque/Steamworks.NET | `53d17180582752d7d8c9a757742da3a52dfc33d4` |

## 增量构建

默认构建是增量模式。

### MSBuild

`dotnet publish` 不清理输出目录，使用 MSBuild 自己的增量状态。只有受影响的托管项目会重新编译。

### 原生组件

以下阶段使用输入哈希标记：

- GLFW
- SDL3_ttf
- stb
- AccessKit
- 原生启动器
- `OniMoono.app`
- Steam universal 替身

输入没有变化时，会直接复用缓存：

```text
native: GLFW cached
native: SDL3_ttf cached
native: stb cached
native: AccessKit cached
native: host and app bundle cached
steam: universal stand-in cached
```

当前机器上的热构建实测约 12–13 秒，主要时间用于 `dotnet publish` 的增量检查。

## 输出内容

默认输出：

```text
out/macos-intel/player/
```

主要文件：

- `OniMoono`：x86_64 原生启动器
- `OniMoono.app`：用于 Game Mode 和 Launch Services 的应用包
- `libaccesskit.dylib`：x86_64 屏幕阅读器支持
- `libmoono_steam_api.dylib`：`x86_64 + arm64` universal Steam 替身
- GLFW、SDL3、SDL3_ttf、FreeType、HarfBuzz、libpng、zlib 等运行库
- 自包含 .NET 运行时和 Moono 托管程序集

## Steam 启动参数

构建完成后，将脚本打印的命令填入：

```text
Steam → Oxygen Not Included → 属性 → 启动选项
```

示例：

```text
"/path/to/oni-moono/out/macos-intel/player/OniMoono" --launcher off -- %command%
```

当前建议使用 `--launcher off`：

- 性能测试更接近游戏直接呈现路径
- 避免沙盒启动器的远端呈现路径影响帧率
- 避免当前 Retina 逻辑点尺寸导致的低分辨率呈现问题

如果需要启动器：

```text
"/path/to/oni-moono/out/macos-intel/player/OniMoono" --launcher on -- %command%
```

## 验证

脚本结束前会自动检查所有 Mach-O：

```text
verify: 33 Mach-O files include x86_64
```

也可以手动检查：

```bash
file out/macos-intel/player/OniMoono
lipo -archs out/macos-intel/player/libmoono_steam_api.dylib
codesign --verify --strict --deep out/macos-intel/player/OniMoono.app
```

预期：

- `OniMoono`：Mach-O executable `x86_64`
- Steam 替身：`x86_64 arm64`
- 所有 Mach-O 至少包含 `x86_64`
- App Bundle 签名验证通过

## 测试

构建脚本测试：

```bash
python3 -m unittest discover -s tests/scripts -p 'test_build_macos_intel.py' -v
```

覆盖：

- 仓库相对路径
- 环境变量覆盖
- `--game` 优先级
- `.app` 路径归一化
- Steam 多库和带空格路径
- Pixi 缺失时自动安装
- 无法 fast-forward 时停止更新

Steam universal 替身测试：

```bash
python3 -m unittest discover -s tests/scripts -p 'test_steam_broker.py' -v
python3 -I tools/SteamBroker/gen.py --check
```

注意：仓库的完整 `tests/scripts` 套件在 macOS 上仍会包含 Linux/E2E 专用失败，例如缺少 `/proc`、`flock`、PIL、`mapfile`，以及旧 `setup.sh` 只接受 arm64。这些失败不代表 Intel 构建脚本失败。

## 常见问题

### 找不到游戏

显式传入：

```bash
./scripts/build-macos-intel.sh --game "/path/to/OxygenNotIncluded"
```

或：

```bash
ONI_GAME_DIR="/path/to/OxygenNotIncluded" \
  ./scripts/build-macos-intel.sh
```

### `--update` 无法 fast-forward

说明本地分支和 upstream 已分叉，或本地修改与 upstream 冲突。脚本不会自动处理。先自行提交、合并或移走相关修改，再重试。

### Pixi 下载失败

可以通过镜像或本地安装器覆盖：

```bash
ONI_PIXI_INSTALL_URL="https://your-mirror/install.sh" \
  ./scripts/build-macos-intel.sh
```

### Xcode clang 不可用

```bash
xcode-select --install
xcrun --find clang
```

### 原生缓存异常

先执行：

```bash
./scripts/build-macos-intel.sh --clean
```

如果仍失败，可以只清理项目内对应缓存：

```bash
rm -rf cache/macos-intel/build cache/macos-intel/native cache/macos-intel/stamps
```

不要删除仓库外的工具目录。

### 架构检查失败

脚本会指出具体文件：

```text
<file> has no x86_64 slice
```

这通常表示使用了错误的系统库、错误的 CMake 架构或残留的 arm64 产物。执行 `--clean` 后重新构建，并确认没有手动修改 `CMAKE_OSX_ARCHITECTURES`。

## 当前限制

- 仅支持 Intel Mac 的 `osx-x64` 构建。
- 不支持在 Apple Silicon 上通过 Rosetta 构建。
- 不自动写入 Steam 启动选项。
- 不使用系统 `cmake`、`ninja`、`pkg-config`，始终使用 Pixi 锁定环境。
- 沙盒启动器的远端呈现路径仍有 Retina 尺寸问题，当前建议使用 `--launcher off`。
