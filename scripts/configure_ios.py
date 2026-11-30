#!/usr/bin/env python3
"""为自动生成的 iOS 工程注入权限描述、显示名称、最低系统版本与黑色小鲸鱼图标。"""

import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import zlib

MIN_IOS_VERSION = "15.0"

# 与 Flutter 端 DshBrandMark 一致的三次贝塞尔轮廓点（归一化到 0..1）
_WHALE_CUBICS = [
    ((0.14, 0.54), (0.12, 0.30), (0.34, 0.20), (0.56, 0.24)),
    ((0.56, 0.24), (0.72, 0.27), (0.80, 0.42), (0.82, 0.52)),
    ((0.82, 0.52), (0.87, 0.46), (0.94, 0.38), (0.94, 0.30)),
    ((0.94, 0.30), (0.90, 0.34), (0.85, 0.36), (0.82, 0.34)),
    ((0.82, 0.34), (0.85, 0.25), (0.90, 0.20), (0.96, 0.20)),
    ((0.96, 0.20), (0.95, 0.36), (0.90, 0.54), (0.80, 0.64)),
    ((0.80, 0.64), (0.68, 0.78), (0.40, 0.82), (0.22, 0.72)),
    ((0.22, 0.72), (0.15, 0.68), (0.14, 0.60), (0.14, 0.54)),
]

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


def _parse_version(ver: str) -> tuple[int, ...]:
    parts = []
    for item in ver.strip().split("."):
        try:
            parts.append(int(item))
        except ValueError:
            parts.append(0)
    return tuple(parts)


def _sample_whale_polygon(scale: float, offset_x: float, offset_y: float) -> list[tuple[float, float]]:
    pts: list[tuple[float, float]] = []
    steps = 24
    for p0, p1, p2, p3 in _WHALE_CUBICS:
        for i in range(steps):
            t = i / steps
            u = 1.0 - t
            x = (
                (u**3) * p0[0]
                + 3 * (u**2) * t * p1[0]
                + 3 * u * (t**2) * p2[0]
                + (t**3) * p3[0]
            )
            y = (
                (u**3) * p0[1]
                + 3 * (u**2) * t * p1[1]
                + 3 * u * (t**2) * p2[1]
                + (t**3) * p3[1]
            )
            pts.append((offset_x + x * scale, offset_y + y * scale))
    return pts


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


def _generate_black_whale_icon_1024(out_path: Path) -> None:
    """在 1024x1024 纯白底上以 2x2 超采样绘制居中的黑色小鲸鱼图标。"""
    size = 1024
    sub = 2
    grid = size * sub

    # 将 0..1 的鲸鱼图形居中并占满约 68% 视觉区域
    icon_span = grid * 0.68
    offset = (grid - icon_span) * 0.5
    poly = _sample_whale_polygon(icon_span, offset, offset)
    n = len(poly)

    eye_cx = offset + 0.30 * icon_span
    eye_cy = offset + 0.48 * icon_span
    eye_r2 = (0.055 * icon_span) ** 2

    min_y = max(0, int(min(p[1] for p in poly)) - 2)
    max_y = min(grid - 1, int(max(p[1] for p in poly)) + 2)

    # 预计算每一条超采样扫描线的多边形内部掩码（1 字节/像素，0=白, 1=黑）
    mask = bytearray(grid * grid)
    for y in range(min_y, max_y + 1):
        sy = y + 0.5
        xs: list[float] = []
        j = n - 1
        for i in range(n):
            xi, yi = poly[i]
            xj, yj = poly[j]
            if (yi > sy) != (yj > sy):
                x_int = (xj - xi) * (sy - yi) / (yj - yi) + xi
                xs.append(x_int)
            j = i
        if not xs:
            continue
        xs.sort()
        row_base = y * grid
        for k in range(0, len(xs) - 1, 2):
            x0 = max(0, int(xs[k] + 0.5))
            x1 = min(grid, int(xs[k + 1] + 0.5))
            for x in range(x0, x1):
                dx = (x + 0.5) - eye_cx
                dy = sy - eye_cy
                if dx * dx + dy * dy > eye_r2:
                    mask[row_base + x] = 1

    # 下采样为 1024x1024 RGB（#FFFFFF 背景 + #181A1F 鲸鱼主体）
    bg_r, bg_g, bg_b = 255, 255, 255
    fg_r, fg_g, fg_b = 24, 26, 31

    rows: list[bytes] = []
    for y in range(size):
        r0 = (y * 2) * grid
        r1 = (y * 2 + 1) * grid
        row = bytearray(size * 3)
        for x in range(size):
            x2 = x * 2
            cov = mask[r0 + x2] + mask[r0 + x2 + 1] + mask[r1 + x2] + mask[r1 + x2 + 1]
            if cov == 0:
                row[x * 3 : x * 3 + 3] = bytes((bg_r, bg_g, bg_b))
            elif cov == 4:
                row[x * 3 : x * 3 + 3] = bytes((fg_r, fg_g, fg_b))
            else:
                inv = 4 - cov
                row[x * 3] = (fg_r * cov + bg_r * inv) // 4
                row[x * 3 + 1] = (fg_g * cov + bg_g * inv) // 4
                row[x * 3 + 2] = (fg_b * cov + bg_b * inv) // 4
        rows.append(bytes(row))

    _write_png_rgb(out_path, size, size, rows)


