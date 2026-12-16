# -*- coding: utf-8 -*-
"""
Generates English (.srt) subtitle files for Sakan Al-Rooh Reels (Days 24..100)
using Sahih International translation from AlQuran Cloud API and exact MP4 durations.
"""

import json
import os
import re
import subprocess
import sys
import urllib.request

import imageio_ffmpeg

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, CURRENT_DIR)
from specialists.campaign_calendar import get_campaign_day

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
OUT_DIR = os.path.join(CURRENT_DIR, "output")
SRT_DIR = os.path.join(OUT_DIR, "subtitles_en")


def fmt_srt_time(seconds):
    ms = int(round(max(0.0, seconds) * 1000))
    hrs = ms // 3600000
    ms %= 3600000
    mins = ms // 60000
    ms %= 60000
    secs = ms // 1000
    ms %= 1000
    return f"{hrs:02d}:{mins:02d}:{secs:02d},{ms:03d}"


def get_duration(mp4_path):
    res = subprocess.run([FFMPEG, "-i", mp4_path], stderr=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True)
    for line in res.stderr.splitlines():
        if "Duration:" in line:
            parts = line.split("Duration:")[1].split(",")[0].strip().split(":")
            return float(parts[0]) * 3600 + float(parts[1]) * 60 + float(parts[2])
    return 18.0


def fetch_sahih_en(surah, ayah):
    url = f"https://api.alquran.cloud/v1/ayah/{surah}:{ayah}/en.sahih"
    req = urllib.request.Request(url, headers={"User-Agent": "SakanAlRooh/1.0"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        data = json.loads(resp.read().decode("utf-8"))
        return data["data"]["text"].strip()


def split_chunks(text, max_chars=72):
    words = text.split()
    chunks, cur = [], []
    for w in words:
        if cur and len(" ".join(cur + [w])) > max_chars:
            chunks.append(" ".join(cur))
            cur = [w]
        else:
            cur.append(w)
    if cur:
        chunks.append(" ".join(cur))
    return chunks


def main():
    os.makedirs(SRT_DIR, exist_ok=True)
    cache = {}
    ok_count = 0
    for day in range(24, 101):
        mp4 = os.path.join(OUT_DIR, f"reel_day_{day}.mp4")
        if not os.path.exists(mp4):
            continue
        item = get_campaign_day(day)
        surah = item.get("surah", 13)
        ayah = item.get("ayah", 28)
        key = (surah, ayah)
        if key not in cache:
            try:
                cache[key] = fetch_sahih_en(surah, ayah)
            except Exception as e:
                print(f"[WARN] Day {day} ({surah}:{ayah}) fetch failed: {e}", flush=True)
                cache[key] = item.get("title", "Sakan Al-Rooh - Quran & Azkar")

        en_text = re.sub(r"\s+", " ", cache[key]).strip()
        dur = get_duration(mp4)
        rec_end = max(2.0, dur - 3.0)
        chunks = split_chunks(en_text, max_chars=70)
        step = (rec_end - 0.3) / max(1, len(chunks))

        lines = []
        idx = 1
        for i, ch in enumerate(chunks):
            t0 = 0.2 + i * step
            t1 = min(rec_end - 0.05, 0.2 + (i + 1) * step)
            lines.append(f"{idx}\n{fmt_srt_time(t0)} --> {fmt_srt_time(t1)}\n{ch}\n")
            idx += 1

        # Outro English CTA
        lines.append(
            f"{idx}\n{fmt_srt_time(rec_end)} --> {fmt_srt_time(max(rec_end + 0.5, dur - 0.1))}\n"
            "Download Sakan Al-Rooh Free • 100% Ad-Free • Offline • 6 Languages\n"
        )

        srt_path = os.path.join(SRT_DIR, f"reel_day_{day}.srt")
        with open(srt_path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines))
        ok_count += 1

    print(f"[OK] Generated {ok_count} English .srt files in: {SRT_DIR}", flush=True)


if __name__ == "__main__":
    main()
