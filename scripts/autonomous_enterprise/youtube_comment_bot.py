# -*- coding: utf-8 -*-
"""
YouTube Shorts Auto-Reply Comment Bot for Sakan Al-Rooh (@SakanAl-Rooh).

Replicates the exact Botcake (Instagram/Facebook) keyword-based automation
directly inside YouTube public comment replies (since YouTube has no DMs).

Works both locally (Windows/Python 3.14 using curl.exe TLS workaround) and
24/7 on Render inside `master_telegram_bot.py` (reads `YOUTUBE_TOKEN_JSON`
env var with fallback to `youtube_token.json`).
"""

from __future__ import annotations

import argparse
import json
import os
import random
import re
import subprocess
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

import google.oauth2.credentials
from googleapiclient.discovery import build

BASE_DIR = Path(__file__).resolve().parent
TOKEN_FILE = BASE_DIR / "youtube_token.json"
STATE_FILE = BASE_DIR / "youtube_replied_comments.json"

ONELINK_URL = "https://onelink.to/qas6hy"
WEBSITE_URL = "https://sakan-al-rooh.web.app"

# Exact keywords configured in Botcake for Sakan Al-Rooh (IG & FB)
DEFAULT_KEYWORDS = [
    "تم",
    "رابط",
    "الرابط",
    "تحميل",
    "لينك",
    "سكن الروح",
    "link",
    "download",
    "app",
    "done",
    "lien",
    "indir",
]

ARABIC_RE = re.compile(r"[\u0600-\u06FF]")

ARABIC_REPLIES = [
    (
        "أهلاً بك في «سكن الروح» 🤍\n"
        "رفيقك الإيماني الشامل — مجاني 100% وبدون أي إعلانات:\n"
        "📖 المصحف المرتل (أوفلاين) • 🕌 مواقيت الصلاة والقبلة AR • 📿 الأذكار والسبحة\n"
        f"📲 حمّل التطبيق الآن: {ONELINK_URL}\n"
        f"🌐 الموقع الرسمي: {WEBSITE_URL}"
    ),
    (
        "حيّاك الله في «سكن الروح» 🤍✨\n"
        "التطبيق مجاني 100% وبدون إعلانات ويدعم 6 لغات 🌍\n"
        f"📲 تحميل مباشر لجميع الأجهزة: {ONELINK_URL}\n"
        f"🌐 الموقع الرسمي: {WEBSITE_URL}"
    ),
    (
        "شكراً لتفاعلك 🤍\n"
        "الروابط الرسمية لتطبيق «سكن الروح» (مجاني وبدون إعلانات):\n"
        f"📲 التحميل: {ONELINK_URL}\n"
        f"🌐 الموقع: {WEBSITE_URL}"
    ),
]

ENGLISH_REPLIES = [
    (
        "Welcome to Sakan Al-Rooh 🤍\n"
        "Your complete Islamic companion — 100% free & ad-free (Quran, Azkar, Prayer Times, AR Qibla).\n"
        f"📲 Download now: {ONELINK_URL}\n"
        f"🌐 Official site: {WEBSITE_URL}"
    ),
    (
        "Thank you for commenting! 🤍\n"
        "Download Sakan Al-Rooh (free, ad-free, 6 languages):\n"
        f"📲 App: {ONELINK_URL}\n"
        f"🌐 Website: {WEBSITE_URL}"
    ),
]


def _load_token_data() -> Tuple[Dict[str, Any], bool]:
    env_raw = os.environ.get("YOUTUBE_TOKEN_JSON", "").strip()
    if env_raw:
        return json.loads(env_raw), True
    if TOKEN_FILE.exists():
        return json.loads(TOKEN_FILE.read_text(encoding="utf-8")), False
    raise FileNotFoundError(
        f"لا يوجد YOUTUBE_TOKEN_JSON ولا ملف {TOKEN_FILE}. شغّل auth_youtube.py أولاً."
    )


