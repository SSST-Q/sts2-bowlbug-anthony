#!/usr/bin/env python3
"""Trace the exposed head, with separate masks for the two expressions."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SIZE = (419, 358)
# Softly overlap the hood opening by a few pixels to cover fine hair at its edge.
CONTOURS = {
    'normal': [(76,108),(78,77),(86,59),(101,43),(115,30),(137,17),(151,16),
               (168,20),(190,27),(207,38),(221,48),(232,61),(243,80),(251,99),
               (254,118),(254,132),(260,143),(250,154),(234,168),(225,174),
               (188,171),(167,168),(140,165),(113,159),(102,151),(89,136)],
    'angry': [(73,94),(76,77),(89,60),(104,45),(124,31),(140,18),(151,18),
              (167,26),(182,33),(206,39),(220,48),(230,64),(239,77),(246,102),
              (246,121),(243,137),(238,146),(244,153),(234,161),(214,170),
              (196,172),(172,170),(148,168),(120,162),(102,153),(86,135),(77,118)],
}


def main():
    for name, outline in CONTOURS.items():
        mask = Image.new('L', tuple(x * 4 for x in SIZE))
        ImageDraw.Draw(mask).polygon([(x * 4, y * 4) for x, y in outline], fill=255)
        mask = mask.filter(ImageFilter.GaussianBlur(5)).resize(SIZE, Image.Resampling.LANCZOS)
        Image.merge('RGBA', (mask, mask, mask, Image.new('L', SIZE, 255))).save(
            ROOT / f'art/head_mask_{name}.png', optimize=True)


if __name__ == '__main__':
    main()
