"""Run isolated Lua 5.1 simulations and optionally verify the Rust-built mission."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

from lupa.lua51 import LuaRuntime


ROOT = Path(__file__).resolve().parents[1]
SERVICES = ROOT.parents[1] / "services"


def run(path, *args):
    lua = LuaRuntime(encoding=None)
    lua.execute(path.read_bytes(), *args, name="@" + path.as_posix())


def verify_package(path, manifest):
    with zipfile.ZipFile(path) as archive:
        script = archive.read(manifest["script"])
        source = b"".join(Path(name + ".lua").read_bytes() + b"\n"
                          for name in manifest["modules"])
        if not script.endswith(source):
            raise ValueError("Packed Lua does not match campaign.json and current sources")
        run(Path("tests/package.lua"), archive.read("mission"), archive.read("options"),
            archive.read("l10n/DEFAULT/dictionary"), script, archive.read("warehouses"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--source-only", action="store_true")
    mode.add_argument("--miz", type=Path, help="verify an existing local build instead of using Cargo")
    args = parser.parse_args()
    package = args.miz.resolve() if args.miz else None
    os.chdir(ROOT)
    manifest = json.loads(Path("campaign.json").read_bytes())
    for path in sorted(Path(".").rglob("*.lua")):
        LuaRuntime(encoding=None).compile(path.read_bytes(), name="@" + path.as_posix())
    for test in sorted(Path("tests").glob("*.lua")):
        if test.stem in ("source", "package"):
            continue
        run(test)
        if test.stem == "fleet":
            run(test, b"relaunch")
            run(test, b"overflow")
            run(test, b"pending")
    if args.source_only:
        return
    if package:
        verify_package(package, manifest)
        return
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / manifest["filename"]
        subprocess.run(["cargo", "run", "--locked", "--manifest-path",
                        SERVICES / "backend/Cargo.toml", "--bin", "pack", "--",
                        ROOT, SERVICES / "server/config", output], check=True)
        verify_package(output, manifest)


if __name__ == "__main__":
    main()