def _refresh_token(token_data: Dict[str, Any], is_from_env: bool) -> Dict[str, Any]:
    """Refresh OAuth token using curl.exe on Windows or requests on Linux/Render."""
    payload = {
        "client_id": token_data["client_id"],
        "client_secret": token_data["client_secret"],
        "refresh_token": token_data["refresh_token"],
        "grant_type": "refresh_token",
    }

    if sys.platform == "win32":
        cmd = [
            "curl.exe", "-s", "-X", "POST", "https://oauth2.googleapis.com/token",
            "-d", f"client_id={payload['client_id']}",
            "-d", f"client_secret={payload['client_secret']}",
            "-d", f"refresh_token={payload['refresh_token']}",
            "-d", "grant_type=refresh_token",
        ]
        raw = subprocess.check_output(cmd, timeout=20).decode("utf-8")
        new_tok = json.loads(raw)
    else:
        import requests
        resp = requests.post("https://oauth2.googleapis.com/token", data=payload, timeout=20)
        new_tok = resp.json()

    if "access_token" not in new_tok:
        raise RuntimeError(f"فشل تجديد YouTube Token: {new_tok}")

    token_data["token"] = new_tok["access_token"]
    exp = datetime.now(timezone.utc) + timedelta(seconds=new_tok.get("expires_in", 3600))
    token_data["expiry"] = exp.strftime("%Y-%m-%dT%H:%M:%S.%fZ")

    if not is_from_env:
        TOKEN_FILE.write_text(json.dumps(token_data, indent=2), encoding="utf-8")
    print("🔄 [YT Bot] تم تجديد تصريح YouTube Token بنجاح.")
    return token_data


def get_youtube_service():
    token_data, is_from_env = _load_token_data()
    expiry_str = token_data.get("expiry", "")
    needs_refresh = True
    if expiry_str:
        try:
            exp_dt = datetime.fromisoformat(expiry_str.replace("Z", "+00:00"))
            needs_refresh = exp_dt <= datetime.now(timezone.utc) + timedelta(minutes=2)
        except ValueError:
            needs_refresh = True

    if needs_refresh and token_data.get("refresh_token"):
        token_data = _refresh_token(token_data, is_from_env)

    creds = google.oauth2.credentials.Credentials.from_authorized_user_info(
        token_data, token_data.get("scopes")
    )
    return build("youtube", "v3", credentials=creds, cache_discovery=False)


def load_state() -> Dict[str, Any]:
    if STATE_FILE.exists():
        try:
            data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                data.setdefault("replied_comment_ids", [])
                data.setdefault("history", [])
                return data
        except Exception as exc:
            print(f"⚠️ تعذر قراءة ملف الحالة، سيتم إنشاء حالة جديدة: {exc}")
    return {"replied_comment_ids": [], "history": []}


