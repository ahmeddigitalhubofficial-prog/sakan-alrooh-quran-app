# -*- coding: utf-8 -*-
"""
Builds the 21-second Pinned App Showcase Reel (sakan_alrooh_showcase.mp4)
using real live app motion clips from the Pixel 8 Robo test recording,
paired with Sheikh Alafasy recitation, Grow Within-style badges,
and high-conversion install Outro.
"""

import math
import os
import subprocess
import sys

import arabic_reshaper
from bidi.algorithm import get_display
import imageio
import imageio_ffmpeg
import numpy as np
from PIL import Image, ImageDraw, ImageFont

CURRENT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, CURRENT_DIR)
from specialists.reel_director import ReelDirector
from montage_enhance import render_stage_badge

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
ROOT_DIR = os.path.abspath(os.path.join(CURRENT_DIR, "..", ".."))
ROBO_VIDEO = os.path.join(
    ROOT_DIR,
    "store_assets",
    "Pixel 8 new",
    "Noor Al Hoda - Robo test, Pixel 8, API Level 36 - Firebase console.mp4",
)
OUT_DIR = os.path.join(CURRENT_DIR, "output")
OUTPUT_PATH = os.path.join(OUT_DIR, "sakan_alrooh_showcase.mp4")

W, H, FPS = 1088, 1920, 30


def shape_ar(text):
    if not text:
        return ""
    return get_display(arabic_reshaper.reshape(text))


