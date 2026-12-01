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


def make_scene(original):
    # The vanilla skeleton, atlas and texture must remain intact for effect mods
    # that fingerprint them. Only add the two controllers to the original scene.
    scene = original.decode()
    expected = f'path="res://{BOWLBUG}/bowlbug_skel_data.tres"'
    if expected not in scene or '[node name="Visuals" type="SpineSprite" parent="."]' not in scene:
        raise ValueError('Unexpected Bowlbug Rock scene or Spine resource')
    scene = replace_once(r'^(\[gd_scene load_steps=)(\d+)', lambda m: m[1] + str(int(m[2]) + 2), scene)
    scene = replace_once(
        r'^(\[ext_resource type="SpineSkeletonDataResource"[^\n]+)',
        lambda m: m[1] + '\n'
        '[ext_resource type="Script" path="res://BowlbugAnthony/cargo_overlay.gd" id="3_anoverlay"]\n'
        '[ext_resource type="Script" path="res://BowlbugAnthony/ash_effect.gd" id="4_anash"]',
        scene,
    )
    return (scene.rstrip() + '\n\n'
            '[node name="AnthonyOverlay" type="Node2D" parent="."]\n'
            'script = ExtResource("3_anoverlay")\n\n'
            '[node name="AnthonyAsh" type="Node2D" parent="."]\n'
            'script = ExtResource("4_anash")\n').encode()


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


def build(game, art, output, fit_path=None, angry_art=None):
    pck = game / 'SlayTheSpire2.pck' if game.is_dir() else game
    vanilla_scene = read_pck(pck, (SCENE,))[SCENE]
    png = art.read_bytes()
    angry_png = (angry_art or art.with_name('bowlbug_anthony_angry.png')).read_bytes()
    width, height, ctex = png_to_ctex(png)
    angry_width, angry_height, angry_ctex = png_to_ctex(angry_png)
    if (angry_width, angry_height) != (width, height):
        raise ValueError('Both cargo textures must share the same size and fit')
    fit = read_fit(fit_path or art.with_name('atlas_fit.json'), width, height)
    if fit['original_width'] * 104 != fit['original_height'] * 120:
        raise ValueError('Logical cargo bounds must match the original 120:104 proportions')
    generated = {
        f'{ART}/anthony_normal.ctex': ctex,
        f'{ART}/anthony_angry.ctex': angry_ctex,
        f'{ART}/anthony_silhouette.json': (
            json.dumps(fit, separators=(',', ':')) + '\n'
        ).encode(),
        SCENE: make_scene(vanilla_scene),
    }
    for expression in ('normal', 'angry'):
        mask_width, mask_height, mask_ctex = png_to_ctex(
            (art.parent / f'head_mask_{expression}.png').read_bytes()
        )
        if (mask_width, mask_height) != (width, height):
            raise ValueError('Head masks must use the cargo texture dimensions')
        generated[f'{ART}/head_mask_{expression}.ctex'] = mask_ctex
    for relative_path, data in generated.items():
        destination = output / relative_path
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path, required=True, help='Game installation directory or its PCK')
    parser.add_argument('--art', type=Path, default=ROOT / 'art/bowlbug_anthony.png')
    parser.add_argument('--angry-art', type=Path, help='Alternate PNG with the same cargo fit')
    parser.add_argument('--fit', type=Path, help='Fit JSON (default: atlas_fit.json alongside the PNG, if present)')
    parser.add_argument('--output', type=Path, default=ROOT / 'resources')
    args = parser.parse_args()
    build(args.game, args.art, args.output, args.fit, args.angry_art)


if __name__ == '__main__':
    main()
