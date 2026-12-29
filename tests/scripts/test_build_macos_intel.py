"""Intel macOS build script: path discovery, Pixi bootstrap and safe updates."""

import os
import pathlib
import subprocess
import tempfile
import textwrap
import unittest

import helpers


SCRIPT = os.path.join(helpers.ROOT, "scripts", "build-macos-intel.sh")


def run(args, home, extra_env=None):
    env = dict(os.environ)
    env.update(
        {
            "HOME": home,
            "DOTNET_CLI_TELEMETRY_OPTOUT": "1",
            "DOTNET_NOLOGO": "1",
        }
    )
    if extra_env:
        env.update(extra_env)
    return subprocess.run(
        ["bash", SCRIPT, *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )


def config(output):
    return dict(line.split("=", 1) for line in output.splitlines() if "=" in line)


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.home = self.root / "home"
        self.home.mkdir()

    def steam_game(self, library_name="SteamLibrary"):
        steam = self.home / "Library/Application Support/Steam"
        library = self.root / library_name
        game = library / "steamapps/common/OxygenNotIncluded"
        managed = game / "OxygenNotIncluded.app/Contents/Resources/Data/Managed"
        managed.mkdir(parents=True)
        (steam / "steamapps").mkdir(parents=True)
        (steam / "steamapps/libraryfolders.vdf").write_text(
            textwrap.dedent(
                f'''\
                "libraryfolders"
                {{
                    "0"
                    {{
                        "path" "{library}"
                    }}
                }}
                '''
            ),
            encoding="utf-8",
        )
        return game


class Configuration(Fixture):
    def test_print_config_uses_upstream_output_and_build_script(self):
        game = self.steam_game()
        cache = self.root / "cache"
        result = run(
            ["--print-config"],
            self.home,
            {"ONI_MOONO_CACHE_DIR": str(cache)},
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        values = config(result.stdout)
        self.assertEqual(values["root"], helpers.ROOT)
        self.assertEqual(values["cache"], str(cache))
        self.assertEqual(values["output"], os.path.join(helpers.ROOT, "out", "player"))
        self.assertEqual(values["build_script"], os.path.join(helpers.ROOT, "build.sh"))
        self.assertEqual(values["game"], os.path.realpath(game))
        self.assertEqual(values["pixi_home"], str(cache / "pixi"))

    def test_game_argument_overrides_environment_and_normalizes_bundle(self):
        self.steam_game()
        from_env = self.root / "from-env"
        from_arg = self.root / "from-arg"
        for path in (from_env, from_arg):
            (path / "OxygenNotIncluded.app/Contents/Resources/Data/Managed").mkdir(parents=True)

        result = run(
            ["--print-config", "--game", str(from_arg / "OxygenNotIncluded.app")],
            self.home,
            {"ONI_GAME_DIR": str(from_env)},
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config(result.stdout)["game"], os.path.realpath(from_arg))

    def test_game_is_found_in_a_later_steam_library_with_spaces(self):
        steam = self.home / "Library/Application Support/Steam"
        first = self.root / "SteamLibrary"
        second = self.root / "Second Steam Library"
        game = second / "steamapps/common/OxygenNotIncluded"
        (game / "OxygenNotIncluded.app/Contents/Resources/Data/Managed").mkdir(parents=True)
        (first / "steamapps/common").mkdir(parents=True)
        (steam / "steamapps").mkdir(parents=True)
        (steam / "steamapps/libraryfolders.vdf").write_text(
            textwrap.dedent(
                f'''\
                "libraryfolders"
                {{
                    "0"
                    {{
                        "path" "{first}"
                    }}
                    "1"
                    {{
                        "path" "{second}"
                    }}
                }}
                '''
            ),
            encoding="utf-8",
        )

        result = run(["--print-config"], self.home)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config(result.stdout)["game"], os.path.realpath(game))


class PixiBootstrap(Fixture):
    def test_missing_pixi_is_installed_into_the_project_cache(self):
        self.steam_game()
        installer = self.root / "install-pixi.sh"
        pixi_log = self.root / "pixi.log"
        installer.write_text(
            textwrap.dedent(
                f'''\
                #!/bin/sh
                set -eu
                mkdir -p "$PIXI_BIN_DIR"
                cat > "$PIXI_BIN_DIR/pixi" <<'PIXI'
                #!/bin/sh
                printf '%s\\n' "$*" >> "{pixi_log}"
                previous=
                for argument in "$@"; do
                    if [ "$previous" = "--manifest-path" ]; then
                        mkdir -p "$(dirname "$argument")/.pixi/envs/default"
                    fi
                    previous=$argument
                done
                exit 0
                PIXI
                chmod +x "$PIXI_BIN_DIR/pixi"
                '''
            ),
            encoding="utf-8",
        )
        installer.chmod(0o755)
        cache = self.root / "cache"

        result = run(
            ["--dry-run"],
            self.home,
            {
                "ONI_MOONO_CACHE_DIR": str(cache),
                "ONI_PIXI_INSTALL_URL": installer.as_uri(),
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            },
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        pixi = cache / "pixi/bin/pixi"
        self.assertTrue(pixi.is_file())
        self.assertIn("install --locked", pixi_log.read_text(encoding="utf-8"))
        self.assertIn("pixi:", result.stdout)


class SafeUpdate(Fixture):
    def test_update_stops_when_fast_forward_is_impossible(self):
        repo = self.root / "repo"
        upstream = self.root / "upstream.git"
        repo.mkdir()
        subprocess.run(["git", "init", "-q", "-b", "master"], cwd=repo, check=True)
        subprocess.run(["git", "config", "user.name", "Test"], cwd=repo, check=True)
        subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=repo, check=True)
        (repo / "global.json").write_text('{"sdk":{"version":"10.0.402"}}\n', encoding="utf-8")
        (repo / "src/OniMoono.Host").mkdir(parents=True)
        subprocess.run(["git", "add", "."], cwd=repo, check=True)
        subprocess.run(["git", "commit", "-q", "-m", "base"], cwd=repo, check=True)
        subprocess.run(["git", "clone", "-q", "--bare", str(repo), str(upstream)], check=True)

        (repo / "local.txt").write_text("local\n", encoding="utf-8")
        subprocess.run(["git", "add", "local.txt"], cwd=repo, check=True)
        subprocess.run(["git", "commit", "-q", "-m", "local"], cwd=repo, check=True)
        subprocess.run(["git", "remote", "add", "upstream", str(upstream)], cwd=repo, check=True)
        subprocess.run(["git", "fetch", "-q", "upstream"], cwd=repo, check=True)

        upstream_work = self.root / "upstream-work"
        subprocess.run(["git", "clone", "-q", str(upstream), str(upstream_work)], check=True)
        subprocess.run(["git", "config", "user.name", "Test"], cwd=upstream_work, check=True)
        subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=upstream_work, check=True)
        (upstream_work / "upstream.txt").write_text("upstream\n", encoding="utf-8")
        subprocess.run(["git", "add", "upstream.txt"], cwd=upstream_work, check=True)
        subprocess.run(["git", "commit", "-q", "-m", "upstream"], cwd=upstream_work, check=True)
        subprocess.run(["git", "push", "-q", "origin", "master"], cwd=upstream_work, check=True)

        result = run(
            ["--update", "--print-config"],
            self.home,
            {"ONI_MOONO_ROOT": str(repo)},
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("fast-forward", result.stderr)


class BuildDelegation(Fixture):
    def test_wrapper_runs_upstream_build_script(self):
        repo = self.root / "repo"
        (repo / "src/OniMoono.Host").mkdir(parents=True)
        (repo / "scripts/macos-intel").mkdir(parents=True)
        (repo / "scripts/macos-intel/pixi.toml").write_text(
            "[workspace]\nchannels = [\"conda-forge\"]\nplatforms = [\"osx-64\"]\n",
            encoding="utf-8",
        )
        (repo / "scripts/macos-intel/pixi.lock").write_text("", encoding="utf-8")
        (repo / "global.json").write_text(
            '{"sdk":{"version":"10.0.405"}}\n',
            encoding="utf-8",
        )
        (repo / "scripts/build-macos-intel.sh").write_bytes(
            pathlib.Path(SCRIPT).read_bytes()
        )

        build_log = self.root / "build.log"
        fake_build = repo / "build.sh"
        fake_build.write_text(
            textwrap.dedent(
                f'''\
                #!/bin/sh
                printf '%s\\n' "$@" >> "{build_log}"
                mkdir -p "{repo}/out/player"
                printf native > "{repo}/out/player/OniMoono"
                chmod +x "{repo}/out/player/OniMoono"
                '''
            ),
            encoding="utf-8",
        )
        fake_build.chmod(0o755)

        accesskit_log = self.root / "accesskit.log"
        fake_accesskit = repo / "scripts/build-accesskit.sh"
        fake_accesskit.parent.mkdir(parents=True, exist_ok=True)
        fake_accesskit.write_text(
            textwrap.dedent(
                f'''\
                #!/bin/sh
                printf '%s %s %s\\n' "$1" "$ARCH" "$2" >> "{accesskit_log}"
                printf accesskit > "$2/libaccesskit.dylib"
                '''
            ),
            encoding="utf-8",
        )
        fake_accesskit.chmod(0o755)

        pixi = self.root / "pixi"
        pixi.write_text(
            textwrap.dedent(
                '''\
                #!/bin/sh
                previous=
                for argument in "$@"; do
                    if [ "$previous" = "--manifest-path" ]; then
                        mkdir -p "$(dirname "$argument")/.pixi/envs/default/bin"
                        printf '#!/bin/sh\\nexit 0\\n' > "$(dirname "$argument")/.pixi/envs/default/bin/python3"
                        chmod +x "$(dirname "$argument")/.pixi/envs/default/bin/python3"
                    fi
                    previous=$argument
                done
                '''
            ),
            encoding="utf-8",
        )
        pixi.chmod(0o755)
        (repo / "tools/SteamBroker").mkdir(parents=True)
        (repo / "tools/SteamBroker/gen.py").write_text("", encoding="utf-8")
        game = self.steam_game()

        result = run(
            ["--game", str(game)],
            self.home,
            {
                "ONI_MOONO_ROOT": str(repo),
                "ONI_MOONO_CACHE_DIR": str(self.root / "cache"),
                "PIXI_BIN": str(pixi),
            },
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            build_log.read_text(encoding="utf-8").splitlines(),
            ["--no-menu", os.path.realpath(game)],
        )
        self.assertEqual(
            accesskit_log.read_text(encoding="utf-8").splitlines(),
            [f"macos x86_64 {repo}/out/player"],
        )


if __name__ == "__main__":
    unittest.main()