def extract_robo_frames(start_sec, duration_sec, target_w, target_h):
    """Extract raw RGB frames from a segment of the Pixel 8 Robo test video."""
    cmd = [
        FFMPEG, "-v", "error",
        "-ss", str(start_sec),
        "-t", str(duration_sec),
        "-i", ROBO_VIDEO,
        "-vf", f"fps={FPS},scale={target_w}:{target_h}:flags=lanczos",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-",
    ]
    res = subprocess.run(cmd, stdout=subprocess.PIPE, check=True)
    frame_bytes = target_w * target_h * 3
    total = len(res.stdout) // frame_bytes
    frames = []
    for i in range(total):
        chunk = res.stdout[i * frame_bytes : (i + 1) * frame_bytes]
        frames.append(Image.frombytes("RGB", (target_w, target_h), chunk).convert("RGBA"))
    return frames


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rd = ReelDirector()

    font_title = rd._get_font(rd.font_title_path, 48)
    font_sub = rd._get_font(rd.font_sub_path, 28)
    font_cta = rd._get_font(rd.font_sub_path, 30)

    # 1. Prepare 18s of live Robo test footage (6 segments x 3.0s) + 3.0s Outro = 21.0s
    segments = [
        (25, "المصحف المرتل بالرسم العثماني • أوفلاين"),
        (65, "أذكار حصن المسلم والاستماع النقي"),
        (115, "مواقيت الصلاة والقبلة بالواقع المعزز AR"),
        (165, "رفيق المشاعر • آيات تطمئن قلبك"),
        (215, "متتبع السنن وقصر الجنة + السبحة الذكية"),
        (260, "الختمة العائلية التشاركية • 6 لغات"),
    ]
    seg_dur = 3.0
    demo_dur = len(segments) * seg_dur
    outro_dur = 3.0
    total_dur = demo_dur + outro_dur

    target_h = 1060
    target_w = int(target_h * (540 / 1200))  # 477
    border = 14
    corner = 44
    pw, ph = target_w + border * 2, target_h + border * 2

    # Prebuild phone frame shell & screen rounded mask
    phone_shell = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    ImageDraw.Draw(phone_shell).rounded_rectangle(
        [(0, 0), (pw - 1, ph - 1)],
        radius=corner + border,
        fill=(12, 18, 16, 255),
        outline=(218, 180, 75, 235),
        width=4,
    )
    screen_mask = Image.new("L", (target_w, target_h), 0)
    ImageDraw.Draw(screen_mask).rounded_rectangle(
        [(0, 0), (target_w - 1, target_h - 1)],
        radius=corner,
        fill=255,
    )

    print("Extracting live Robo test motion clips...", flush=True)
    all_demo_frames = []
    all_labels = []
    for start_s, label in segments:
        clip_frames = extract_robo_frames(start_s, seg_dur, target_w, target_h)
        while len(clip_frames) < int(seg_dur * FPS) and clip_frames:
            clip_frames.append(clip_frames[-1])
        clip_frames = clip_frames[: int(seg_dur * FPS)]
        all_demo_frames.extend(clip_frames)
        all_labels.extend([label] * len(clip_frames))

    # 2. Audio: Alafasy Surah Ar-Ra'd 13:28 (normalized -14 LUFS)
    audio_src = rd._fetch_alafasy_recitation(13, 28)
    master_audio = os.path.join(OUT_DIR, "showcase_audio.mp3")
    subprocess.run(
        [
            FFMPEG, "-y", "-v", "error",
            "-stream_loop", "-1", "-i", audio_src,
            "-t", str(total_dur),
            "-af", f"atempo=1.03,loudnorm=I=-14:TP=-1.5:LRA=9,afade=t=in:ss=0:d=0.4,afade=t=out:st={total_dur - 1.0}:d=1.0",
            "-c:a", "libmp3lame", "-b:a", "192k",
            master_audio,
        ],
        check=True,
    )

    # 3. Prebuild static background, icon, badges, QR card
    bg_base = Image.new("RGB", (W, H), (6, 20, 16))
    bg_draw = ImageDraw.Draw(bg_base)
    for y in range(H):
        factor = y / H
        bg_draw.line(
            [(0, y), (W, y)],
            fill=(int(5 + factor * 6), int(18 + factor * 22), int(15 + factor * 18)),
        )

    icon_path = os.path.join(ROOT_DIR, "store_assets", "app_icon_512x512.png")
    app_icon = None
    if os.path.exists(icon_path):
        icon_raw = Image.open(icon_path).convert("RGBA").resize((130, 130), Image.Resampling.LANCZOS)
        imask = Image.new("L", (130, 130), 0)
        ImageDraw.Draw(imask).rounded_rectangle([(0, 0), (130, 130)], radius=32, fill=255)
        icon_raw.putalpha(imask)
        app_icon = icon_raw

    outro_qr_card = rd._build_outro_qr_card()
    badge_left = render_stage_badge(rd.font_sub_path, "مجاني 100% • بدون إعلانات", max_w=460, fill=(14, 52, 40, 235), outline=(218, 180, 75, 225))
    badge_right = render_stage_badge(rd.font_sub_path, "أوفلاين • يدعم 6 لغات", max_w=460, fill=(8, 28, 22, 230), outline=(245, 158, 11, 240))
    badge_outro = render_stage_badge(rd.font_sub_path, "اكتب (تم) بالتعليقات ليصلك الرابط", max_w=620, fill=(218, 180, 75, 245), outline=(255, 245, 200, 255), text_fill=(10, 32, 24, 255))

    np.random.seed(100)
    num_p = 45
    pxs = np.random.uniform(0, W, num_p)
    pys = np.random.uniform(0, H, num_p)
    speeds = np.random.uniform(0.7, 1.5, num_p)
    sizes = np.random.uniform(2, 5, num_p)

    raw_video = os.path.join(OUT_DIR, "showcase_raw.mp4")
    writer = imageio.get_writer(raw_video, fps=FPS, codec="libx264", quality=8)
    total_frames = int(total_dur * FPS)
    feature_badge_cache = {}

    print(f"Rendering Pinned Showcase Reel ({total_frames} frames, {total_dur}s)...", flush=True)
    for f in range(total_frames):
        t = f / FPS
        frame = bg_base.copy()
        fdraw = ImageDraw.Draw(frame)

        for i in range(num_p):
            y = (pys[i] - t * speeds[i] * 24) % H
            x = (pxs[i] + math.sin(t * 0.9 + i) * 14) % W
            r = sizes[i]
            fdraw.ellipse([(x - r, y - r), (x + r, y + r)], fill=(242, 216, 122))

        if f < len(all_demo_frames):
            if badge_left:
                frame.paste(badge_left, (45, 55), badge_left)
            if badge_right:
                frame.paste(badge_right, (W - 45 - badge_right.width, 55), badge_right)

            # Hook headline
            rd._draw_wrapped_centered_text(
                fdraw,
                "تطبيق قرآن وأذكار بدون ولا إعلان — جولة سريعة",
                W // 2,
                190,
                font_title,
                (245, 218, 125),
                max_width=940,
                line_spacing=8,
            )

            # Rotating live feature badge
            lbl = all_labels[f]
            if lbl not in feature_badge_cache:
                feature_badge_cache[lbl] = render_stage_badge(
                    rd.font_sub_path,
                    lbl,
                    max_w=760,
                    fill=(14, 52, 40, 235),
                    outline=(218, 180, 75, 230),
                    text_fill=(255, 240, 165, 255),
                )
            f_pill = feature_badge_cache[lbl]
            if f_pill:
                frame.paste(f_pill, ((W - f_pill.width) // 2, 280), f_pill)

            # Live video inside golden phone mockup
            float_y = int(math.sin(t * 1.3) * 8)
            px = (W - pw) // 2
            py = 365 + float_y
            frame.paste(phone_shell, (px, py), phone_shell)
            vid_frame = all_demo_frames[f]
            frame.paste(vid_frame, (px + border, py + border), screen_mask)

            # Search pill + icon + Botcake CTA
            rd._draw_search_bar_pill(fdraw, cx=W // 2, cy=1515, w=680, h=68, text="ابحث في المتجر: سكن الروح", progress=1.0)
            if app_icon:
                frame.paste(app_icon, (W // 2 - app_icon.width // 2, 1595), app_icon)

            fdraw.text((W // 2, 1755), shape_ar("اكتب (تم) بالتعليقات ليصلك رابط التحميل فوراً"), fill=(255, 240, 160), font=font_cta, anchor="mm")
            fdraw.text((W // 2, 1802), shape_ar("أو اضغط الرابط في البايو • متوفر على جميع المتاجر"), fill=(245, 218, 125), font=font_sub, anchor="mm")
            fdraw.text((W // 2, 1848), shape_ar("App Store • Google Play • Huawei AppGallery"), fill=(190, 215, 205), font=rd._get_font(rd.font_sub_path, 22), anchor="mm")
        else:
            dt = t - demo_dur
            outro_dim = Image.new("RGBA", (W, H), (4, 18, 14, 238))
            frame.paste(outro_dim, (0, 0), outro_dim)
            if app_icon:
                frame.paste(app_icon, (W // 2 - app_icon.width // 2, 200), app_icon)

            fdraw.text((W // 2, 375), shape_ar("سكن الروح • واحتك الإيمانية"), fill=(245, 218, 125), font=rd._get_font(rd.font_title_path, 54), anchor="mm")
            fdraw.text((W // 2, 435), shape_ar("خالي 100% من الإعلانات • مجاني لوجه الله تعالى"), fill=(255, 255, 255), font=rd._get_font(rd.font_sub_path, 30), anchor="mm")
            fdraw.text((W // 2, 525), shape_ar("افتح متجر التطبيقات على هاتفك وابحث عن:"), fill=(255, 240, 160), font=rd._get_font(rd.font_sub_path, 30), anchor="mm")

            type_p = min(1.0, dt / 1.3)
            cursor_on = (dt < 1.6) and (int(dt * 4) % 2 == 0)
            rd._draw_search_bar_pill(fdraw, cx=W // 2, cy=610, w=760, h=86, text="سكن الروح", progress=type_p, show_cursor=cursor_on)

            if dt >= 0.7:
                c_x0, c_y0, c_x1, c_y1 = 114, 690, W - 114, 860
                fdraw.rounded_rectangle([(c_x0, c_y0), (c_x1, c_y1)], radius=28, fill=(14, 40, 32, 245), outline=(218, 180, 75, 210), width=3)
                if app_icon:
                    sm = app_icon.resize((104, 104), Image.Resampling.LANCZOS)
                    frame.paste(sm, (c_x1 - 134, c_y0 + 33), sm)
                fdraw.text((c_x1 - 155, c_y0 + 55), shape_ar("سكن الروح - القرآن والأذكار"), fill=(255, 255, 255), font=rd._get_font(rd.font_sub_path, 27), anchor="rm")
                fdraw.text((c_x1 - 155, c_y0 + 102), shape_ar("أوفلاين • 6 لغات • بدون إعلانات"), fill=(195, 225, 215), font=rd._get_font(rd.font_sub_path, 18), anchor="rm")
                pulse = 1.0 + 0.04 * math.sin(dt * 7.0) if dt >= 1.4 else 1.0
                ib_w, ib_h = int(170 * pulse), int(62 * pulse)
                ib_cx, ib_cy = c_x0 + 115, c_y0 + 85
                fdraw.rounded_rectangle([(ib_cx - ib_w // 2, ib_cy - ib_h // 2), (ib_cx + ib_w // 2, ib_cy + ib_h // 2)], radius=31, fill=(235, 195, 85, 255))
                fdraw.text((ib_cx, ib_cy), shape_ar("تثبيت"), fill=(10, 35, 26), font=rd._get_font(rd.font_title_path, 32), anchor="mm")

            fdraw.text((W // 2, 925), shape_ar("متوفر مجاناً بنفس الاسم على جميع المتاجر:"), fill=(220, 240, 232), font=rd._get_font(rd.font_sub_path, 28), anchor="mm")
            rd._draw_three_stores_badges(fdraw, W // 2, 995)

            qw, _ = outro_qr_card.size
            frame.paste(outro_qr_card, ((W - qw) // 2, 1075), outro_qr_card)
            fdraw.text((W // 2, 1365), shape_ar("اضغط رابط التحميل في البايو أعلى الحساب"), fill=(245, 218, 125), font=rd._get_font(rd.font_sub_path, 30), anchor="mm")
            if badge_outro:
                frame.paste(badge_outro, ((W - badge_outro.width) // 2, 1455), badge_outro)

        writer.append_data(np.array(frame))

    writer.close()
    subprocess.run(
        [
            FFMPEG, "-y", "-v", "error",
            "-i", raw_video, "-i", master_audio,
            "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart",
            OUTPUT_PATH,
        ],
        check=True,
    )
    for tmp in (raw_video, master_audio):
        if os.path.exists(tmp):
            os.remove(tmp)
    print(f"[OK] Pinned Showcase Reel ready: {OUTPUT_PATH}", flush=True)


if __name__ == "__main__":
    main()
