#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""云端编译时还原 AppIcon：内置原始看板图标，用 macOS 自带 sips 缩放出 9 个尺寸。"""
import base64
import os
import subprocess

SRC_B64 = (
    "iVBORw0KGgoAAAANSUhEUgAAALQAAAC0CAYAAAA9zQYyAAACSUlEQVR42u3csQ3CUAxF0fRU"
    "1NmFBlGyUJahYCEqajb52QG5sJ5PcReIjn4R2d4u131JKW0+goCWgJaAloAW0BLQEtAS0BL"
    "QAloCWgJaAloCWkBLQEtAS0BLQAtoCWgJaAloCWgBLQEtAS0BLQEtoCWgJaAloCWgBXTDnu+l"
    "ooCGF3KgQQZ7KGiQwI4BDQ/UMaChgToGNCxQAy2gO4KGBGqgBXRH0HBADbSABlpAAy2ggQZ6"
    "KGgooPZCC2agBTTQAhpooIEW0GY5BDPQAhpqmYcGGmg7hVDDbOtbtr7d5ZC7HGCDDDTYIAMN"
    "ObzuQ8t9aAloCWgJaAloAS0BLQFd2+1zqCig4YUcaJDBHgoaJLBjQMMDdQxoaKCOAQ0L1EAL"
    "6I6gIYEaaAHdETQcUAMtoIEW0EALaKCBHgoaCqi90IIZaAENtIAGGmigBbRZDsEMtICGWuah"
    "gQbaTiHUMNv6lq1vdznkLgfYIAMNNshAQw6v+9ByH1oCWgJaAloCWkBLQEtA17ZedxUFNLyQ"
    "Aw0y2ENBgwR2DGh4oI4BDQ3UMaBhgRpoAd0RNCRQAy2gO4KGA2qgBTTQAhpoAQ000ENBQwG1"
    "F1owAy2ggRbQQAMNtIA2yyGYgRbQUMs8NNBA2ymEGmZb37L17S6H3OUAG2SgwQYZaMjhdR9a"
    "7kNLQEtAS0BLQAtoCeg/e3x/Cg9oAQ20gAZaQAMtoIEGGmgB7T+0BLSAloCWgJaAFtA+hICWg"
    "JaAloAW0BLQEtAS0BLQAloCWgJaAloCWmM6AaPA08y+EynxAAAAAElFTkSuQmCC"
)

SIZES = {
    "Icon-20@2x.png": 40,
    "Icon-20@3x.png": 60,
    "Icon-29@2x.png": 58,
    "Icon-29@3x.png": 87,
    "Icon-40@2x.png": 80,
    "Icon-40@3x.png": 120,
    "Icon-60@2x.png": 120,
    "Icon-60@3x.png": 180,
    "Icon-1024.png": 1024,
}

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONSET = os.path.join(ROOT, "PhoneHubBoard", "Assets.xcassets", "AppIcon.appiconset")
os.makedirs(ICONSET, exist_ok=True)
src = os.path.join(ICONSET, "_source.png")
with open(src, "wb") as f:
    f.write(base64.b64decode(SRC_B64))
try:
    for name, px in SIZES.items():
        out = os.path.join(ICONSET, name)
        subprocess.check_call(
            ["sips", "-z", str(px), str(px), src, "--out", out],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
finally:
    if os.path.exists(src):
        os.remove(src)
print("已还原 %d 张 AppIcon 图标" % len(SIZES))
