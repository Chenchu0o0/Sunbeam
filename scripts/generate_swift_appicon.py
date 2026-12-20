#!/usr/bin/env python3
"""生成白底纯黑极简高级风 Sunbeam AppIcon（含全套 iOS 多尺寸切图，确保侧载与原生完美生效）。"""

import json
import math
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

_IOS_ICON_SPECS = [
    ("20x20", "iphone", "2x", 40),
    ("20x20", "iphone", "3x", 60),
    ("29x29", "iphone", "2x", 58),
    ("29x29", "iphone", "3x", 87),
    ("40x40", "iphone", "2x", 80),
    ("40x40", "iphone", "3x", 120),
    ("60x60", "iphone", "2x", 120),
    ("60x60", "iphone", "3x", 180),
    ("20x20", "ipad", "1x", 20),
    ("20x20", "ipad", "2x", 40),
    ("29x29", "ipad", "1x", 29),
    ("29x29", "ipad", "2x", 58),
    ("40x40", "ipad", "1x", 40),
    ("40x40", "ipad", "2x", 80),
    ("76x76", "ipad", "1x", 76),
    ("76x76", "ipad", "2x", 152),
    ("83.5x83.5", "ipad", "2x", 167),
    ("1024x1024", "ios-marketing", "1x", 1024),
]


def _write_png_rgb(path: Path, width: int, height: int, rgb_rows: list[bytes]) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    raw = b"".join(b"\x00" + row for row in rgb_rows)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, level=9))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def _sd_oriented_capsule(
    px: float, py: float, ax: float, ay: float, bx: float, by: float, r: float
) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    h = max(0.0, min(1.0, (pax * bax + pay * bay) / max(1e-9, bax * bax + bay * bay)))
    return math.hypot(pax - bax * h, pay - bay * h) - r


def generate_minimal_sunbeam_icon(out_path: Path, size: int = 1024) -> None:
    """
    白底纯黑极简高级风 Sunbeam 图标（2x2 超采样抗锯齿）：
    纯白底 #FFFFFF + 三道利落的黄金比例圆角斜切黑光束（抽象 S / Sunbeam 光线节奏）。
    """
    sub = 2
    inv_sub = 1.0 / sub

    beams = [
        (0.36, 0.25, 0.72, 0.25, 0.058),
        (0.24, 0.50, 0.76, 0.50, 0.064),
        (0.28, 0.75, 0.64, 0.75, 0.058),
    ]
    angle = math.radians(-30.0)
    ca = math.cos(angle)
    sa = math.sin(angle)

    def rot(x: float, y: float) -> tuple[float, float]:
        dx, dy = x - 0.5, y - 0.5
        return 0.5 + dx * ca - dy * sa, 0.5 + dx * sa + dy * ca

    rot_beams = []
    for ax, ay, bx, by, r in beams:
        rax, ray = rot(ax, ay)
        rbx, rby = rot(bx, by)
        rot_beams.append((rax, ray, rbx, rby, r))

    ink = (15, 15, 17)
    bg = (255, 255, 255)

    rows: list[bytes] = []
    inv_size = 1.0 / size
    for y in range(size):
        row = bytearray(size * 3)
        for x in range(size):
            cov = 0
            for sy in range(sub):
                ny = (y + (sy + 0.5) * inv_sub) * inv_size
                for sx in range(sub):
                    nx = (x + (sx + 0.5) * inv_sub) * inv_size
                    hit = False
                    for ax, ay, bx, by, r in rot_beams:
                        if _sd_oriented_capsule(nx, ny, ax, ay, bx, by, r) <= 0.0:
                            hit = True
                            break
                    if hit:
                        cov += 1
            if cov == 0:
                row[x * 3 : x * 3 + 3] = bytes(bg)
            elif cov == 4:
                row[x * 3 : x * 3 + 3] = bytes(ink)
            else:
                t = cov / 4.0
                row[x * 3] = int(bg[0] * (1 - t) + ink[0] * t)
                row[x * 3 + 1] = int(bg[1] * (1 - t) + ink[1] * t)
                row[x * 3 + 2] = int(bg[2] * (1 - t) + ink[2] * t)
        rows.append(bytes(row))

    _write_png_rgb(out_path, size, size, rows)


def main() -> int:
    xcassets = ROOT / "ios_app" / "Assets.xcassets"
    appicon = xcassets / "AppIcon.appiconset"
    if appicon.exists():
        for old in appicon.glob("*.png"):
            old.unlink()
    appicon.mkdir(parents=True, exist_ok=True)

    (xcassets / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n",
        encoding="utf-8",
    )

    master = appicon / "Icon-App-1024x1024@1x.png"
    generate_minimal_sunbeam_icon(master, size=1024)

    sips_path = shutil.which("sips")
    images_meta = []
    size_cache: dict[int, Path] = {1024: master}

    for size_str, idiom, scale_str, px in _IOS_ICON_SPECS:
        filename = f"Icon-App-{size_str}@{scale_str}.png"
        target = appicon / filename
        if px != 1024:
            if sips_path:
                subprocess.run(
                    [sips_path, "-z", str(px), str(px), str(master), "--out", str(target)],
                    check=True,
                    stdout=subprocess.DEVNULL,
                )
            elif px in size_cache:
                if size_cache[px].resolve() != target.resolve():
                    shutil.copy2(size_cache[px], target)
            else:
                generate_minimal_sunbeam_icon(target, size=px)
                size_cache[px] = target
        images_meta.append(
            {
                "size": size_str,
                "idiom": idiom,
                "filename": filename,
                "scale": scale_str,
            }
        )

    contents = {
        "images": images_meta,
        "info": {"author": "xcode", "version": 1},
    }
    (appicon / "Contents.json").write_text(
        json.dumps(contents, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"[generate_swift_appicon] 已生成全套白底黑极简图标 ({len(images_meta)} 项): {appicon}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