def configure_app_icon(ios_dir: Path) -> None:
    appicon_dir = ios_dir / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    if not appicon_dir.parent.exists():
        print("[configure_ios] 未找到 Assets.xcassets，跳过图标生成")
        return

    appicon_dir.mkdir(parents=True, exist_ok=True)
    master = appicon_dir / "Icon-App-1024x1024@1x.png"
    _generate_black_whale_icon_1024(master)

    sips_path = shutil.which("sips")
    images_meta = []
    generated_cache: dict[int, str] = {1024: master.name}

    for size_str, idiom, scale_str, px in _IOS_ICON_SPECS:
        filename = f"Icon-App-{size_str}@{scale_str}.png"
        target = appicon_dir / filename
        if px != 1024:
            if sips_path:
                subprocess.run(
                    [sips_path, "-z", str(px), str(px), str(master), "--out", str(target)],
                    check=True,
                    stdout=subprocess.DEVNULL,
                )
            elif px in generated_cache:
                shutil.copy2(appicon_dir / generated_cache[px], target)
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
        "info": {"version": 1, "author": "xcode"},
    }
    (appicon_dir / "Contents.json").write_text(
        json.dumps(contents, indent=2) + os.linesep,
        encoding="utf-8",
    )
    print(f"[configure_ios] 已生成白底黑色小鲸鱼 AppIcon: {appicon_dir}")


def configure_info_plist(plist_path: Path) -> None:
    if not plist_path.exists():
        raise FileNotFoundError(f"未找到 Info.plist: {plist_path}")

    with plist_path.open("rb") as f:
        data = plistlib.load(f)

    data["CFBundleDisplayName"] = "Dsh Sunlit"
    data["CADisableMinimumFrameDurationOnPhone"] = True
    data["NSCameraUsageDescription"] = (
        "用于扫描 Windows 桌面端 DSH Remote 插件显示的配对二维码"
    )
    data["NSLocalNetworkUsageDescription"] = (
        "用于发现并直连局域网内的桌面端 DSH 主机"
    )
    data["ITSAppUsesNonExemptEncryption"] = False

    with plist_path.open("wb") as f:
        plistlib.dump(data, f, sort_keys=False)

    print(f"[configure_ios] 已更新 Info.plist: {plist_path}")


def configure_pbxproj(pbxproj_path: Path) -> None:
    if not pbxproj_path.exists():
        raise FileNotFoundError(f"未找到 project.pbxproj: {pbxproj_path}")

    content = pbxproj_path.read_text(encoding="utf-8")
    pattern = re.compile(r"(IPHONEOS_DEPLOYMENT_TARGET\s*=\s*)([0-9]+(?:\.[0-9]+)*)(\s*;)")
    min_tuple = _parse_version(MIN_IOS_VERSION)
    updated_count = 0

    def _replace(match: re.Match[str]) -> str:
        nonlocal updated_count
        current_ver = match.group(2)
        if _parse_version(current_ver) < min_tuple:
            updated_count += 1
            return f"{match.group(1)}{MIN_IOS_VERSION}{match.group(3)}"
        return match.group(0)

    new_content = pattern.sub(_replace, content)
    pbxproj_path.write_text(new_content, encoding="utf-8")
    print(
        f"[configure_ios] 已检查 project.pbxproj，提升 {updated_count} 处部署目标至 {MIN_IOS_VERSION}"
    )


def configure_podfile(podfile_path: Path) -> None:
    if not podfile_path.exists():
        print("[configure_ios] 未检测到 Podfile（可能使用 SPM），跳过 Podfile 修改")
        return

    content = podfile_path.read_text(encoding="utf-8")
    platform_pattern = re.compile(
        r"^\s*#?\s*platform\s+:ios,\s*['\"][0-9]+(?:\.[0-9]+)*['\"]",
        re.MULTILINE,
    )
    replacement = f"platform :ios, '{MIN_IOS_VERSION}'"
    if platform_pattern.search(content):
        new_content = platform_pattern.sub(replacement, content, count=1)
    else:
        new_content = f"{replacement}\n{content}"

    podfile_path.write_text(new_content, encoding="utf-8")
    print(f"[configure_ios] 已更新 Podfile 最低版本为 {MIN_IOS_VERSION}")


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    ios_dir = root / "ios"
    configure_info_plist(ios_dir / "Runner" / "Info.plist")
    configure_pbxproj(ios_dir / "Runner.xcodeproj" / "project.pbxproj")
    configure_podfile(ios_dir / "Podfile")
    configure_app_icon(ios_dir)
    print("[configure_ios] 全部配置完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
