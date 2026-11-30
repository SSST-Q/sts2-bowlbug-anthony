#!/usr/bin/env python3
"""Build the rock variant's visual resources from the local game and original mod art."""

from argparse import ArgumentParser
from hashlib import md5
import json
from pathlib import Path
import re
import struct


ROOT = Path(__file__).resolve().parents[1]
BOWLBUG = 'animations/monsters/bowlbug'
SCENE = 'scenes/creature_visuals/bowlbug_rock.tscn'
ART = 'BowlbugAnthony/art'
NEW_ATLAS = f'{ART}/bowlbug_anthony.spatlas'
NEW_SKELETON_DATA = f'{ART}/bowlbug_anthony_skel_data.tres'
NEW_TEXTURE = 'bowlbug_anthony.ctex'
PNG_SIGNATURE = b'\x89PNG\r\n\x1a\n'


def read_pck(pck, paths):
    remaining = set(paths)
    result = {}
    with pck.open('rb') as stream:
        magic, version, _, _, _, flags, file_base, index_offset = struct.unpack(
            '<4s5I2Q', stream.read(40)
        )
        if magic != b'GDPC' or version != 3 or flags & 1:
            raise ValueError('Expected a Godot PCK v3 with an unencrypted index')
        stream.seek(index_offset)
        count, = struct.unpack('<I', stream.read(4))
        for _ in range(count):
            name_size, = struct.unpack('<I', stream.read(4))
            name = stream.read(name_size).rstrip(b'\0').decode().removeprefix('res://')
            offset, size, checksum, entry_flags = struct.unpack('<QQ16sI', stream.read(36))
            if name not in remaining:
                continue
            if entry_flags:
                raise ValueError(f'Unsupported flags on {name}: {entry_flags}')
            next_entry = stream.tell()
            stream.seek(file_base + offset)
            data = stream.read(size)
            stream.seek(next_entry)
            if len(data) != size or md5(data).digest() != checksum:
                raise ValueError(f'PCK data failed its checksum: {name}')
            result[name] = data
            remaining.remove(name)
            if not remaining:
                return result
    raise ValueError('Missing PCK paths: ' + ', '.join(sorted(remaining)))


def png_to_ctex(png):
    if not png.startswith(PNG_SIGNATURE) or png[12:16] != b'IHDR':
        raise ValueError('Cargo texture must be a PNG')
    width, height = struct.unpack('>II', png[16:24])
    if not (0 < width < 65536 and 0 < height < 65536) or png[24:26] != b'\x08\x06':
        raise ValueError('Cargo texture must be an 8-bit RGBA PNG')

    # Godot 4.5 CompressedTexture2D: one lossless PNG image, no mipmaps.
    header = struct.pack('<4s8I', b'GST2', 1, width, height, 0, 0xFFFFFFFF, 0, 0, 0)
    payload = b'PNG ' + png  # Godot's packed PNG signature precedes the actual PNG.
    image = struct.pack('<IHHIII', 1, width, height, 0, 5, len(payload))  # PNG, RGBA8
    return width, height, header + image + payload


def replace_once(pattern, replacement, source):
    changed, count = re.subn(pattern, replacement, source, flags=re.MULTILINE)
    if count != 1:
        raise ValueError(f'Expected one match for {pattern!r}, found {count}')
    return changed


def make_atlas(original, width, height, fit):
    atlas = json.loads(original)
    source_path = atlas['source_path']
    if source_path != f'res://{BOWLBUG}/bowlbug.atlas':
        raise ValueError(f'Unexpected vanilla atlas source: {source_path}')

    region = r'^rock/items\nbounds:\d+,\d+,(\d+),(\d+)\nrotate:90\n'
    match = re.search(region, atlas['atlas_data'], re.MULTILINE)
    if not match:
        raise ValueError('Could not identify the original rock attachment region')
    old_width, old_height = map(int, match.groups())
    if fit['original_width'] * old_height != fit['original_height'] * old_width:
        raise ValueError(f'Logical cargo dimensions must match the original {old_width}:{old_height} proportions')
    ox, oy, ow, oh = (fit[k] for k in ('offset_x', 'offset_y', 'original_width', 'original_height'))

    # A second page keeps the original pixels for every other region. The cargo
    # stays in its original region attachment and uses the same logical bounds.
    unchanged = replace_once(region, '', atlas['atlas_data'])
    atlas['atlas_data'] = (
        unchanged.rstrip('\n') + '\n\n'
        f'{NEW_TEXTURE}\nsize:{width},{height}\nfilter:Linear,Linear\n'
        f'rock/items\nbounds:0,0,{width},{height}\n'
        f'offsets:{ox},{oy},{ow},{oh}\n'
    )
    atlas['source_path'] = f'res://{BOWLBUG}/bowlbug_anthony.atlas'
    return json.dumps(atlas, ensure_ascii=False, separators=(',', ':')).encode()


