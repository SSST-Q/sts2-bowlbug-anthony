#!/usr/bin/env python3
"""Cut the blanket out of the supplied artwork and register it to the rock slot."""
from argparse import ArgumentParser
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

ROOT = Path(__file__).resolve().parents[1]
CROP = (535, 325, 998, 745)

# Cubic paths in the original reference's pixels. The foreground path follows
# the actual artwork, while the hidden path restores the underside behind the bowl.
TOP = [
    ((569, 489), (569, 477), (570, 467), (577, 455)),
    ((577, 455), (584, 441), (597, 423), (601, 410)),
    ((601, 410), (606, 394), (618, 389), (632, 380)),
    ((632, 380), (639, 374), (646, 369), (654, 367)),
    ((654, 367), (674, 360), (706, 351), (723, 352)),
    ((723, 352), (739, 355), (763, 367), (772, 375)),
    ((772, 375), (787, 385), (795, 395), (806, 404)),
    ((806, 404), (831, 418), (850, 426), (874, 442)),
    ((874, 442), (889, 451), (903, 462), (917, 472)),
    ((917, 472), (928, 478), (930, 486), (937, 499)),
    ((937, 499), (946, 514), (948, 525), (956, 537)),
    ((956, 537), (966, 550), (975, 557), (975, 577)),
    ((975, 577), (978, 588), (974, 602), (971, 612)),
]
VISIBLE = TOP + [
    ((971, 612), (952, 637), (919, 646), (889, 661)),
    ((889, 661), (848, 678), (810, 677), (775, 676)),
    ((775, 676), (734, 675), (698, 670), (676, 662)),
    ((676, 662), (676, 633), (656, 571), (642, 528)),
    ((642, 528), (634, 516), (593, 500), (569, 489)),
]
FULL = TOP + [
    ((971, 612), (967, 646), (932, 679), (899, 695)),
    ((899, 695), (855, 716), (805, 722), (752, 718)),
    ((752, 718), (696, 716), (629, 697), (597, 670)),
    ((597, 670), (576, 652), (558, 619), (555, 584)),
    ((555, 584), (553, 553), (559, 517), (569, 489)),
]
SUPER = 4


def coverage(curves, size):
    mask = Image.new('L', tuple(s * SUPER for s in size))
    points = []
    t = np.linspace(0, 1, 81)[:, None]
    for p, a, b, q in np.array(curves):
        segment = (1-t)**3*p + 3*(1-t)**2*t*a + 3*(1-t)*t*t*b + t**3*q
        points.extend(map(tuple, (segment - CROP[:2]) * SUPER))
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return np.asarray(mask.resize(size, Image.Resampling.LANCZOS))


def restore_covered_fabric(source):
    rgb = np.asarray(source, dtype=np.float32)
    visible = coverage(VISIBLE, source.size)
    silhouette = coverage(FULL, source.size)
    # Start the continuation a few pixels inside the colored fabric so none of
    # the reference's dark background or red shell leaks onto a moving blanket.
    safe = distance_transform_edt(visible > 240) > 3.8
    distance, nearest = distance_transform_edt(~safe, return_indices=True)
    yy, xx = np.indices(distance.shape).astype(np.float32)
    dy = yy - nearest[0]
    dx = xx - nearest[1]
    amount = np.minimum(.35, 16.0 / np.maximum(distance, 1))
    # Continue the same color immediately at the seam, then pull the adjacent
    # blanket folds into the hidden portion rather than cloning the face.
    mx = (nearest[1] - dx * amount).astype(np.float32)
    my = (nearest[0] - dy * amount).astype(np.float32)
    reflected = cv2.remap(safe.astype(np.float32), mx, my, cv2.INTER_LINEAR)
    mx = np.where(reflected > .99, mx, nearest[1]).astype(np.float32)
    my = np.where(reflected > .99, my, nearest[0]).astype(np.float32)
    extended = cv2.remap(rgb, mx, my, cv2.INTER_LINEAR)
    soften = np.clip((distance - 5) / 43, 0, 1)[..., None]
    extended = extended * (1 - soften * .86) + cv2.GaussianBlur(extended, (0, 0), 4.2) * (soften * .86)
    shadow = np.clip((distance - 4) / 82, 0, 1) * .23
    fold = np.maximum(0, np.sin(xx*.038 + yy*.079 - 8))**4 * shadow * .22
    extended = extended * (1 - shadow[..., None]*np.array([.68,.91,1.07]) - fold[..., None])
    real = np.clip(distance_transform_edt(visible > 220) / 4.4, 0, 1)[..., None]
    art = rgb * real + extended * (1 - real)
    return Image.fromarray(np.dstack([np.clip(art, 0, 255).astype(np.uint8), silhouette]))


def register(clean):
    # Native idle-loop attachment corners (Spine 4.2) mapped to the
    # supplied image via a similarity fit on the red torso and leg hinges.
    corners = np.array([
        [356.4952621, 75.7875671],
        [684.2782745, 104.0595398],
        [331.9184570, 360.7296295],
    ])
    ref_fit = np.array([[1.1381090, -.03916803, 217.481662],
                        [.03916803, 1.1381090, 252.970522]])
    a, b, c = corners @ ref_fit[:, :2].T + ref_fit[:, 2]
    original_width, original_height = 360, 312
    local_to_ref = np.column_stack(((b-a)/original_width, (c-a)/original_height))
    rgb_shape = np.array(clean)[:, :, 3]
    y, x = np.where(rgb_shape > 0)
    pts = np.column_stack((x + CROP[0], y + CROP[1]))
    pts = (pts - a) @ np.linalg.inv(local_to_ref).T
    left, top = np.floor(pts.min(axis=0) - 3).astype(int)
    right, bottom = np.ceil(pts.max(axis=0) + 4).astype(int)
    if (right-left)*(bottom-top) > 220000:
        raise ValueError('Unexpected size from Spine registration')
    pos = a + local_to_ref @ (left, top) - CROP[:2]
    affine = np.column_stack((local_to_ref, pos)).ravel()
    art = clean.transform((right-left, bottom-top), Image.Transform.AFFINE,
                          affine, Image.Resampling.BICUBIC)
    return art, {'offset_x': int(left), 'offset_y': int(original_height-bottom),
                 'original_width': original_width, 'original_height': original_height}


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--reference', required=True, type=Path, help='Original 1278×1230 reference PNG')
    args = parser.parse_args()
    with Image.open(args.reference) as original:
        if original.size != (1278, 1230):
            parser.error('Reference dimensions must be 1278×1230 for the saved cutout paths')
        src = original.convert('RGB').crop(CROP)
    cargo, fit = register(restore_covered_fabric(src))
    cargo.save(ROOT / 'art/bowlbug_anthony.png', optimize=True)
    (ROOT / 'art/atlas_fit.json').write_text(json.dumps(fit, indent=2) + '\n')
    print(cargo.size, fit)


if __name__ == '__main__':
    main()
