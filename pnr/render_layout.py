# Render a sky130 GDS as a PNG with one flat colour per layer. Written by Claude.
# Inside the LibreLane nix-shell:
#   python3 pnr/render_layout.py <run>/final/gds/gb_cpu.gds pnr/gb_cpu_layout.png
import sys
import klayout.db as db
import klayout.lay as lay

# (GDS layer, datatype), colour: bottom layer first, so upper metals are drawn on top
LAYERS = [
    ((64, 20), 0x1D2433),  # nwell
    ((65, 20), 0x2F5D50),  # diffusion
    ((66, 20), 0x8C3B4A),  # poly
    ((67, 20), 0x6C7A96),  # li1
    ((68, 20), 0x3D7DD8),  # met1
    ((69, 20), 0xE0A03C),  # met2
    ((70, 20), 0x4DBE9A),  # met3
    ((71, 20), 0xC9CEDA),  # met4: signals and vertical power straps
    ((72, 20), 0xF2E6C8),  # met5: signals and horizontal power straps
]
WIDTH = 2000

gds, png = sys.argv[1:3]
view = lay.LayoutView()
view.load_layout(gds, True)
view.max_hier()
view.clear_layers()
for (layer, datatype), colour in LAYERS:
    p = lay.LayerProperties()
    p.source = f"{layer}/{datatype}"
    p.fill_color = p.frame_color = colour
    p.dither_pattern = 0       # solid
    p.width = 0
    view.insert_layer(view.end_layers(), p)

view.set_config("background-color", "#0D1117")
view.set_config("grid-visible", "false")
view.set_config("text-visible", "false")
view.set_config("cell-box-visible", "false")
box = view.active_cellview().cell.bbox().to_dtype(view.active_cellview().layout().dbu)
print(f"{gds}: {box.width():.1f} x {box.height():.1f} um")
view.save_image_with_options(png, WIDTH, round(WIDTH * box.height() / box.width()), 0, 3, 0, box, False)
