#!/usr/bin/env python3
"""YouTube Music Innertube + yt-dlp helper for Quickshell sidebar."""

from __future__ import annotations

import hashlib
import http.cookiejar
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

INNERTUBE_BASE = "https://music.youtube.com/youtubei/v1"
YTM_ORIGIN = "https://music.youtube.com"
USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
CLIENT_CONTEXT = {
    "client": {
        "clientName": "WEB_REMIX",
        "clientVersion": "1.20251120.01.00",
        "hl": "en",
        "gl": "US",
    }
}

CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "quickshell" / "ytmusic"
COOKIES_PATH = CACHE_DIR / "cookies.txt"
HOME_CACHE_PATH = CACHE_DIR / "home_cache.json"
STREAM_CACHE_PATH = CACHE_DIR / "stream_cache.json"
YTM_RS_DIR = Path.home() / ".local" / "share" / "ytm-rs"

SEARCH_PARAMS = {
    "all": None,
    "songs": "EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D",
    "playlists": "EgWKAQIoAWoKEAMQBBAJEAoQBQ%3D%3D",
    "albums": "EgWKAQIYAWoKEAMQBBAJEAoQBQ%3D%3D",
    "artists": "EgWKAQIgAWoKEAMQBBAJEAoQBQ%3D%3D",
}


def find_ytdlp() -> str | None:
    """Locate yt-dlp in PATH or common user installs."""
    found = shutil.which("yt-dlp")
    if found:
        return found
    ytm_rs_ytdlp = YTM_RS_DIR / "yt-dlp"
    if ytm_rs_ytdlp.is_file() and os.access(ytm_rs_ytdlp, os.X_OK):
        return str(ytm_rs_ytdlp)
    return None


def load_cookies() -> dict[str, str]:
    """Load YouTube Music cookies from Netscape cookies.txt."""
    if not COOKIES_PATH.is_file():
        return {}
    cookies: dict[str, str] = {}
    try:
        jar = http.cookiejar.MozillaCookieJar(str(COOKIES_PATH))
        jar.load(ignore_discard=True, ignore_expires=True)
        for c in jar:
            if "youtube.com" in c.domain or "google.com" in c.domain:
                cookies[c.name] = c.value
    except Exception:
        # Fallback simple TSV parser
        try:
            for line in COOKIES_PATH.read_text(encoding="utf-8", errors="ignore").splitlines():
                if not line or line.startswith("#"):
                    continue
                parts = line.split("\t")
                if len(parts) >= 7:
                    cookies[parts[5]] = parts[6]
        except Exception:
            pass
    return cookies


def build_auth_headers(cookies: dict[str, str]) -> dict[str, str]:
    """Build Innertube headers, including SAPISIDHASH when authenticated."""
    headers = {
        "User-Agent": USER_AGENT,
        "Content-Type": "application/json",
        "Origin": YTM_ORIGIN,
        "Referer": f"{YTM_ORIGIN}/",
        "X-YouTube-Client-Name": "67",
        "X-YouTube-Client-Version": CLIENT_CONTEXT["client"]["clientVersion"],
    }
    if cookies:
        headers["Cookie"] = "; ".join(f"{k}={v}" for k, v in cookies.items())
        sapisid = cookies.get("SAPISID") or cookies.get("__Secure-3PAPISID") or cookies.get("__Secure-1PAPISID")
        if sapisid:
            ts = str(int(time.time()))
            digest = hashlib.sha1(f"{ts} {sapisid} {YTM_ORIGIN}".encode("utf-8")).hexdigest()
            headers["Authorization"] = f"SAPISIDHASH {ts}_{digest}"
            headers["X-Origin"] = YTM_ORIGIN
    return headers


def innertube_post(endpoint: str, payload: dict[str, Any], cookies: dict[str, str] | None = None) -> dict[str, Any]:
    """Call an Innertube endpoint and return parsed JSON."""
    if cookies is None:
        cookies = load_cookies()
    body = {"context": CLIENT_CONTEXT, **payload}
    req = Request(
        f"{INNERTUBE_BASE}/{endpoint}?prettyPrint=false",
        data=json.dumps(body).encode("utf-8"),
        headers=build_auth_headers(cookies),
        method="POST",
    )
    with urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def get_runs_text(obj: dict[str, Any] | None) -> str:
    """Join text runs from an Innertube text object."""
    if not isinstance(obj, dict):
        return ""
    if "simpleText" in obj:
        return str(obj["simpleText"])
    runs = obj.get("runs")
    if isinstance(runs, list):
        return "".join(str(r.get("text", "")) for r in runs if isinstance(r, dict))
    return ""


