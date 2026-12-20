#!/usr/bin/env python3
"""为自动生成的 Sunbeam iOS 工程注入权限描述、显示名称、最低系统版本与几何晴束图标。"""

import json
import math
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


def _lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def _generate_sunbeam_icon_1024(out_path: Path) -> None:
    """生成 1024x1024 白底纯黑「几何晴束（Sunbeam）」图标（图标 A，2x2 超采样抗锯齿）。"""
    size = 1024
    sub = 2
    grid = size * sub

    ink = (13, 13, 15)  # #0D0D0F 纯黑主体
    white = (255, 255, 255)
    beam_end_gray = (136, 136, 142)

    origin_x = grid * 0.24
    origin_y = grid * 0.24
    origin_r = grid * 0.080

    # 右下圆角窗口框（SDF 空心描边）
    box_cx = grid * 0.595
    box_cy = grid * 0.585
    box_hw = grid * 0.205
    box_hh = grid * 0.175
    box_rad = grid * 0.075
    stroke_half = grid * 0.033

    # 光束三角形顶点（从左上原点切入右下窗口内部）
    beam_len = grid * 0.55

    # 为提升生成速度：直接对 1024x1024 采样 2x2 子像素并写出 RGB
    rows: list[bytes] = []
    inv_2 = 1.0 / sub
    for y in range(size):
        row = bytearray(size * 3)
        for x in range(size):
            acc_r = 0.0
            acc_g = 0.0
            acc_b = 0.0
            for sy in range(sub):
                py = (y + (sy + 0.5) * inv_2) * sub
                for sx in range(sub):
                    px = (x + (sx + 0.5) * inv_2) * sub
                    r, g, b = white

                    # 1. 圆角窗口线框
                    dx_b = abs(px - box_cx) - (box_hw - box_rad)
                    dy_b = abs(py - box_cy) - (box_hh - box_rad)
                    qx = max(dx_b, 0.0)
                    qy = max(dy_b, 0.0)
                    sdf_box = math.hypot(qx, qy) + min(max(dx_b, dy_b), 0.0) - box_rad
                    if abs(sdf_box) <= stroke_half:
                        r, g, b = ink

                    # 2. 聚焦几何光束（纯黑 -> 高级冷灰线性渐变）
                    vx = px - origin_x
                    vy = py - origin_y
                    proj = (vx + vy) * 0.70710678
                    perp = abs(vx - vy) * 0.70710678
                    if 0.0 <= proj <= beam_len:
                        u = proj / beam_len
                        half_w = _lerp(grid * 0.020, grid * 0.145, u)
                        if perp <= half_w:
                            t = min(1.0, max(0.0, u * 0.92))
                            r = _lerp(ink[0], beam_end_gray[0], t)
                            g = _lerp(ink[1], beam_end_gray[1], t)
                            b = _lerp(ink[2], beam_end_gray[2], t)

                    # 3. 左上信标纯黑圆点
                    if math.hypot(vx, vy) <= origin_r:
                        r, g, b = ink

                    acc_r += r
                    acc_g += g
                    acc_b += b

            row[x * 3] = max(0, min(255, int(acc_r * 0.25 + 0.5)))
            row[x * 3 + 1] = max(0, min(255, int(acc_g * 0.25 + 0.5)))
            row[x * 3 + 2] = max(0, min(255, int(acc_b * 0.25 + 0.5)))
        rows.append(bytes(row))

    _write_png_rgb(out_path, size, size, rows)


def configure_app_icon(ios_dir: Path) -> None:
    appicon_dir = ios_dir / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    if not appicon_dir.parent.exists():
        print("[configure_ios] 未找到 Assets.xcassets，跳过图标生成")
        return

    appicon_dir.mkdir(parents=True, exist_ok=True)
    master = appicon_dir / "Icon-App-1024x1024@1x.png"
    _generate_sunbeam_icon_1024(master)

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
    print(f"[configure_ios] 已生成 Sunbeam AppIcon: {appicon_dir}")


def configure_info_plist(plist_path: Path) -> None:
    if not plist_path.exists():
        raise FileNotFoundError(f"未找到 Info.plist: {plist_path}")

    with plist_path.open("rb") as f:
        data = plistlib.load(f)

    data["CFBundleDisplayName"] = "Sunbeam"
    data["CADisableMinimumFrameDurationOnPhone"] = True
    data["NSCameraUsageDescription"] = "用于扫描 Windows 桌面伴侣显示的配对二维码"
    data["NSLocalNetworkUsageDescription"] = "用于自动发现并直连局域网内的 Sunbeam 桌面伴侣"
    data["NSBonjourServices"] = ["_sunbeam._tcp"]
    data["NSMicrophoneUsageDescription"] = "用于长按语音输入（Hold-to-Speak）将指令转为可编辑草稿"
    data["NSSpeechRecognitionUsageDescription"] = "用于调用系统原生语音识别将语音实时转写为文本草稿"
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
