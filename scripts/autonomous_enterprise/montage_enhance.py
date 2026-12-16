# -*- coding: utf-8 -*-
"""
Grow Within-style post-production montage enhancer for Sakan Al-Rooh Reels.
Adds:
1. Word-level karaoke Quranic captions (exact ayah_text synced to Whisper timestamps)
2. -14 LUFS loudness normalization for TikTok/Reels/Shorts punch
"""

import argparse
import json
import os
import re
import subprocess
import sys

import arabic_reshaper
from bidi.algorithm import get_display
import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, CURRENT_DIR)
from specialists.campaign_calendar import get_campaign_day

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
WHISPER_SYNC = r"D:\projects\Grow_Within\media_studio\whisper_sync.py"
ARABIC_RE = re.compile(r"[\u0600-\u06FF]")


def shape_ar(text):
    if not text:
        return ""
    return get_display(arabic_reshaper.reshape(text))


def clean_quran_words(ayah_text):
    """Extract clean Quranic words (preserving harakat, removing brackets/pause marks)."""
    txt = re.sub(r"[﴿﴾ۚۖۗۘۙۛۜ۞۝]", " ", ayah_text or "")
    return [w.strip() for w in txt.split() if w.strip()]


def probe_video(path):
    cmd = [FFMPEG, "-i", path]
    res = subprocess.run(cmd, stderr=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True)
    dur, w, h, fps = 15.0, 1088, 1920, 30
    for line in res.stderr.splitlines():
        if "Duration:" in line:
            parts = line.split("Duration:")[1].split(",")[0].strip().split(":")
            dur = float(parts[0]) * 3600 + float(parts[1]) * 60 + float(parts[2])
        if "Video:" in line:
            m = re.search(r"(\d{3,4})x(\d{3,4})", line)
            if m:
                w, h = int(m.group(1)), int(m.group(2))
            fm = re.search(r"(\d+(?:\.\d+)?)\s*fps", line)
            if fm:
                fps = int(round(float(fm.group(1))))
    return dur, w, h, fps