def save_state(state: Dict[str, Any]) -> None:
    try:
        STATE_FILE.write_text(
            json.dumps(state, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
    except Exception as exc:
        print(f"⚠️ تعذر حفظ ملف الحالة: {exc}")


def matches_keywords(comment_text: str, keywords: List[str]) -> bool:
    low = (comment_text or "").lower()
    return any(kw.lower() in low for kw in keywords)


def choose_reply(comment_text: str) -> str:
    if ARABIC_RE.search(comment_text or ""):
        return random.choice(ARABIC_REPLIES)
    if not re.search(r"[A-Za-z]", comment_text or ""):
        return random.choice(ARABIC_REPLIES)
    return random.choice(ENGLISH_REPLIES)


def get_channel_info(service) -> Tuple[str, str, str]:
    resp = service.channels().list(
        mine=True,
        part="id,snippet,contentDetails",
    ).execute()
    items = resp.get("items", [])
    if not items:
        raise RuntimeError("لم يتم العثور على قناة يوتيوب مرتبطة بالحساب الحالي.")
    ch = items[0]
    return (
        ch["id"],
        ch["snippet"].get("title", "Sakan Al-Rooh"),
        ch["contentDetails"]["relatedPlaylists"]["uploads"],
    )


def get_recent_video_ids(service, uploads_playlist_id: str, max_videos: int) -> List[Dict[str, str]]:
    resp = service.playlistItems().list(
        playlistId=uploads_playlist_id,
        part="snippet,contentDetails",
        maxResults=min(max(max_videos, 1), 50),
    ).execute()
    videos: List[Dict[str, str]] = []
    for item in resp.get("items", []):
        vid = item["contentDetails"].get("videoId")
        title = item["snippet"].get("title", vid or "")
        if vid:
            videos.append({"id": vid, "title": title})
    return videos


def has_owner_replied(thread: Dict[str, Any], channel_id: str) -> bool:
    replies = thread.get("replies", {}).get("comments", [])
    for reply in replies:
        author_id = (
            reply.get("snippet", {})
            .get("authorChannelId", {})
            .get("value")
        )
        if author_id == channel_id:
            return True
    return False


def post_reply(service, parent_comment_id: str, text: str) -> Dict[str, Any]:
    return service.comments().insert(
        part="snippet",
        body={
            "snippet": {
                "parentId": parent_comment_id,
                "textOriginal": text,
            }
        },
    ).execute()


def run_cycle(
    max_videos: int = 20,
    max_replies: int = 20,
    delay_seconds: float = 3.0,
    all_comments: bool = False,
    dry_run: bool = False,
) -> Tuple[int, List[str]]:
    service = get_youtube_service()
    channel_id, channel_title, uploads_playlist_id = get_channel_info(service)
    state = load_state()
    replied_set = set(state.get("replied_comment_ids", []))

    now_str = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
    mode_label = "ALL comments" if all_comments else f"{len(DEFAULT_KEYWORDS)} keywords"
    print(f"\n[{now_str}] 🔎 [YT Bot] فحص قناة: {channel_title} | فلتر: {mode_label} | dry_run={dry_run}")

    videos = get_recent_video_ids(service, uploads_playlist_id, max_videos)
    if not videos:
        print("ℹ️ [YT Bot] لا توجد فيديوهات منشورة حالياً على القناة.")
        return 0, []

    print(f"📹 [YT Bot] تم العثور على {len(videos)} فيديو للفحص.")
    sent_count = 0
    replied_authors: List[str] = []

    for video in videos:
        if sent_count >= max_replies:
            break

        vid = video["id"]
        vtitle = video["title"]
        try:
            resp = service.commentThreads().list(
                part="snippet,replies",
                videoId=vid,
                maxResults=50,
                order="time",
                textFormat="plainText",
            ).execute()
        except Exception as exc:
            msg = str(exc)
            if "commentsDisabled" in msg or "forbidden" in msg.lower() or "videoNotFound" in msg:
                continue
            print(f"⚠️ [YT Bot] تعذر قراءة كومنتات ({vid}): {msg}")
            continue

        for thread in resp.get("items", []):
            if sent_count >= max_replies:
                break

            top = thread["snippet"]["topLevelComment"]
            comment_id = top["id"]
            snippet = top["snippet"]
            author_id = snippet.get("authorChannelId", {}).get("value")
            author_name = snippet.get("authorDisplayName", "مستخدم")
            comment_text = snippet.get("textDisplay", "").strip()

            if author_id == channel_id:
                continue
            if comment_id in replied_set:
                continue
            if not all_comments and not matches_keywords(comment_text, DEFAULT_KEYWORDS):
                continue
            if has_owner_replied(thread, channel_id):
                replied_set.add(comment_id)
                state["replied_comment_ids"].append(comment_id)
                continue

            reply_text = choose_reply(comment_text)

            if dry_run:
                print(
                    f"  [DRY-RUN] 🎬 {vtitle[:40]} | 👤 {author_name}: {comment_text[:60]}\n"
                    f"            ↩️ {reply_text.splitlines()[0]}"
                )
                sent_count += 1
                replied_authors.append(author_name)
                continue

            try:
                post_reply(service, comment_id, reply_text)
                replied_set.add(comment_id)
                state["replied_comment_ids"].append(comment_id)
                state["history"].append(
                    {
                        "comment_id": comment_id,
                        "video_id": vid,
                        "author": author_name,
                        "comment_preview": comment_text[:120],
                        "replied_at": datetime.now(timezone.utc).isoformat(),
                    }
                )
                if len(state["history"]) > 500:
                    state["history"] = state["history"][-500:]
                save_state(state)
                sent_count += 1
                replied_authors.append(author_name)
                print(f"  ✅ [YT Bot] تم الرد على {author_name} ({vtitle[:40]})")
                if delay_seconds > 0:
                    time.sleep(delay_seconds)
            except Exception as exc:
                print(f"  ❌ [YT Bot] فشل الرد على {comment_id}: {exc}")

    if not dry_run and sent_count > 0:
        save_state(state)

    print(f"📊 [YT Bot] انتهت الدورة — إجمالي الردود: {sent_count}")
    return sent_count, replied_authors


def start_youtube_comment_bot_thread(
    notify_fn: Optional[Callable[[str], Any]] = None,
    interval_seconds: int = 600,
    initial_delay_seconds: int = 30,
) -> threading.Thread:
    """Start non-blocking daemon thread for 24/7 YouTube comment auto-replies on Render."""

    def _loop() -> None:
        time.sleep(initial_delay_seconds)
        print(f"🤖 [YT Bot] Background watcher started (every {interval_seconds}s).")
        while True:
            try:
                sent_count, authors = run_cycle(dry_run=False)
                if sent_count > 0 and notify_fn is not None:
                    sample = "، ".join(authors[:5])
                    msg = (
                        f"🎬 *رد تلقائي جديد على YouTube Shorts (سكن الروح)*\n"
                        f"✅ تم الرد على *{sent_count}* تعليق جديد ({sample})."
                    )
                    try:
                        notify_fn(msg)
                    except Exception as n_exc:
                        print(f"⚠️ [YT Bot] notify_fn failed: {n_exc}")
            except FileNotFoundError as exc:
                print(f"⚠️ [YT Bot] Disabled until token configured: {exc}")
                return
            except Exception as exc:
                print(f"⚠️ [YT Bot] Cycle error: {exc}")
            time.sleep(max(interval_seconds, 120))

    thread = threading.Thread(target=_loop, daemon=True, name="yt-comment-bot")
    thread.start()
    return thread


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sakan Al-Rooh YouTube Shorts Auto-Reply Comment Bot"
    )
    parser.add_argument("--dry-run", action="store_true", help="Simulate replies without posting")
    parser.add_argument("--once", action="store_true", help="Run a single check cycle and exit")
    parser.add_argument("--all-comments", action="store_true", help="Reply to ALL comments")
    parser.add_argument("--interval", type=int, default=600, help="Seconds between cycles (default: 600)")
    parser.add_argument("--max-videos", type=int, default=20, help="Recent videos to scan (default: 20)")
    parser.add_argument("--max-replies", type=int, default=20, help="Max replies per cycle (default: 20)")
    parser.add_argument("--delay", type=float, default=3.0, help="Seconds between replies (default: 3.0)")
    args = parser.parse_args()

    if args.once or args.dry_run:
        run_cycle(
            max_videos=args.max_videos,
            max_replies=args.max_replies,
            delay_seconds=args.delay,
            all_comments=args.all_comments,
            dry_run=args.dry_run,
        )
        return 0

    print(f"🤖 تشغيل بوت كومنتات يوتيوب «سكن الروح» كل {args.interval} ثانية... (Ctrl+C للإيقاف)")
    while True:
        try:
            run_cycle(
                max_videos=args.max_videos,
                max_replies=args.max_replies,
                delay_seconds=args.delay,
                all_comments=args.all_comments,
                dry_run=False,
            )
            time.sleep(max(args.interval, 30))
        except KeyboardInterrupt:
            print("\n🛑 تم إيقاف البوت يدوياً.")
            return 0
        except Exception as exc:
            print(f"⚠️ خطأ مؤقت: {exc} — إعادة المحاولة بعد دقيقة.")
            time.sleep(60)


if __name__ == "__main__":
    raise SystemExit(main())
