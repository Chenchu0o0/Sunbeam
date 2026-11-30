#!/usr/bin/env python3
"""为自动生成的 iOS 工程注入权限描述、显示名称与最低系统版本。"""

from pathlib import Path
import plistlib
import re
import sys

MIN_IOS_VERSION = "15.0"


def _parse_version(ver: str) -> tuple[int, ...]:
    parts = []
    for item in ver.strip().split("."):
        try:
            parts.append(int(item))
        except ValueError:
            parts.append(0)
    return tuple(parts)


def configure_info_plist(plist_path: Path) -> None:
    if not plist_path.exists():
        raise FileNotFoundError(f"未找到 Info.plist: {plist_path}")

    with plist_path.open("rb") as f:
        data = plistlib.load(f)

    data["CFBundleDisplayName"] = "Dsh Sunlit"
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
    print("[configure_ios] 全部配置完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
