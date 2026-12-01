#!/usr/bin/env python3
"""Remove the near-black background and fit the supplied complete angry sprite."""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import binary_fill_holes, distance_transform_edt, label

ROOT = Path(__file__).resolve().parents[1]


def subject_from_black(source):
    rgb = np.asarray(source.convert('RGB'), dtype=np.uint8)
    if min(rgb.shape[:2]) < 300:
        raise ValueError('Use the full-size angry cargo reference')
    labels, _ = label(rgb.max(axis=2) > 27)
    populations = np.bincount(labels.ravel())
    populations[0] = 0
    if populations.max() == 0:
        raise ValueError('No subject on the reference background')
    mask = binary_fill_holes(labels == populations.argmax())
    # Recover antialiased edges against black using the color of nearby interior
    # pixels. Keep enclosed dark details opaque.
    interior = distance_transform_edt(mask) > 2
    _, neighbor = distance_transform_edt(~interior, return_indices=True)
    nearest = rgb[neighbor[0], neighbor[1]]
    projected = rgb.max(axis=2) / np.maximum(nearest.max(axis=2), 1)
    exterior_distance = distance_transform_edt(~mask)
    alpha = np.where(interior, 1, np.where(exterior_distance <= 2, np.clip(projected, 0, 1), 0))
    alpha = np.where(alpha > .035, alpha, 0)
    edge = (~interior) & (alpha > 0)
    rgba = np.dstack((np.where(edge[:, :, None], nearest, rgb),
                      np.rint(alpha * 255).astype(np.uint8)))
    subject = Image.fromarray(rgba)
    cropped = subject.crop(subject.getbbox())
    return cropped


def make_angry(source, cargo):
    subject = subject_from_black(source)
    footprint = cargo.getchannel('A').point(lambda x: 255 if x > 127 else 0).getbbox()
    if footprint is None:
        raise ValueError('The original cargo is empty')
    left, top, right, bottom = footprint
    fitted = subject.resize((right - left, bottom - top), Image.Resampling.LANCZOS)
    out = Image.new('RGBA', cargo.size)
    out.paste(fitted, (left, top))
    return out


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--reference', required=True, type=Path)
    args = parser.parse_args()
    with Image.open(args.reference) as source, Image.open(ROOT / 'art/bowlbug_anthony.png') as cargo:
        make_angry(source, cargo).save(ROOT / 'art/bowlbug_anthony_angry.png', optimize=True)


if __name__ == '__main__':
    main()
