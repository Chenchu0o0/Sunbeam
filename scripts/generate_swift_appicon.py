#!/usr/bin/env python3
"""为原生 SwiftUI 工程生成白底纯黑「几何晴束（图标 A）」Assets.xcassets/AppIcon.appiconset。"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import configure_ios  # noqa: E402


def main() -> int:
    xcassets = ROOT / "ios_app" / "Assets.xcassets"
    appicon = xcassets / "AppIcon.appiconset"
    appicon.mkdir(parents=True, exist_ok=True)

    (xcassets / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n",
        encoding="utf-8",
    )

    icon_file = appicon / "AppIcon-1024.png"
    configure_ios._generate_sunbeam_icon_1024(icon_file)

    contents = {
        "images": [
            {
                "filename": "AppIcon-1024.png",
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (appicon / "Contents.json").write_text(
        json.dumps(contents, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"[generate_swift_appicon] 已生成白底黑几何晴束图标 A: {icon_file} ({icon_file.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