def best_thumbnail(thumbs: list[dict[str, Any]] | None) -> str:
    """Pick a crisp square/large thumbnail URL."""
    if not isinstance(thumbs, list) or not thumbs:
        return ""
    # Prefer <= 544px high-res thumbnail for fast sidebar loading
    sorted_thumbs = sorted(
        (t for t in thumbs if isinstance(t, dict) and t.get("url")),
        key=lambda t: int(t.get("width", 0) or 0),
    )
    if not sorted_thumbs:
        return ""
    for t in sorted_thumbs:
        if int(t.get("width", 0) or 0) >= 226:
            return str(t["url"])
    return str(sorted_thumbs[-1]["url"])


def extract_thumbs(renderer: dict[str, Any]) -> str:
    """Extract thumbnail URL from common Innertube renderer shapes."""
    for path in (
        ("thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
        ("thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
        ("thumbnail", "thumbnails"),
        ("thumbnails",),
    ):
        cur: Any = renderer
        for key in path:
            cur = cur.get(key) if isinstance(cur, dict) else None
        if isinstance(cur, list) and cur:
            return best_thumbnail(cur)
    return ""


def parse_duration_seconds(text: str) -> int:
    """Parse mm:ss or hh:mm:ss string into seconds."""
    text = text.strip()
    if not re.match(r"^\d+(:\d{2}){1,2}$", text):
        return 0
    parts = [int(p) for p in text.split(":")]
    if len(parts) == 2:
        return parts[0] * 60 + parts[1]
    if len(parts) == 3:
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    return 0


def clean_subtitle_parts(runs: list[dict[str, Any]]) -> tuple[str, str, int]:
    """Split subtitle runs into (artist_line, duration_str, duration_sec)."""
    raw_parts = [str(r.get("text", "")).strip() for r in runs if isinstance(r, dict)]
    joined = "".join(str(r.get("text", "")) for r in runs if isinstance(r, dict))
    segments = [s.strip() for s in joined.split("•") if s.strip()]
    duration_str = ""
    duration_sec = 0
    filtered: list[str] = []
    for seg in segments:
        sec = parse_duration_seconds(seg)
        if sec > 0 and not duration_str:
            duration_str = seg
            duration_sec = sec
        elif seg.lower() not in ("song", "video"):
            filtered.append(seg)
    if not filtered and raw_parts:
        filtered = [p for p in raw_parts if p and p != "•"]
    return " · ".join(filtered[:2]), duration_str, duration_sec


def parse_responsive_item(renderer: dict[str, Any]) -> dict[str, Any] | None:
    """Parse musicResponsiveListItemRenderer into a normalized track/playlist/album item."""
    flex = renderer.get("flexColumns") or []
    title = ""
    subtitle_runs: list[dict[str, Any]] = []
    if len(flex) >= 1:
        title = get_runs_text(flex[0].get("musicResponsiveListItemFlexColumnRenderer", {}).get("text"))
    if len(flex) >= 2:
        subtitle_runs = flex[1].get("musicResponsiveListItemFlexColumnRenderer", {}).get("text", {}).get("runs", [])

    artist, duration_str, duration_sec = clean_subtitle_parts(subtitle_runs)

    # Sometimes duration is in fixedColumns
    if not duration_str:
        for fc in renderer.get("fixedColumns") or []:
            txt = get_runs_text(fc.get("musicResponsiveListItemFixedColumnRenderer", {}).get("text")).strip()
            sec = parse_duration_seconds(txt)
            if sec > 0:
                duration_str = txt
                duration_sec = sec
                break

    nav = renderer.get("navigationEndpoint") or {}
    overlay_nav = (
        renderer.get("overlay", {})
        .get("musicItemThumbnailOverlayRenderer", {})
        .get("content", {})
        .get("musicPlayButtonRenderer", {})
        .get("playNavigationEndpoint", {})
    )
    watch_ep = nav.get("watchEndpoint") or overlay_nav.get("watchEndpoint") or {}
    watch_pl_ep = nav.get("watchPlaylistEndpoint") or overlay_nav.get("watchPlaylistEndpoint") or {}
    browse_ep = nav.get("browseEndpoint") or {}

    video_id = watch_ep.get("videoId") or ""
    if not video_id:
        video_id = renderer.get("playlistItemData", {}).get("videoId") or ""

    playlist_id = watch_ep.get("playlistId") or watch_pl_ep.get("playlistId") or ""
    browse_id = browse_ep.get("browseId") or ""

    page_type = (
        browse_ep.get("browseEndpointContextSupportedConfigs", {})
        .get("browseEndpointContextMusicConfig", {})
        .get("pageType", "")
    )
    item_type = "song"
    if browse_id and not video_id:
        if "PLAYLIST" in page_type or browse_id.startswith("VL"):
            item_type = "playlist"
        elif "ALBUM" in page_type or browse_id.startswith("MPREb_"):
            item_type = "album"
        elif "ARTIST" in page_type or browse_id.startswith("UC"):
            item_type = "artist"
        else:
            item_type = "playlist"
    elif playlist_id and not video_id:
        item_type = "playlist"

    if not title or (not video_id and not browse_id and not playlist_id):
        return None

    return {
        "type": item_type,
        "videoId": video_id,
        "playlistId": playlist_id,
        "browseId": browse_id,
        "title": title,
        "artist": artist or "YouTube Music",
        "duration": duration_str,
        "durationSec": duration_sec,
        "thumbnail": extract_thumbs(renderer),
    }


def parse_two_row_item(renderer: dict[str, Any]) -> dict[str, Any] | None:
    """Parse musicTwoRowItemRenderer (used in home shelves like Listen Again, Mixes, Playlists)."""
    title = get_runs_text(renderer.get("title"))
    subtitle_runs = renderer.get("subtitle", {}).get("runs", [])
    artist, duration_str, duration_sec = clean_subtitle_parts(subtitle_runs)

    nav = renderer.get("navigationEndpoint") or {}
    overlay_nav = (
        renderer.get("thumbnailOverlay", {})
        .get("musicItemThumbnailOverlayRenderer", {})
        .get("content", {})
        .get("musicPlayButtonRenderer", {})
        .get("playNavigationEndpoint", {})
    )
    watch_ep = nav.get("watchEndpoint") or overlay_nav.get("watchEndpoint") or {}
    watch_pl_ep = nav.get("watchPlaylistEndpoint") or overlay_nav.get("watchPlaylistEndpoint") or {}
    browse_ep = nav.get("browseEndpoint") or {}

    video_id = watch_ep.get("videoId") or ""
    playlist_id = watch_ep.get("playlistId") or watch_pl_ep.get("playlistId") or ""
    browse_id = browse_ep.get("browseId") or ""

    page_type = (
        browse_ep.get("browseEndpointContextSupportedConfigs", {})
        .get("browseEndpointContextMusicConfig", {})
        .get("pageType", "")
    )
    item_type = "song" if video_id else "playlist"
    if "ALBUM" in page_type or browse_id.startswith("MPREb_"):
        item_type = "album"
    elif "PLAYLIST" in page_type or browse_id.startswith("VL") or playlist_id.startswith("RD"):
        item_type = "playlist"

    if not title or (not video_id and not browse_id and not playlist_id):
        return None

    return {
        "type": item_type,
        "videoId": video_id,
        "playlistId": playlist_id,
        "browseId": browse_id,
        "title": title,
        "artist": artist or get_runs_text(renderer.get("subtitle")) or "YouTube Music",
        "duration": duration_str,
        "durationSec": duration_sec,
        "thumbnail": extract_thumbs(renderer),
    }


def extract_shelves_from_browse(data: dict[str, Any]) -> list[dict[str, Any]]:
    """Extract shelf titles and normalized items from a browse response."""
    shelves: list[dict[str, Any]] = []

    def walk(node: Any) -> None:
        if isinstance(node, list):
            for x in node:
                walk(x)
            return
        if not isinstance(node, dict):
            return

        if "musicCarouselShelfRenderer" in node:
            sh = node["musicCarouselShelfRenderer"]
            title = get_runs_text(
                sh.get("header", {}).get("musicCarouselShelfBasicHeaderRenderer", {}).get("title")
            )
            items = []
            for entry in sh.get("contents") or []:
                parsed = None
                if "musicTwoRowItemRenderer" in entry:
                    parsed = parse_two_row_item(entry["musicTwoRowItemRenderer"])
                elif "musicResponsiveListItemRenderer" in entry:
                    parsed = parse_responsive_item(entry["musicResponsiveListItemRenderer"])
                if parsed:
                    items.append(parsed)
            if title and items:
                shelves.append({"title": title, "items": items})
            return

        if "musicShelfRenderer" in node:
            sh = node["musicShelfRenderer"]
            title = get_runs_text(sh.get("title"))
            items = []
            for entry in sh.get("contents") or []:
                if "musicResponsiveListItemRenderer" in entry:
                    parsed = parse_responsive_item(entry["musicResponsiveListItemRenderer"])
                    if parsed:
                        items.append(parsed)
            if items:
                shelves.append({"title": title or "Songs", "items": items})
            return

        for v in node.values():
            walk(v)

    walk(data)
    return shelves


def parse_ytm_rs_home() -> dict[str, Any]:
    """Read local ytm-rs home.json & downloads.json when available as instant local cache."""
    home_file = YTM_RS_DIR / "home.json"
    dl_file = YTM_RS_DIR / "downloads.json"
    result: dict[str, Any] = {
        "listenAgain": [],
        "onRepeat": [],
        "mixes": [],
        "playlists": [],
        "shelves": [],
        "downloads": [],
        "source": "ytm-rs",
    }
    if dl_file.is_file():
        try:
            dl_data = json.loads(dl_file.read_text(encoding="utf-8"))
            for vid, info in dl_data.items():
                track = info.get("track") or {}
                artists = ", ".join(a.get("name", "") for a in (track.get("artists") or []) if a.get("name"))
                dur_sec = int((info.get("duration_ms") or 0) / 1000)
                dur_str = f"{dur_sec // 60}:{dur_sec % 60:02d}" if dur_sec > 0 else ""
                result["downloads"].append(
                    {
                        "type": "song",
                        "videoId": vid,
                        "playlistId": "",
                        "browseId": "",
                        "title": track.get("title") or vid,
                        "artist": artists or "Downloaded",
                        "duration": dur_str,
                        "durationSec": dur_sec,
                        "thumbnail": best_thumbnail(track.get("thumbs")),
                        "localPath": info.get("path", ""),
                    }
                )
        except Exception:
            pass

    if not home_file.is_file():
        return result

    try:
        data = json.loads(home_file.read_text(encoding="utf-8"))
    except Exception:
        return result

    for shelf in data.get("shelves") or []:
        title = shelf.get("title") or ""
        kind = shelf.get("kind") or {}
        items: list[dict[str, Any]] = []

        if "Cards" in kind:
            for card in kind["Cards"] or []:
                target = card.get("target") or {}
                thumb = best_thumbnail(card.get("thumbs"))
                subtitle = str(card.get("subtitle") or "").replace(" • ", " · ")
                if "Song" in target:
                    song = target["Song"]
                    artists = ", ".join(a.get("name", "") for a in (song.get("artists") or []) if a.get("name"))
                    items.append(
                        {
                            "type": "song",
                            "videoId": song.get("id", ""),
                            "playlistId": "",
                            "browseId": "",
                            "title": song.get("title") or card.get("title") or "",
                            "artist": artists or subtitle,
                            "duration": "",
                            "durationSec": 0,
                            "thumbnail": thumb or best_thumbnail(song.get("thumbs")),
                        }
                    )
                elif "Playlist" in target:
                    pl_id = str(target["Playlist"])
                    items.append(
                        {
                            "type": "playlist",
                            "videoId": "",
                            "playlistId": pl_id,
                            "browseId": pl_id if pl_id.startswith("VL") else f"VL{pl_id}",
                            "title": card.get("title") or "",
                            "artist": subtitle or "Playlist",
                            "duration": "",
                            "durationSec": 0,
                            "thumbnail": thumb,
                        }
                    )
                elif "Album" in target:
                    alb_id = str(target["Album"])
                    items.append(
                        {
                            "type": "album",
                            "videoId": "",
                            "playlistId": "",
                            "browseId": alb_id,
                            "title": card.get("title") or "",
                            "artist": subtitle or "Album",
                            "duration": "",
                            "durationSec": 0,
                            "thumbnail": thumb,
                        }
                    )
        elif "Songs" in kind:
            for song in kind["Songs"].get("tracks") or []:
                artists = ", ".join(a.get("name", "") for a in (song.get("artists") or []) if a.get("name"))
                items.append(
                    {
                        "type": "song",
                        "videoId": song.get("id", ""),
                        "playlistId": "",
                        "browseId": "",
                        "title": song.get("title") or "",
                        "artist": artists or "YouTube Music",
                        "duration": "",
                        "durationSec": 0,
                        "thumbnail": best_thumbnail(song.get("thumbs")),
                    }
                )

        if not items:
            continue

        low = title.lower()
        if "listen again" in low:
            result["listenAgain"].extend(items)
        elif "repeat" in low or "quick picks" in low:
            result["onRepeat"].extend(items)
        elif "mix" in low:
            result["mixes"].extend(items)
        elif any(it["type"] in ("playlist", "album") for it in items):
            result["playlists"].extend(items)
        result["shelves"].append({"title": title, "items": items})

    return result


def parse_account_menu(data: dict[str, Any]) -> dict[str, Any]:
    """Extract account name, handle, and avatar from account/account_menu response."""
    info = {"loggedIn": False, "name": "", "handle": "", "avatar": ""}

    def walk(node: Any) -> None:
        if info["loggedIn"]:
            return
        if isinstance(node, list):
            for x in node:
                walk(x)
            return
        if not isinstance(node, dict):
            return
        if "activeAccountHeaderRenderer" in node:
            hdr = node["activeAccountHeaderRenderer"]
            info["loggedIn"] = True
            info["name"] = get_runs_text(hdr.get("accountName"))
            info["handle"] = get_runs_text(hdr.get("channelHandle")) or get_runs_text(hdr.get("email"))
            info["avatar"] = best_thumbnail(hdr.get("accountPhoto", {}).get("thumbnails"))
            return
        for v in node.values():
            walk(v)

    walk(data)
    return info


def cmd_account() -> dict[str, Any]:
    """Return current auth & environment status."""
    cookies = load_cookies()
    acc = {"loggedIn": False, "name": "", "handle": "", "avatar": ""}
    if cookies:
        try:
            raw = innertube_post("account/account_menu", {}, cookies)
            acc = parse_account_menu(raw)
        except Exception as exc:
            acc["error"] = str(exc)
    acc["hasCookies"] = bool(cookies)
    acc["ytdlpPath"] = find_ytdlp() or ""
    acc["mpvPath"] = shutil.which("mpv") or ""
    acc["hasYtmRs"] = (YTM_RS_DIR / "home.json").is_file()
    return acc


def cmd_home() -> dict[str, Any]:
    """Fetch home shelves (Listen Again, Songs on Repeat, Mixes, Playlists) and account info."""
    cookies = load_cookies()
    listen_again: list[dict[str, Any]] = []
    on_repeat: list[dict[str, Any]] = []
    mixes: list[dict[str, Any]] = []
    playlists: list[dict[str, Any]] = []
    all_shelves: list[dict[str, Any]] = []
    account = {"loggedIn": False, "name": "", "handle": "", "avatar": ""}
    error = ""

    try:
        home_raw = innertube_post("browse", {"browseId": "FEmusic_home"}, cookies)
        all_shelves = extract_shelves_from_browse(home_raw)
        for sh in all_shelves:
            low = sh["title"].lower()
            if "listen again" in low:
                listen_again.extend(sh["items"])
            elif "repeat" in low or "quick picks" in low:
                on_repeat.extend(sh["items"])
            elif "mix" in low or "mixed for you" in low:
                mixes.extend(sh["items"])
            elif any(x["type"] in ("playlist", "album") for x in sh["items"]):
                playlists.extend(sh["items"])
    except (HTTPError, URLError, TimeoutError, OSError) as exc:
        error = str(exc)

    if cookies:
        try:
            acc_raw = innertube_post("account/account_menu", {}, cookies)
            account = parse_account_menu(acc_raw)
        except Exception:
            pass

        if account.get("loggedIn"):
            try:
                pl_raw = innertube_post("browse", {"browseId": "FEmusic_liked_playlists"}, cookies)
                for sh in extract_shelves_from_browse(pl_raw):
                    for item in sh["items"]:
                        if item.get("browseId") and not any(
                            p.get("browseId") == item.get("browseId") for p in playlists
                        ):
                            playlists.append(item)
            except Exception:
                pass

    # If user hasn't signed into cookies yet (or offline), supplement with ytm-rs local cache if present
    ytm_rs_data = parse_ytm_rs_home()
    if not listen_again and ytm_rs_data["listenAgain"]:
        listen_again = ytm_rs_data["listenAgain"]
    if not on_repeat and ytm_rs_data["onRepeat"]:
        on_repeat = ytm_rs_data["onRepeat"]
    if not mixes and ytm_rs_data["mixes"]:
        mixes = ytm_rs_data["mixes"]
    if not playlists and ytm_rs_data["playlists"]:
        playlists = ytm_rs_data["playlists"]

    # If guest mode returned shelves without explicit "Songs on repeat", use Quick picks / first song shelf
    if not on_repeat:
        for sh in all_shelves:
            songs = [it for it in sh["items"] if it["type"] == "song"]
            if songs:
                on_repeat = songs
                break
    if not on_repeat:
        on_repeat = [it for it in listen_again if it.get("type") == "song"] or ytm_rs_data["downloads"]

    if not listen_again and all_shelves:
        for sh in all_shelves:
            if sh["items"]:
                listen_again = sh["items"]
                break

    result = {
        "ok": True,
        "error": error,
        "account": account,
        "listenAgain": listen_again[:30],
        "onRepeat": on_repeat[:30],
        "mixes": mixes[:25],
        "playlists": playlists[:30],
        "downloads": ytm_rs_data["downloads"],
        "shelves": all_shelves[:10],
        "ytdlpAvailable": bool(find_ytdlp()),
        "mpvAvailable": bool(shutil.which("mpv")),
    }
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        HOME_CACHE_PATH.write_text(json.dumps(result), encoding="utf-8")
    except Exception:
        pass
    return result


def cmd_search(query: str, filter_name: str = "all") -> dict[str, Any]:
    """Search YouTube Music for songs, playlists, albums, or all."""
    if not query.strip():
        return {"ok": True, "items": []}
    payload: dict[str, Any] = {"query": query.strip()}
    param = SEARCH_PARAMS.get(filter_name)
    if param:
        payload["params"] = param

    raw = innertube_post("search", payload)
    items: list[dict[str, Any]] = []
    for sh in extract_shelves_from_browse(raw):
        items.extend(sh["items"])
    return {"ok": True, "query": query, "items": items[:40]}


def parse_watch_playlist_panel(data: dict[str, Any]) -> list[dict[str, Any]]:
    """Extract track list from Innertube next (Up Next / Radio) response."""
    tracks: list[dict[str, Any]] = []

    def walk(node: Any) -> None:
        if isinstance(node, list):
            for x in node:
                walk(x)
            return
        if not isinstance(node, dict):
            return
        if "playlistPanelVideoRenderer" in node:
            r = node["playlistPanelVideoRenderer"]
            vid = r.get("videoId") or r.get("navigationEndpoint", {}).get("watchEndpoint", {}).get("videoId") or ""
            title = get_runs_text(r.get("title"))
            artist_runs = r.get("longBylineText", {}).get("runs") or r.get("shortBylineText", {}).get("runs") or []
            artist, _, _ = clean_subtitle_parts(artist_runs)
            dur = get_runs_text(r.get("lengthText"))
            thumb = best_thumbnail(r.get("thumbnail", {}).get("thumbnails"))
            if vid and title:
                tracks.append(
                    {
                        "type": "song",
                        "videoId": vid,
                        "playlistId": "",
                        "browseId": "",
                        "title": title,
                        "artist": artist or "YouTube Music",
                        "duration": dur,
                        "durationSec": parse_duration_seconds(dur),
                        "thumbnail": thumb,
                    }
                )
            return
        for v in node.values():
            walk(v)

    walk(data)
    return tracks


def cmd_playlist(target_id: str) -> dict[str, Any]:
    """Fetch tracks inside a playlist, album, or radio mix."""
    target_id = target_id.strip()
    if target_id.startswith("RD"):
        raw = innertube_post("next", {"playlistId": target_id, "isAudioOnly": True})
        tracks = parse_watch_playlist_panel(raw)
        return {"ok": True, "id": target_id, "title": "Song Mix", "subtitle": f"{len(tracks)} tracks", "thumbnail": tracks[0]["thumbnail"] if tracks else "", "tracks": tracks}

    browse_id = target_id
    if not browse_id.startswith(("VL", "MPREb_", "FE", "UC")):
        browse_id = f"VL{target_id}"

    raw = innertube_post("browse", {"browseId": browse_id})
    header = raw.get("header", {})
    hdr_renderer = (
        header.get("musicDetailHeaderRenderer")
        or header.get("musicResponsiveHeaderRenderer")
        or {}
    )
    title = get_runs_text(hdr_renderer.get("title"))
    subtitle = get_runs_text(hdr_renderer.get("subtitle")) or get_runs_text(hdr_renderer.get("secondSubtitle"))
    thumb = extract_thumbs(hdr_renderer)

    tracks: list[dict[str, Any]] = []
    for sh in extract_shelves_from_browse(raw):
        for it in sh["items"]:
            if it.get("videoId"):
                if not it.get("thumbnail") and thumb:
                    it["thumbnail"] = thumb
                tracks.append(it)

    if not tracks and target_id.startswith("VL"):
        pl_id = target_id[2:]
        raw_next = innertube_post("next", {"playlistId": pl_id, "isAudioOnly": True})
        tracks = parse_watch_playlist_panel(raw_next)

    return {
        "ok": True,
        "id": target_id,
        "title": title or "Playlist",
        "subtitle": subtitle or f"{len(tracks)} tracks",
        "thumbnail": thumb or (tracks[0]["thumbnail"] if tracks else ""),
        "tracks": tracks,
    }


def cmd_next(video_id: str, playlist_id: str = "") -> dict[str, Any]:
    """Fetch Up Next radio queue for a track."""
    payload: dict[str, Any] = {"videoId": video_id, "isAudioOnly": True}
    if playlist_id:
        payload["playlistId"] = playlist_id
    else:
        payload["playlistId"] = f"RDAMVM{video_id}"
    raw = innertube_post("next", payload)
    tracks = parse_watch_playlist_panel(raw)
    return {"ok": True, "tracks": tracks}


def _load_stream_cache(video_id: str) -> str | None:
    if not STREAM_CACHE_PATH.is_file():
        return None
    try:
        cache = json.loads(STREAM_CACHE_PATH.read_text(encoding="utf-8"))
        entry = cache.get(video_id)
        if isinstance(entry, dict) and entry.get("url") and time.time() < float(entry.get("expiresAt", 0)):
            return str(entry["url"])
    except Exception:
        pass
    return None


def _save_stream_cache(video_id: str, url: str) -> None:
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        cache: dict[str, Any] = {}
        if STREAM_CACHE_PATH.is_file():
            try:
                cache = json.loads(STREAM_CACHE_PATH.read_text(encoding="utf-8"))
            except Exception:
                cache = {}
        now = time.time()
        cache = {k: v for k, v in cache.items() if isinstance(v, dict) and now < float(v.get("expiresAt", 0))}
        cache[video_id] = {"url": url, "expiresAt": now + 1800}
        STREAM_CACHE_PATH.write_text(json.dumps(cache), encoding="utf-8")
    except Exception:
        pass


def cmd_resolve(video_id: str) -> dict[str, Any]:
    """Resolve playable audio URL or local downloaded file path for a videoId."""
    dl_file = YTM_RS_DIR / "downloads.json"
    if dl_file.is_file():
        try:
            dl_data = json.loads(dl_file.read_text(encoding="utf-8"))
            entry = dl_data.get(video_id)
            if entry and entry.get("path") and Path(entry["path"]).is_file():
                return {"ok": True, "url": entry["path"], "local": True}
        except Exception:
            pass

    cached_url = _load_stream_cache(video_id)
    if cached_url:
        return {"ok": True, "url": cached_url, "local": False}

    ytdlp = find_ytdlp()
    if not ytdlp:
        return {"ok": False, "error": "yt-dlp not found. Install yt-dlp to stream YouTube Music."}

    watch_url = f"https://music.youtube.com/watch?v={video_id}"
    base_cmd = [
        ytdlp,
        "-f",
        "bestaudio[ext=m4a]/bestaudio/best",
        "-g",
        "--no-playlist",
        "--no-warnings",
        "--socket-timeout",
        "10",
    ]

    # Try fast cookie-less mobile/VR clients first (avoids slow EJS/web challenge when signed in)
    fast_cmd = base_cmd + ["--extractor-args", "youtube:player_client=android_vr,android_sdkless", watch_url]
    last_err = "Failed to extract audio stream"
    try:
        proc = subprocess.run(fast_cmd, capture_output=True, text=True, timeout=18)
        if proc.returncode == 0 and proc.stdout.strip():
            stream_url = proc.stdout.strip().splitlines()[0].strip()
            _save_stream_cache(video_id, stream_url)
            return {"ok": True, "url": stream_url, "local": False}
        if proc.stderr:
            last_err = proc.stderr.strip().splitlines()[-1]
    except subprocess.TimeoutExpired:
        last_err = "Stream lookup timed out"

    # Fallback with user cookies (for age-restricted/private tracks)
    if COOKIES_PATH.is_file():
        cookie_cmd = base_cmd + ["--cookies", str(COOKIES_PATH), watch_url]
        try:
            proc2 = subprocess.run(cookie_cmd, capture_output=True, text=True, timeout=20)
            if proc2.returncode == 0 and proc2.stdout.strip():
                stream_url = proc2.stdout.strip().splitlines()[0].strip()
                _save_stream_cache(video_id, stream_url)
                return {"ok": True, "url": stream_url, "local": False}
            if proc2.stderr:
                last_err = proc2.stderr.strip().splitlines()[-1]
        except subprocess.TimeoutExpired:
            last_err = "Cookie stream lookup timed out"

    return {"ok": False, "error": last_err}


def cmd_import_browser(browser: str) -> dict[str, Any]:
    """Export YouTube Music cookies from a local browser using yt-dlp."""
    ytdlp = find_ytdlp()
    if not ytdlp:
        return {"ok": False, "error": "yt-dlp not found; cannot extract browser cookies automatically."}
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    tmp_cookies = CACHE_DIR / "cookies.tmp.txt"
    cmd = [
        ytdlp,
        "--cookies-from-browser",
        browser.strip().lower(),
        "--cookies",
        str(tmp_cookies),
        "--skip-download",
        "--no-warnings",
        "--quiet",
        "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
    if not tmp_cookies.is_file():
        err = (proc.stderr or "Browser cookie import failed").strip().splitlines()
        return {"ok": False, "error": err[-1] if err else "Browser cookie import failed"}

    os.chmod(tmp_cookies, 0o600)
    tmp_cookies.replace(COOKIES_PATH)
    acc = cmd_account()
    return {"ok": True, "account": acc}


def cmd_save_cookies(raw_text: str) -> dict[str, Any]:
    """Save pasted Cookie header or Netscape cookies.txt into secured cache file."""
    raw_text = raw_text.strip()
    if not raw_text:
        return {"ok": False, "error": "Empty cookie input"}

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    if "# Netscape HTTP Cookie File" in raw_text or "\t" in raw_text:
        COOKIES_PATH.write_text(raw_text + "\n", encoding="utf-8")
    else:
        # Convert Cookie header (`k1=v1; k2=v2`) into Netscape cookies.txt
        if raw_text.lower().startswith("cookie:"):
            raw_text = raw_text.split(":", 1)[1].strip()
        lines = ["# Netscape HTTP Cookie File"]
        exp = str(int(time.time()) + 365 * 24 * 3600)
        for pair in raw_text.split(";"):
            pair = pair.strip()
            if "=" not in pair:
                continue
            name, val = pair.split("=", 1)
            name = name.strip()
            val = val.strip()
            secure = "TRUE" if name.startswith("__Secure-") else "FALSE"
            lines.append(f".youtube.com\tTRUE\t/\t{secure}\t{exp}\t{name}\t{val}")
        COOKIES_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")

    os.chmod(COOKIES_PATH, 0o600)
    acc = cmd_account()
    return {"ok": True, "account": acc}


def cmd_logout() -> dict[str, Any]:
    """Remove saved YouTube Music cookies."""
    if COOKIES_PATH.is_file():
        COOKIES_PATH.unlink()
    return {"ok": True, "account": cmd_account()}


def main() -> int:
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "Missing command"}))
        return 1

    cmd = sys.argv[1]
    try:
        if cmd == "home":
            out = cmd_home()
        elif cmd == "account":
            out = cmd_account()
        elif cmd == "search":
            q = sys.argv[2] if len(sys.argv) > 2 else ""
            filt = sys.argv[3] if len(sys.argv) > 3 else "all"
            out = cmd_search(q, filt)
        elif cmd == "playlist":
            pid = sys.argv[2] if len(sys.argv) > 2 else ""
            out = cmd_playlist(pid)
        elif cmd == "next":
            vid = sys.argv[2] if len(sys.argv) > 2 else ""
            pid = sys.argv[3] if len(sys.argv) > 3 else ""
            out = cmd_next(vid, pid)
        elif cmd == "resolve":
            vid = sys.argv[2] if len(sys.argv) > 2 else ""
            out = cmd_resolve(vid)
        elif cmd == "import-browser":
            browser = sys.argv[2] if len(sys.argv) > 2 else "firefox"
            out = cmd_import_browser(browser)
        elif cmd == "save-cookies":
            raw = sys.stdin.read()
            out = cmd_save_cookies(raw)
        elif cmd == "logout":
            out = cmd_logout()
        else:
            out = {"ok": False, "error": f"Unknown command: {cmd}"}
    except Exception as exc:
        out = {"ok": False, "error": str(exc)}

    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
