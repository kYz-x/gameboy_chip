# Render a sky130 GDS as a PNG: blended layers, upper metals cast a shadow. Written by Claude.
# Needs: pip install klayout numpy pillow
#   python3 pnr/render_layout.py <run>/final/gds/gb_cpu.gds pnr/gb_cpu_layout.png
import os
import sys
import tempfile

import klayout.db as db
import klayout.lay as lay
import numpy as np
from PIL import Image, ImageFilter

WIDTH = 1600
BACKGROUND = "#0B0E1A"
SHADOW = 0.45              # darkness of the shadows, 0 to 1

# GDS layer, datatype, colour, opacity, shadow radius in pixels: bottom layer first
LAYERS = [
    (65, 20, "#1F3A4D", 0.80, 0),  # diffusion
    (66, 20, "#7A2E52", 0.80, 0),  # poly
    (67, 20, "#2B3A67", 0.75, 0),  # li1
    (68, 20, "#3C5AA6", 0.70, 0),  # met1
    (69, 20, "#C2557A", 0.80, 2),  # met2
    (70, 20, "#F08A5D", 0.85, 3),  # met3
    (71, 20, "#F9C76B", 0.90, 4),  # met4: signals and vertical power straps
    (72, 20, "#FFF1C9", 0.92, 8),  # met5: signals and horizontal power straps
]


def rgb(colour):
    return np.array([int(colour[i:i + 2], 16) for i in (1, 3, 5)]) / 255


def unit(image):
    return np.asarray(image, float)[..., None] / 255


gds, png = sys.argv[1:3]
view = lay.LayoutView()
view.load_layout(gds, True)
view.max_hier()
view.set_config("background-color", "#000000")
for option in ("grid-visible", "text-visible", "cell-box-visible"):
    view.set_config(option, "false")
cellview = view.active_cellview()
box = cellview.cell.bbox().to_dtype(cellview.layout().dbu)
height = round(WIDTH * box.height() / box.width())

canvas = np.ones((height, WIDTH, 3)) * rgb(BACKGROUND)
with tempfile.TemporaryDirectory() as tmp:
    mask_png = os.path.join(tmp, "mask.png")
    for layer, datatype, colour, opacity, radius in LAYERS:
        # Draw this layer alone, in white on black, and use it as a mask
        view.clear_layers()
        p = lay.LayerProperties()
        p.source = f"{layer}/{datatype}"
        p.fill_color = p.frame_color = 0xFFFFFF
        p.dither_pattern = 0       # solid
        p.width = 0
        view.insert_layer(view.end_layers(), p)
        view.save_image_with_options(mask_png, WIDTH, height, 0, 3, 0, box, False)
        mask = Image.open(mask_png).convert("L")

        if radius:
            shadow = unit(mask.filter(ImageFilter.GaussianBlur(radius)))
            canvas *= 1 - SHADOW * np.roll(shadow, (radius // 2, radius // 2), (0, 1))
        alpha = unit(mask) * opacity
        canvas = canvas * (1 - alpha) + rgb(colour) * alpha

image = Image.fromarray((canvas.clip(0, 1) * 255).astype("uint8"))
image.quantize(256, dither=Image.Dither.NONE).save(png, optimize=True)  # 256 colours: smaller file
print(f"{png}: {WIDTH} x {height} px, {box.width():.1f} x {box.height():.1f} um")
