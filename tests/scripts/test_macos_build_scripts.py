"""build.sh and setup.sh support both macOS architectures through the upstream flow."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest

import helpers


UNAME_STUB = """\
#!/bin/sh
if [ "${1:-}" = "-s" ]; then
    echo Darwin
else
    echo "${FAKE_UNAME_M:-x86_64}"
fi
"""

DOTNET_STUB = """\
#!/bin/sh
if [ "${1:-}" = "--list-sdks" ]; then
    printf '%s [/stub]\\n' "$STUB_SDK"
    exit 0
fi
if [ "${1:-}" = "build" ]; then
    rid=
    previous=
    for argument in "$@"; do
        [ "$previous" = "-r" ] && rid=$argument
        previous=$argument
    done
    printf 'dotnet build -r %s\\n' "$rid" >> "$STUB_LOG"
    root="$(cd "$(dirname "$(dirname "$2")")" && pwd)"
    out="$root/out/bin/OniMoono.Host/release_$rid"
    mkdir -p "$out"
    printf apphost > "$out/OniMoono"
    chmod +x "$out/OniMoono"
    printf x > "$out/OniMoono.dll"
    printf x > "$out/FacadeGen.dll"
    exit 0
fi
exit 1
"""

NATIVE_HOST_STUB = """\
#!/bin/sh
printf 'native-host ARCH=%s\\n' "${ARCH:-}" >> "$STUB_LOG"
printf native > "$1"
chmod +x "$1"
mkdir -p "$(dirname "$1")/OniMoono.app/Contents/MacOS"
printf native > "$(dirname "$1")/OniMoono.app/Contents/MacOS/OniMoono"
"""

NOOP_STUB = """\
#!/bin/sh
cat > /dev/null
"""


def write(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(path, mode)


class MacBuildScripts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="mac-build-scripts-")
        self.addCleanup(shutil.rmtree, self.tmp)
        self.tree = os.path.join(self.tmp, "oni-moono")
        os.makedirs(os.path.join(self.tree, "src", "OniMoono.Host"))
        for name in ("build.sh", "setup.sh", "global.json"):
            shutil.copy2(os.path.join(helpers.ROOT, name), self.tree)

        self.stubs = os.path.join(self.tmp, "stubs")
        write(os.path.join(self.stubs, "uname"), UNAME_STUB, 0o755)
        write(os.path.join(self.stubs, "dotnet"), DOTNET_STUB, 0o755)
        write(os.path.join(self.stubs, "xcrun"), "#!/bin/sh\necho /usr/bin/true\n", 0o755)
        write(os.path.join(self.stubs, "pbcopy"), NOOP_STUB, 0o755)
        write(os.path.join(self.tree, "scripts", "build-native-host-mac.sh"), NATIVE_HOST_STUB, 0o755)

        self.home = os.path.join(self.tmp, "home")
        self.game = os.path.join(self.tmp, "game")
        os.makedirs(os.path.join(self.game, "OxygenNotIncluded.app", "Contents", "Resources", "Data", "Managed"))
        self.log = os.path.join(self.tmp, "stub.log")
        with open(os.path.join(helpers.ROOT, "global.json"), encoding="utf-8") as f:
            sdk = json.load(f)["sdk"]["version"]
        self.env = {
            "PATH": self.stubs + os.pathsep + os.environ["PATH"],
            "HOME": self.home,
            "STUB_LOG": self.log,
            "STUB_SDK": sdk,
            "LANG": "C.UTF-8",
        }

    def run_build(self, arch):
        env = dict(self.env)
        env["FAKE_UNAME_M"] = arch
        return subprocess.run(
            ["bash", os.path.join(self.tree, "build.sh"), "--no-menu", self.game],
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )

    def calls(self):
        if not os.path.exists(self.log):
            return []
        with open(self.log, encoding="utf-8") as f:
            return f.read().splitlines()

    def test_intel_build_uses_x64_rid_and_native_host(self):
        result = self.run_build("x86_64")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(
            self.calls(),
            [
                "dotnet build -r osx-x64",
                "native-host ARCH=x86_64",
            ],
        )
        player = os.path.join(self.tree, "out", "player")
        with open(os.path.join(player, "OniMoono"), encoding="utf-8") as f:
            self.assertEqual(f.read(), "native")
        launch = [
            line.strip()
            for line in result.stdout.splitlines()
            if line.strip().startswith(f'"{player}/OniMoono" ')
        ]
        self.assertEqual([f'"{player}/OniMoono" -- %command%'], launch)

    def test_arm64_build_uses_upstream_arm64_rid_and_native_host(self):
        result = self.run_build("arm64")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(
            self.calls(),
            [
                "dotnet build -r osx-arm64",
                "native-host ARCH=arm64",
            ],
        )

    def test_setup_without_player_names_the_intel_archive(self):
        env = dict(self.env)
        env["FAKE_UNAME_M"] = "x86_64"
        result = subprocess.run(
            ["bash", os.path.join(self.tree, "setup.sh"), "--no-menu"],
            env=env,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )

        self.assertEqual(result.returncode, 1)
        self.assertEqual(
            result.stderr.splitlines()[:1],
            ["setup: this folder has no player, only Moono's source code. Download oni-moono-…-osx-x64.zip from"],
        )


if __name__ == "__main__":
    unittest.main()
