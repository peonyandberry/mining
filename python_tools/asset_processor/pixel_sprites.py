from __future__ import annotations
from pathlib import Path
import numpy as np
from PIL import Image

TILE_SIZE = 16


def _new_canvas(cols: int, rows: int = 1) -> np.ndarray:
    """Create a transparent RGBA uint8 array (height, width, 4)."""
    return np.zeros((rows * TILE_SIZE, cols * TILE_SIZE, 4), dtype=np.uint8)


def _paste_frame(sheet: np.ndarray, frame: np.ndarray, col: int, row: int = 0) -> None:
    """Paste a (16, 16, 4) RGBA frame into the sprite sheet at (col, row)."""
    y0 = row * TILE_SIZE
    y1 = y0 + TILE_SIZE
    x0 = col * TILE_SIZE
    x1 = x0 + TILE_SIZE
    sheet[y0:y1, x0:x1] = frame


def _paint_rect(
    buf: np.ndarray,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    rgba: tuple[int, int, int, int],
) -> None:
    """Paint a filled rectangle inclusive of bounds clamped to 16x16."""
    cx0 = max(0, x0)
    cy0 = max(0, y0)
    cx1 = min(TILE_SIZE, x1 + 1)
    cy1 = min(TILE_SIZE, y1 + 1)
    if cx0 < cx1 and cy0 < cy1:
        buf[cy0:cy1, cx0:cx1] = np.array(rgba, dtype=np.uint8)


def _make_player_frame(walk_offset: int, bob: int = 0) -> np.ndarray:
    """Generate a 16x16 miner character frame."""
    f = np.zeros((TILE_SIZE, TILE_SIZE, 4), dtype=np.uint8)

    outline = (24, 24, 32, 255)
    helmet = (235, 185, 45, 255)
    helmet_hi = (255, 224, 102, 255)
    skin = (240, 192, 152, 255)
    tunic = (52, 118, 196, 255)
    tunic_dark = (34, 78, 138, 255)
    boot = (78, 48, 30, 255)

    y_off = bob

    # Topi keselamatan (helmet)
    _paint_rect(f, 4, 1 + y_off, 11, 3 + y_off, helmet)
    _paint_rect(f, 5, 1 + y_off, 9, 2 + y_off, helmet_hi)
    _paint_rect(f, 3, 3 + y_off, 12, 3 + y_off, helmet)
    _paint_rect(f, 4, 0 + y_off, 11, 0 + y_off, outline)

    # Kepala & mata
    _paint_rect(f, 4, 4 + y_off, 11, 7 + y_off, skin)
    _paint_rect(f, 6, 5 + y_off, 6, 6 + y_off, outline)
    _paint_rect(f, 9, 5 + y_off, 9, 6 + y_off, outline)

    # Badan / baju kerja
    _paint_rect(f, 4, 8 + y_off, 11, 11 + y_off, tunic)
    _paint_rect(f, 4, 11 + y_off, 11, 11 + y_off, tunic_dark)

    # Kaki dengan animasi langkah
    left_y = 12 + y_off + (1 if walk_offset > 0 else (-1 if walk_offset < 0 else 0))
    right_y = 12 + y_off + (-1 if walk_offset > 0 else (1 if walk_offset < 0 else 0))
    _paint_rect(f, 5, left_y, 6, min(15, left_y + 2), boot)
    _paint_rect(f, 9, right_y, 10, min(15, right_y + 2), boot)

    return f


def _make_ore_frame(vein_rgba: tuple[int, int, int, int], vein_hi: tuple[int, int, int, int]) -> np.ndarray:
    """Generate a 16x16 rock cluster with mineral veins."""
    f = np.zeros((TILE_SIZE, TILE_SIZE, 4), dtype=np.uint8)

    rock_dark = (68, 72, 84, 255)
    rock_mid = (106, 112, 128, 255)
    rock_light = (146, 152, 168, 255)

    # Siluet batu
    _paint_rect(f, 3, 5, 12, 13, rock_mid)
    _paint_rect(f, 5, 3, 10, 4, rock_light)
    _paint_rect(f, 2, 7, 13, 12, rock_mid)
    _paint_rect(f, 4, 11, 12, 13, rock_dark)

    # Urat bijih (veins) + highlight
    vein_coords = [(4, 6), (5, 6), (5, 7), (9, 5), (10, 6), (8, 9), (9, 9), (6, 10)]
    for vx, vy in vein_coords:
        _paint_rect(f, vx, vy, vx, vy, vein_rgba)

    for hx, hy in [(5, 6), (9, 5), (8, 9)]:
        _paint_rect(f, hx, hy, hx, hy, vein_hi)

    return f


