#!/usr/bin/env python3
"""Build the native loader's JSON and Godot 4.5 PCK."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import tempfile
import zipfile

from build_art_resources import build as build_art


ROOT = Path(__file__).resolve().parents[1]
MOD = "BowlbugAnthony"
MAGIC = b"GDPC"
ALIGNMENT = 32
PACK_HEADER = struct.Struct("<4s5I2Q64x")
PACK_FILE = struct.Struct("<QQ16sI")
U32 = struct.Struct("<I")


def digest(data):
    return hashlib.md5(data, usedforsecurity=False).digest()


def align(stream, boundary=ALIGNMENT):
    stream.write(bytes(-stream.tell() % boundary))


def write_pack(source_root, pack_path):
    files = sorted(
        (p.relative_to(source_root).as_posix(), p)
        for p in source_root.rglob("*")
        if p.is_file() and "__pycache__" not in p.parts
    )
    if not files:
        raise ValueError(f"No resources to pack: {source_root}")

    with pack_path.open("wb") as stream:
        stream.write(bytes(PACK_HEADER.size))
        align(stream)
        file_base = stream.tell()
        entries = []
        for resource_path, local_path in files:
            data = local_path.read_bytes()
            entries.append((resource_path, stream.tell() - file_base, len(data), digest(data)))
            stream.write(data)
            align(stream)

        directory_offset = stream.tell()
        stream.write(U32.pack(len(entries)))
        for path, offset, size, checksum in entries:
            name = path.encode("utf-8")
            padded = name + bytes(-len(name) % 4)
            stream.write(U32.pack(len(padded)))
            stream.write(padded)
            stream.write(PACK_FILE.pack(offset, size, checksum, 0))

        stream.seek(0)
        stream.write(PACK_HEADER.pack(MAGIC, 3, 4, 5, 1, 2, file_base, directory_offset))

    return verify_pack(pack_path, dict(files))


def verify_pack(pack_path, sources):
    """Read back every resource and confirm it matches the build input."""
    with pack_path.open("rb") as stream:
        magic, pack, major, minor, _, flags, base, directory = PACK_HEADER.unpack(
            stream.read(PACK_HEADER.size)
        )
        if (magic, pack, major, minor, flags) != (MAGIC, 3, 4, 5, 2):
            raise ValueError("Invalid Godot 4.5 PCK header")
        stream.seek(directory)
        count, = U32.unpack(stream.read(U32.size))
        if count != len(sources):
            raise ValueError("PCK resource count differs from source tree")

        remaining = set(sources)
        for _ in range(count):
            name_size, = U32.unpack(stream.read(U32.size))
            name = stream.read(name_size).rstrip(b"\0").decode("utf-8")
            offset, size, checksum, file_flags = PACK_FILE.unpack(stream.read(PACK_FILE.size))
            entry_end = stream.tell()
            if file_flags or name not in remaining or base + offset + size > directory:
                raise ValueError(f"Invalid PCK entry for res://{name}")
            stream.seek(base + offset)
            data = stream.read(size)
            if digest(data) != checksum or data != sources[name].read_bytes():
                raise ValueError(f"PCK resource differs from source: res://{name}")
            remaining.remove(name)
            stream.seek(entry_end)
    return count


def find_game_pack(game):
    candidates = (game,) if game else (
        Path("/mnt/d/SteamLibrary/steamapps/common/Slay the Spire 2"),
        Path("D:/SteamLibrary/steamapps/common/Slay the Spire 2"),
        Path("C:/Program Files (x86)/Steam/steamapps/common/Slay the Spire 2"),
        Path.home() / ".local/share/Steam/steamapps/common/Slay the Spire 2",
    )
    for candidate in candidates:
        pack = candidate / "SlayTheSpire2.pck" if candidate.is_dir() else candidate
        if pack.is_file():
            return pack
    raise ValueError("Game PCK not found. Pass --game with the game installation directory or its PCK.")


def build(args):
    manifest_path = ROOT / f"{MOD}.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("id") != MOD or manifest.get("has_pck") is not True or manifest.get("has_dll") is not False:
        raise ValueError("Manifest must identify BowlbugAnthony and declare a resource-only mod")
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=f".{MOD}-", dir=output) as temporary:
        staged = Path(temporary) / MOD
        staged.mkdir()
        resources = Path(temporary) / "resources"
        resources.mkdir()
        # Package only authored inputs and regenerated outputs. In particular,
        # never copy old generated atlases from a previous local build.
        shutil.copytree(ROOT / "resources" / MOD, resources / MOD,
                        ignore=shutil.ignore_patterns("art", "__pycache__"))
        build_art(find_game_pack(args.game), ROOT / "art/bowlbug_anthony.png", resources)
        required = (
            f"{MOD}/ash_effect.gd",
            f"{MOD}/cargo_overlay.gd",
            f"{MOD}/art/anthony_angry.ctex",
            f"{MOD}/localization/zhs/monsters.json",
            "scenes/creature_visuals/bowlbug_rock.tscn",
        )
        for path in required:
            if not (resources / path).is_file():
                raise ValueError(f"Required resource missing: res://{path}")
        files = write_pack(resources, staged / f"{MOD}.pck")
        shutil.copyfile(manifest_path, staged / manifest_path.name)

        zip_path = Path(temporary) / f"{MOD}.zip"
        with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(staged.iterdir()):
                archive.write(path, f"{MOD}/{path.name}")

        final = output / MOD
        final.mkdir(exist_ok=True)
        for path in sorted(staged.iterdir()):
            os.replace(path, final / path.name)
        os.replace(zip_path, output / zip_path.name)

    print(f"Verified {files} Godot resources and built {final}")
    print(f"ZIP: {output / f'{MOD}.zip'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, default=os.getenv("STS2_GAME_DIR"),
                        help="Game installation directory or its PCK")
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    try:
        build(args)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Build failed: {error}\n")


if __name__ == "__main__":
    main()