def make_skeleton_data(original):
    source = original.decode()
    source = replace_once(r'^(\[gd_resource [^\n]+) uid="[^"]+"\]$', r'\1]', source)
    return replace_once(
        rf'^(\[ext_resource type="SpineAtlasResource") uid="[^"]+" path="res://{BOWLBUG}/bowlbug\.atlas"',
        rf'\1 path="res://{NEW_ATLAS}"', source,
    ).encode()


def make_scene(original, with_ash):
    scene = replace_once(
        rf'^(\[ext_resource type="SpineSkeletonDataResource") uid="[^"]+" path="res://{BOWLBUG}/bowlbug_skel_data\.tres"',
        rf'\1 path="res://{NEW_SKELETON_DATA}"', original.decode(),
    )
    if with_ash:
        scene = replace_once(r'^(\[gd_scene load_steps=)(\d+)', lambda m: m[1] + str(int(m[2]) + 1), scene)
        scene = replace_once(
            r'^(\[ext_resource type="SpineSkeletonDataResource"[^\n]+)',
            '\\1\n[ext_resource type="Script" path="res://BowlbugAnthony/ash_effect.gd" id="3_anash"]',
            scene,
        )
        scene = scene.rstrip() + '\n\n[node name="AnthonyAsh" type="Node2D" parent="."]\nscript = ExtResource("3_anash")\n'
    return scene.encode()


def read_fit(path, width, height):
    fit = {'offset_x': 0, 'offset_y': 0, 'original_width': width, 'original_height': height}
    if not path.exists():
        return fit
    custom = json.loads(path.read_bytes())
    if not isinstance(custom, dict) or not set(custom) <= set(fit):
        raise ValueError('Fit keys must be offset_x, offset_y, original_width, original_height')
    fit.update(custom)
    if any(type(v) is not int for v in fit.values()) or min(fit['original_width'], fit['original_height']) < 1:
        raise ValueError('Fit values must be integers and logical dimensions must be positive')
    return fit


def build(game, art, output, fit_path=None, with_ash=True):
    pck = game / 'SlayTheSpire2.pck' if game.is_dir() else game
    atlas_import = f'{BOWLBUG}/bowlbug.atlas.import'
    skeleton_data = f'{BOWLBUG}/bowlbug_skel_data.tres'
    vanilla = read_pck(pck, (atlas_import, skeleton_data, SCENE))
    imported = re.search(r'^path="res://([^"]+)"$', vanilla[atlas_import].decode(), re.MULTILINE)
    if not imported:
        raise ValueError('Cannot find imported Spine atlas path')
    native_atlas_path = imported[1]
    native_atlas = read_pck(pck, (native_atlas_path,))[native_atlas_path]
    png = art.read_bytes()
    width, height, ctex = png_to_ctex(png)
    fit = read_fit(fit_path or art.with_name('atlas_fit.json'), width, height)

    generated = {
        NEW_ATLAS: make_atlas(native_atlas, width, height, fit),
        NEW_SKELETON_DATA: make_skeleton_data(vanilla[skeleton_data]),
        f'{BOWLBUG}/{NEW_TEXTURE}': ctex,
        f'{ART}/anthony_silhouette.png': png,
        f'{ART}/anthony_silhouette.json': (
            json.dumps(dict(fit, uv_x=0, uv_y=0, uv_width=1, uv_height=1), separators=(',', ':')) + '\n'
        ).encode(),
        SCENE: make_scene(vanilla[SCENE], with_ash),
    }
    for relative_path, data in generated.items():
        destination = output / relative_path
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path, required=True, help='Game installation directory or its PCK')
    parser.add_argument('--art', type=Path, default=ROOT / 'art/bowlbug_anthony.png')
    parser.add_argument('--fit', type=Path, help='Fit JSON (default: atlas_fit.json alongside the PNG, if present)')
    parser.add_argument('--output', type=Path, default=ROOT / 'resources')
    parser.add_argument('--without-ash', action='store_true', help='Generate the scene without its ash script for testing')
    args = parser.parse_args()
    build(args.game, args.art, args.output, args.fit, with_ash=not args.without_ash)


if __name__ == '__main__':
    main()