def _make_furnace_frame(lit_level: int) -> np.ndarray:
    """Generate a 16x16 smelting furnace frame (0=idle, 1=low flame, 2=bright flame)."""
    f = np.zeros((TILE_SIZE, TILE_SIZE, 4), dtype=np.uint8)

    brick_dark = (88, 44, 38, 255)
    brick_mid = (132, 66, 52, 255)
    brick_top = (164, 92, 68, 255)
    chimney = (72, 76, 86, 255)

    # Cerobong atas & badan relau
    _paint_rect(f, 10, 1, 12, 4, chimney)
    _paint_rect(f, 2, 4, 13, 14, brick_mid)
    _paint_rect(f, 2, 4, 13, 5, brick_top)
    _paint_rect(f, 2, 13, 13, 14, brick_dark)

    # Mulut relau / ruang api
    _paint_rect(f, 5, 8, 10, 13, (28, 22, 24, 255))

    if lit_level == 1:
        _paint_rect(f, 6, 10, 9, 12, (235, 110, 35, 255))
        _paint_rect(f, 7, 11, 8, 12, (255, 195, 65, 255))
    elif lit_level >= 2:
        _paint_rect(f, 6, 9, 9, 12, (245, 120, 30, 255))
        _paint_rect(f, 6, 10, 9, 12, (255, 210, 75, 255))
        _paint_rect(f, 7, 9, 8, 10, (255, 245, 160, 255))

    return f


def generate_all_sprites(output_dir: Path) -> dict[str, Path]:
    """Generate and save all 2D pixel art sprite sheets into output_dir."""
    output_dir.mkdir(parents=True, exist_ok=True)

    # 1. Player sprite sheet (4 frames: idle, walk_a, idle_2, walk_b)
    player_sheet = _new_canvas(cols=4, rows=1)
    _paste_frame(player_sheet, _make_player_frame(0, bob=0), col=0)
    _paste_frame(player_sheet, _make_player_frame(1, bob=0), col=1)
    _paste_frame(player_sheet, _make_player_frame(0, bob=1), col=2)
    _paste_frame(player_sheet, _make_player_frame(-1, bob=0), col=3)
    player_path = output_dir / "player_sheet.png"
    Image.fromarray(player_sheet, mode="RGBA").save(player_path)

    # 2. Ore nodes sprite sheet (4 columns: coal, copper, iron, gold)
    ore_sheet = _new_canvas(cols=4, rows=1)
    ore_palettes = [
        ((34, 36, 42, 255), (82, 86, 98, 255)),      # coal
        ((214, 118, 56, 255), (250, 168, 104, 255)), # copper
        ((186, 198, 216, 255), (235, 244, 255, 255)),# iron
        ((238, 188, 36, 255), (255, 238, 125, 255)), # gold
    ]
    for idx, (vein_col, hi_col) in enumerate(ore_palettes):
        _paste_frame(ore_sheet, _make_ore_frame(vein_col, hi_col), col=idx)
    ore_path = output_dir / "ore_nodes_sheet.png"
    Image.fromarray(ore_sheet, mode="RGBA").save(ore_path)

    # 3. Furnace sprite sheet (3 columns: idle, flame_low, flame_high)
    furnace_sheet = _new_canvas(cols=3, rows=1)
    for level in range(3):
        _paste_frame(furnace_sheet, _make_furnace_frame(level), col=level)
    furnace_path = output_dir / "furnace_sheet.png"
    Image.fromarray(furnace_sheet, mode="RGBA").save(furnace_path)

    return {
        "player_sheet": player_path,
        "ore_nodes_sheet": ore_path,
        "furnace_sheet": furnace_path,
    }


if __name__ == "__main__":
    default_out = Path(__file__).resolve().parents[2] / "godot_project" / "assets" / "sprites"
    created = generate_all_sprites(default_out)
    for name, path in created.items():
        print(f"[SPRITE] {name} -> {path}")