def extract_word_timings(video_path, json_path):
    if not os.path.exists(json_path):
        print(f"Running whisper_sync on {os.path.basename(video_path)}...", flush=True)
        res = subprocess.run(
            [sys.executable, WHISPER_SYNC, video_path, "--model", "base", "--lang", "ar", "--out", json_path],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise RuntimeError(f"whisper_sync failed: {res.stderr}")
    with open(json_path, "r", encoding="utf-8") as f:
        return json.load(f)


def align_words_to_timings(quran_words, whisper_words, fallback_span):
    """Map exact Quranic words onto Whisper's real speech timeline."""
    if not quran_words:
        return []
    if whisper_words and len(whisper_words) == len(quran_words):
        return [(float(w["start"]), float(w["end"])) for w in whisper_words]

    if whisper_words:
        t_start = float(whisper_words[0]["start"])
        t_end = float(whisper_words[-1]["end"])
    else:
        t_start, t_end = 0.2, max(1.0, fallback_span - 3.2)

    span = max(0.8, t_end - t_start)
    weights = [max(2, len(re.sub(r"[\W_]", "", w))) + 1.5 for w in quran_words]
    tot = sum(weights)
    t = t_start
    out = []
    for k in weights:
        d = span * k / tot
        out.append((t, t + d))
        t += d
    return out


def chunk_words(words, per=3):
    return [words[i : i + per] for i in range(0, len(words), per)]


def render_stage_badge(font_path, text, max_w=920, fill=(8, 28, 22, 225), outline=(245, 158, 11, 235), text_fill=(255, 255, 255, 255)):
    """Grow Within-style sleek rounded stage banner for Start / Middle / End."""
    clean = re.sub(r"[^\w\s\u0600-\u06FF•\-:()«»%.,!؟]", "", text or "").strip()
    shaped = shape_ar(clean)
    if not shaped:
        return None
    probe = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    font_size = 24
    font = ImageFont.truetype(font_path, font_size)
    while font_size > 18:
        bb = probe.textbbox((0, 0), shaped, font=font)
        if (bb[2] - bb[0]) + 44 <= max_w:
            break
        font_size -= 2
        font = ImageFont.truetype(font_path, font_size)

    bb = probe.textbbox((0, 0), shaped, font=font)
    tw, th = max(1, bb[2] - bb[0]), max(1, bb[3] - bb[1])
    bw, bh = tw + 44, max(44, th + 18)
    banner = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    dr = ImageDraw.Draw(banner)
    dr.rounded_rectangle([(0, 0), (bw - 1, bh - 1)], radius=22, fill=fill, outline=outline, width=3)
    tx = (bw - tw) // 2 - bb[0]
    ty = (bh - th) // 2 - bb[1]
    dr.text((tx, ty), shaped, font=font, fill=text_fill)
    return banner


def render_karaoke_pill(font, words, active_idx, rtl=True, max_w=940, size=48):
    gap = int(size * 0.30)
    imgs = []
    probe = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    for i, w in enumerate(words):
        shaped = shape_ar(w)
        col = (255, 216, 77, 255) if i == active_idx else ((255, 255, 255, 255) if i < active_idx else (225, 240, 232, 165))
        bb = probe.textbbox((0, 0), shaped, font=font)
        wi, hi = max(1, bb[2] - bb[0]), max(1, bb[3] - bb[1])
        im = Image.new("RGBA", (wi + 14, int(size * 1.75)), (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        dr.text((7 - bb[0], int(size * 0.38) - bb[1]), shaped, font=font, fill=col)
        imgs.append(im)

    lines, cur, cw = [], [], 0
    for im in imgs:
        if cur and cw + gap + im.width > max_w:
            lines.append(cur)
            cur, cw = [], 0
        cur.append(im)
        cw += (gap if cw else 0) + im.width
    if cur:
        lines.append(cur)

    lh = int(size * 1.42)
    bw = max(sum(i.width for i in ln) + gap * (len(ln) - 1) for ln in lines) + 64
    bh = lh * len(lines) + 26
    box = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    pill = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    ImageDraw.Draw(pill).rounded_rectangle(
        (0, 0, bw - 1, bh - 1),
        radius=min(36, bh // 2),
        fill=(8, 26, 20, 205),
        outline=(218, 180, 75, 190),
        width=2,
    )
    box.alpha_composite(pill)

    y = 13
    for ln in lines:
        seq = list(reversed(ln)) if rtl else ln
        lw = sum(i.width for i in seq) + gap * (len(seq) - 1)
        x = (bw - lw) // 2
        for im in seq:
            sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
            sh.putalpha(im.getchannel("A").point(lambda a: int(a * 0.55)))
            sh = sh.filter(ImageFilter.GaussianBlur(2))
            box.alpha_composite(sh, (x + 2, y + 2 - int(size * 0.18)))
            box.alpha_composite(im, (x, y - int(size * 0.18)))
            x += im.width + gap
        y += lh
    return box


def enhance_reel(day_num, input_path, output_path, y_center=1452):
    campaign = get_campaign_day(day_num)
    ayah_text = campaign.get("reel", {}).get("ayah_text", "")
    quran_words = clean_quran_words(ayah_text)

    dur, w, h, fps = probe_video(input_path)
    words_json = os.path.splitext(input_path)[0] + "_words.json"
    whisper_data = extract_word_timings(input_path, words_json)
    times = align_words_to_timings(quran_words, whisper_data.get("words", []), dur)

    font_path = "C:/Windows/Fonts/tradbdo.ttf"
    if not os.path.exists(font_path):
        font_path = "C:/Windows/Fonts/tahomabd.ttf"
    font = ImageFont.truetype(font_path, 38)

    chunks = chunk_words(quran_words, per=3)
    events = []
    k = 0
    for ch in chunks:
        idxs = list(range(k, k + len(ch)))
        k += len(ch)
        start = max(0.0, times[idxs[0]][0] - 0.06)
        nxt = times[idxs[-1] + 1][0] if idxs[-1] + 1 < len(times) else times[idxs[-1]][1] + 0.35
        end = min(times[idxs[-1]][1] + 0.22, nxt - 0.02)
        events.append((start, end, ch, idxs))

    # Start / Middle / End Grow Within-style stage badges (top-right aligned with top-left pill)
    speech_end = times[-1][1] if times else max(3.0, dur - 3.0)
    badge_start = render_stage_badge(font_path, "واحتك الإيمانية • قرآن وأذكار", max_w=580, fill=(8, 28, 22, 230), outline=(245, 158, 11, 240))
    badge_mid = render_stage_badge(font_path, "أوفلاين بدون نت • يدعم 6 لغات", max_w=580, fill=(10, 34, 28, 230), outline=(218, 180, 75, 230))
    badge_end = render_stage_badge(font_path, "اكتب (تم) بالتعليقات ليصلك الرابط", max_w=580, fill=(218, 180, 75, 245), outline=(255, 245, 200, 255), text_fill=(10, 32, 24, 255))

    cache = {}
    dec = subprocess.Popen(
        [FFMPEG, "-v", "error", "-i", input_path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
        stdout=subprocess.PIPE,
    )
    enc_cmd = [
        FFMPEG, "-y", "-v", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(fps), "-i", "-",
        "-i", input_path,
        "-map", "0:v", "-map", "1:a",
        "-af", "loudnorm=I=-14:TP=-1.5:LRA=9",
        "-c:a", "aac", "-b:a", "192k",
        "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        output_path,
    ]
    enc = subprocess.Popen(enc_cmd, stdin=subprocess.PIPE)

    frame_bytes = w * h * 3
    fidx = 0
    while True:
        raw = dec.stdout.read(frame_bytes)
        if len(raw) < frame_bytes:
            break
        t = fidx / fps
        fidx += 1

        ev = next((e for e in events if e[0] <= t <= e[1]), None)
        # Select Start / Middle / End stage badge in 100% non-overlapping safe zones
        stage_badge = None
        is_outro = t >= dur - 3.0
        if t < min(3.5, speech_end * 0.35):
            stage_badge = badge_start
        elif t < max(speech_end * 0.72, speech_end - 3.0):
            stage_badge = badge_mid
        else:
            stage_badge = badge_end

        if ev or stage_badge is not None:
            frame = Image.frombytes("RGB", (w, h), raw)
            if stage_badge is not None:
                if is_outro:
                    bx = (w - stage_badge.width) // 2
                    by = 1535 - stage_badge.height // 2
                else:
                    # Top-right aligned symmetrically with the top-left badge (y=55)
                    bx = w - 45 - stage_badge.width
                    by = 55
                frame.paste(stage_badge, (bx, by), stage_badge)
            if ev and not is_outro:
                _, _, ch, idxs = ev
                act = 0
                for j, wi in enumerate(idxs):
                    if t >= times[wi][0] - 0.03:
                        act = j
                key = (tuple(ch), act)
                if key not in cache:
                    cache[key] = render_karaoke_pill(font, ch, act, rtl=True, max_w=w - 140, size=38)
                pill = cache[key]
                px = (w - pill.width) // 2
                # Before search bar appears (<3.5s): below phone (y=1515). After 3.5s: above phone (y=308)
                karaoke_y = 1532 if t < 3.5 else 308
                py = karaoke_y - pill.height // 2
                frame.paste(pill, (px, py), pill)
            enc.stdin.write(frame.tobytes())
        else:
            enc.stdin.write(raw)

    dec.wait()
    enc.stdin.close()
    enc.wait()
    if enc.returncode != 0:
        raise RuntimeError(f"ffmpeg encode failed with code {enc.returncode}")
    print(f"[OK] Montage enhanced Day {day_num}: {output_path}", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--day", type=int, required=True)
    ap.add_argument("--input", required=True)
    ap.add_argument("--output", required=True)
    args = ap.parse_args()
    enhance_reel(args.day, args.input, args.output)
