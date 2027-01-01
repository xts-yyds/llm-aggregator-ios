#!/usr/bin/env python3
"""从八家 AI 的本地头像素材自动采样强调色（tint），输出可贴进 Models.swift 的色值。

来源素材（工程本地，不联网）：
    LLMAggregator/Assets.xcassets/<family>.imageset/<family>.png

采样方法（确定性，同一素材永远得到同一结果）：
  1. 只取不透明像素（alpha >= 200），透明背景不参与；
  2. 排除近黑像素（HSV 的 V < 0.15，多为描边）和低饱和像素
     （S < 0.25，多为白发/白裙/灰色阴影），只留有颜色的像素；
  3. 按 RGB 每通道 4 bit（16 阶）量化分桶，桶权重 = sum(S * V^2)：
     饱和且明亮的像素（头发/衣服主色）权重高，暗部阴影权重低；
  4. 权重最高的桶的加权平均色 = 原始采样色（raw）；
  5. 归一化为强调色（tint）：保留原始色相 H，把 S 夹到 [0.42, 0.85]、
     V 夹到 [0.52, 0.85]，避免白发家的颜色淡到看不见、深色家的颜色
     暗到和黑底糊在一起。色相完全来自头像，不手写臆测；
  6. 次色（secondary，渐变用）：同色相，S + 0.08（上限 0.90），V * 0.80。

例外：嘎啦嘛 GLM 按主人要求固定黑色，不用采样色：
    tint = #111111，secondary = #3A3A3C（脚本仍打印其采样色供对照）。

依赖：Pillow + numpy。用法：
    python3 scripts/sample_avatar_tints.py
"""

import colorsys
import pathlib

import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "LLMAggregator" / "Assets.xcassets"

# 顺序与 Models.swift 的 AIFamily 一致：(rawValue, 外号)
FAMILIES = [
    ("claude", "大小姐 Claude"),
    ("deepseek", "大肥鱼 DeepSeek"),
    ("gpt", "龙娘 GPT"),
    ("gemini", "哈基米 Gemini"),
    ("glm", "嘎啦嘛 GLM"),
    ("grok", "小G Grok"),
    ("kimi", "月之暗面娘 Kimi"),
    ("qwen", "千问大小姐 Qwen"),
]

# 嘎啦嘛固定黑色（主人指定），不走采样
GLM_TINT = (0x11, 0x11, 0x11)
GLM_SECONDARY = (0x3A, 0x3A, 0x3C)


def clamp(x: float, lo: float, hi: float) -> float:
    return min(max(x, lo), hi)


def hex_of(rgb) -> str:
    return "#%02X%02X%02X" % tuple(round(c) for c in rgb)


def sample_raw(path: pathlib.Path):
    """返回 (原始采样色 RGB 0-255, 参与像素数, 胜出桶像素数)。"""
    rgba = np.asarray(Image.open(path).convert("RGBA")).reshape(-1, 4).astype(float)
    rgba = rgba[rgba[:, 3] >= 200]  # 排除透明背景
    rgb = rgba[:, :3]
    mx = rgb.max(axis=1)
    mn = rgb.min(axis=1)
    saturation = np.where(mx == 0, 0.0, (mx - mn) / np.maximum(mx, 1.0))
    value = mx / 255.0
    keep = (saturation >= 0.25) & (value >= 0.15)  # 排除低饱和（白/灰）和近黑描边
    pixels = rgb[keep]
    weights = saturation[keep] * value[keep] ** 2

    quantized = (pixels // 16).astype(int)  # 每通道 4 bit 分桶
    key = quantized[:, 0] * 256 + quantized[:, 1] * 16 + quantized[:, 2]
    _, inverse = np.unique(key, return_inverse=True)
    bucket_weight = np.bincount(inverse, weights=weights)
    bucket_count = np.bincount(inverse)
    mean = np.stack(
        [np.bincount(inverse, weights=weights * pixels[:, i]) / bucket_weight
         for i in range(3)],
        axis=1,
    )
    best = int(np.argmax(bucket_weight))
    return mean[best], int(keep.sum()), int(bucket_count[best])


def normalize(raw_rgb):
    """原始采样色 -> (tint RGB, secondary RGB)，保留色相，只夹 S/V 到可读范围。"""
    h, s, v = colorsys.rgb_to_hsv(*(c / 255.0 for c in raw_rgb))
    tint_hsv = (h, clamp(s, 0.42, 0.85), clamp(v, 0.52, 0.85))
    secondary_hsv = (h, clamp(tint_hsv[1] + 0.08, 0.0, 0.90), tint_hsv[2] * 0.80)
    tint = tuple(c * 255 for c in colorsys.hsv_to_rgb(*tint_hsv))
    secondary = tuple(c * 255 for c in colorsys.hsv_to_rgb(*secondary_hsv))
    return tint, secondary, (h * 360, s, v)


def swift_tuple(rgb) -> str:
    r, g, b = (round(c) for c in rgb)
    return f"(red: Double(0x{r:02X}) / 255, green: Double(0x{g:02X}) / 255, blue: Double(0x{b:02X}) / 255)"


def main() -> None:
    rows = []
    for raw_value, label in FAMILIES:
        path = ASSETS / f"{raw_value}.imageset" / f"{raw_value}.png"
        raw, kept, bucket = sample_raw(path)
        tint, secondary, (hue, sat, val) = normalize(raw)
        if raw_value == "glm":
            tint, secondary = GLM_TINT, GLM_SECONDARY
        rows.append((raw_value, label, raw, tint, secondary))
        print(
            f"{label}: raw {hex_of(raw)} (H={hue:.0f} S={sat:.2f} V={val:.2f}, "
            f"参与像素 {kept}, 胜出桶 {bucket}) -> tint {hex_of(tint)}, "
            f"secondary {hex_of(secondary)}"
            + ("  [GLM 固定黑色，采样色仅对照]" if raw_value == "glm" else "")
        )

    print("\n// ---- 贴进 Models.swift 的 tintRGB ----")
    for raw_value, label, raw, tint, _ in rows:
        print(f"        case .{raw_value}: return {swift_tuple(tint)}  // {label} {hex_of(tint)}")
    print("\n// ---- 贴进 Models.swift 的 secondaryRGB ----")
    for raw_value, label, raw, _, secondary in rows:
        print(f"        case .{raw_value}: return {swift_tuple(secondary)}  // {label} {hex_of(secondary)}")


if __name__ == "__main__":
    main()
