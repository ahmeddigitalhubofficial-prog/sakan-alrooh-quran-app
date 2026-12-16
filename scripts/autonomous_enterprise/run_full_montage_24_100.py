# -*- coding: utf-8 -*-
"""
Batch pipeline: ensures Days 24..100 are rendered with the updated ReelDirector
and enhanced with Grow Within-style Start/Mid/End badges, synced Arabic karaoke
captions, and -14 LUFS loudness normalization.
"""

import os
import sys
import time
from datetime import datetime

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, CURRENT_DIR)

from specialists.campaign_calendar import get_campaign_day
from specialists.reel_director import ReelDirector
from montage_enhance import enhance_reel

OUTPUT_DIR = os.path.join(CURRENT_DIR, "output")
# Cutoff timestamp: 2026-12-16 05:40:00 local time (when new reel_director.py renders began)
NEW_RENDER_CUTOFF = datetime(2026, 12, 16, 5, 40, 0).timestamp()


def main():
    rd = ReelDirector()
    for day in range(24, 101):
        final_path = os.path.join(OUTPUT_DIR, f"reel_day_{day}.mp4")
        needs_base_render = (
            not os.path.exists(final_path)
            or os.path.getmtime(final_path) < NEW_RENDER_CUTOFF
        )
        if needs_base_render:
            print(f"[{day}/100] Rendering base reel...", flush=True)
            rd.generate_daily_reel(get_campaign_day(day), day_num=day)
        else:
            print(f"[{day}/100] Base reel already up-to-date, applying montage...", flush=True)

        tmp_out = os.path.join(OUTPUT_DIR, f"reel_day_{day}_enhanced_tmp.mp4")
        words_json = os.path.join(OUTPUT_DIR, f"reel_day_{day}_words.json")
        if os.path.exists(words_json):
            os.remove(words_json)

        enhance_reel(day, final_path, tmp_out)
        os.replace(tmp_out, final_path)
        if os.path.exists(words_json):
            os.remove(words_json)
        print(f"[{day}/100] Completed: {final_path}", flush=True)


if __name__ == "__main__":
    t0 = time.time()
    main()
    print(f"All Days 24-100 completed in {round((time.time() - t0) / 60, 1)} minutes.", flush=True)
