#!/usr/bin/env python3
"""Interactive browser-window Google Sign-In for YouTube Music.

Opens a standalone window in the user's installed browser (Google Chrome /
Chromium / Brave / Vivaldi in --app mode, with WebKitGTK fallback), waits
until authentication completes on https://music.youtube.com/, persists the
session permanently to ~/.local/state/quickshell/ytmusic/session.txt (0600),
and closes cleanly.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")) / "quickshell" / "ytmusic"
SESSION_PATH = STATE_DIR / "session.txt"
WEB_PROFILE_DIR = STATE_DIR / "webprofile"
CHROME_PROFILE_DIR = STATE_DIR / "chrome-login-profile"

LOGIN_URL = (
    "https://accounts.google.com/ServiceLogin"
    "?service=youtube&uilel=3&passive=true"
    "&continue=https%3A%2F%2Fmusic.youtube.com%2F"
)
SWITCH_URL = (
    "https://accounts.google.com/AccountChooser"
    "?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F"
)
CHROME_UA = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
AUTH_COOKIE_NAMES = {"SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"}


def write_netscape_cookies(cookies: list[dict]) -> None:
    """Write cookies list ({domain, path, secure, expires, name, value}) to SESSION_PATH."""
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    default_exp = int(time.time()) + 365 * 24 * 3600
    lines = ["# Netscape HTTP Cookie File"]
    seen: set[tuple[str, str, str]] = set()
    for c in cookies:
        domain = str(c.get("domain") or ".youtube.com")
        if "youtube.com" not in domain and "google.com" not in domain:
            continue
        name = str(c.get("name") or "")
        value = str(c.get("value") or "")
        if not name or not value:
            continue
        path = str(c.get("path") or "/")
        key = (domain, path, name)
        if key in seen:
            continue
        seen.add(key)
        include_sub = "TRUE" if domain.startswith(".") else "FALSE"
        secure = "TRUE" if c.get("secure") else "FALSE"
        exp = int(c.get("expires") or 0)
        if exp <= 0:
            exp = default_exp
        lines.append(f"{domain}\t{include_sub}\t{path}\t{secure}\t{exp}\t{name}\t{value}")

    SESSION_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(SESSION_PATH, 0o600)


def has_yt_auth(cookies: list[dict]) -> bool:
    """Return True if captured cookies contain YouTube Music SAPISID auth."""
    for c in cookies:
        domain = str(c.get("domain") or "")
        if "youtube.com" in domain and c.get("name") in AUTH_COOKIE_NAMES and c.get("value"):
            return True
    return False


def auth_signature(cookies: list[dict]) -> tuple[tuple[str, str], ...]:
    """Return a stable signature of current YouTube auth cookies to detect account switches."""
    pairs = [
        (str(c.get("name") or ""), str(c.get("value") or ""))
        for c in cookies
        if "youtube.com" in str(c.get("domain") or "") and c.get("name") in AUTH_COOKIE_NAMES and c.get("value")
    ]
    return tuple(sorted(set(pairs)))


def _decrypt_chrome_v10(encrypted_value: bytes, meta_version: int) -> str:
    """Decrypt Chrome Linux --password-store=basic v10 cookie bytes."""
    if not encrypted_value or len(encrypted_value) < 4:
        return ""
    if encrypted_value[:3] not in (b"v10", b"v11"):
        return encrypted_value.decode("utf-8", errors="ignore")

    ciphertext = encrypted_value[3:]
    keys = [
        hashlib.pbkdf2_hmac("sha1", b"peanuts", b"saltysalt", 1, 16),
        hashlib.pbkdf2_hmac("sha1", b"", b"saltysalt", 1, 16),
    ]
    iv = b" " * 16

    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
        from cryptography.hazmat.primitives import padding as sym_padding

        def aes_dec(key: bytes, data: bytes) -> bytes:
            dec = Cipher(algorithms.AES(key), modes.CBC(iv)).decryptor()
            padded = dec.update(data) + dec.finalize()
            unpadder = sym_padding.PKCS7(128).unpadder()
            return unpadder.update(padded) + unpadder.finalize()
    except Exception:
        try:
            from Cryptodome.Cipher import AES
            from Cryptodome.Util.Padding import unpad

            def aes_dec(key: bytes, data: bytes) -> bytes:
                return unpad(AES.new(key, AES.MODE_CBC, iv).decrypt(data), 16)
        except Exception:
            return ""

    for key in keys:
        try:
            plain = aes_dec(key, ciphertext)
            if meta_version >= 24 and len(plain) > 32:
                plain = plain[32:]
            return plain.decode("utf-8")
        except Exception:
            continue
    return ""


def _read_chrome_cookies_db(cookies_db: Path) -> list[dict]:
    """Safely copy Chrome Cookies SQLite + WAL and extract decrypted YouTube/Google cookies."""
    if not cookies_db.is_file():
        return []
    tmpdir = Path(tempfile.mkdtemp(prefix="qs-ytm-db-"))
    try:
        tmp_db = tmpdir / "Cookies"
        shutil.copy2(cookies_db, tmp_db)
        for suffix in ("-wal", "-shm", "-journal"):
            sidecar = Path(str(cookies_db) + suffix)
            if sidecar.is_file():
                shutil.copy2(sidecar, Path(str(tmp_db) + suffix))

        conn = sqlite3.connect(str(tmp_db))
        meta_version = 0
        try:
            row = conn.execute("SELECT value FROM meta WHERE key = 'version'").fetchone()
            if row and row[0]:
                meta_version = int(row[0])
        except Exception:
            pass

        rows = conn.execute(
            "SELECT host_key, path, is_secure, expires_utc, name, value, encrypted_value "
            "FROM cookies WHERE host_key LIKE '%youtube.com%' OR host_key LIKE '%google.com%'"
        ).fetchall()
        conn.close()

        out: list[dict] = []
        for host, path, sec, exp_utc, name, val, enc_val in rows:
            cookie_val = val or ""
            if not cookie_val and enc_val:
                cookie_val = _decrypt_chrome_v10(bytes(enc_val), meta_version)
            if not cookie_val:
                continue
            exp = int(exp_utc / 1_000_000 - 11644473600) if exp_utc else 0
            out.append({
                "domain": host,
                "path": path or "/",
                "secure": bool(sec),
                "expires": max(0, exp),
                "name": name,
                "value": cookie_val,
            })
        return out
    except Exception:
        return []
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def login_chrome_app(fresh: bool) -> dict | None:
    """Sign in using real Chrome/Chromium/Brave/Vivaldi in --app window mode."""
    browser = None
    for cand in ("google-chrome-stable", "google-chrome", "chromium", "brave", "vivaldi-stable", "microsoft-edge-stable"):
        found = shutil.which(cand)
        if found:
            browser = found
            break
    if not browser:
        return None

    CHROME_PROFILE_DIR.mkdir(parents=True, exist_ok=True)
    cookies_db = CHROME_PROFILE_DIR / "Default" / "Cookies"
    prev_sig = auth_signature(_read_chrome_cookies_db(cookies_db))
    target_url = SWITCH_URL if fresh else LOGIN_URL

    proc = subprocess.Popen(
        [
            browser,
            f"--user-data-dir={CHROME_PROFILE_DIR}",
            "--password-store=basic",
            "--no-first-run",
            "--no-default-browser-check",
            f"--app={target_url}",
            "--window-size=500,720",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    try:
        while proc.poll() is None:
            time.sleep(0.8)
            items = _read_chrome_cookies_db(cookies_db)
            if has_yt_auth(items):
                cur_sig = auth_signature(items)
                if not fresh or cur_sig != prev_sig:
                    # Brief settle so Chrome finishes writing final redirect cookies
                    time.sleep(0.8)
                    items = _read_chrome_cookies_db(cookies_db)
                    write_netscape_cookies(items)
                    proc.terminate()
                    return {"ok": True}

        items = _read_chrome_cookies_db(cookies_db)
        if has_yt_auth(items) and (not fresh or auth_signature(items) != prev_sig):
            write_netscape_cookies(items)
            return {"ok": True}
        return {"ok": False, "cancelled": True, "error": "Sign-in window closed before completing login"}
    finally:
        if proc.poll() is None:
            proc.terminate()


def login_webkit(fresh: bool) -> dict | None:
    """Fallback sign-in via PyGObject WebKit 6.0 / WebKit2 4.1 (no Chromium browser found)."""
    try:
        import gi
    except Exception:
        return None

    is_v6 = False
    try:
        gi.require_version("WebKit", "6.0")
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk, WebKit
        is_v6 = True
    except Exception:
        try:
            gi.require_version("WebKit2", "4.1")
            gi.require_version("Gtk", "3.0")
            from gi.repository import Gtk, WebKit2 as WebKit
        except Exception:
            return None

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    result = {"ok": False, "cancelled": True, "error": "Sign-in window closed before completing login"}
    target_url = SWITCH_URL if fresh else LOGIN_URL

    if is_v6:
        app = Gtk.Application(application_id="dev.quickshell.ytmusic.login")

        def on_activate(gtk_app):
            session = WebKit.NetworkSession.new(str(WEB_PROFILE_DIR), str(WEB_PROFILE_DIR / "cache"))
            cm = session.get_cookie_manager()
            if fresh:
                session.get_website_data_manager().clear(WebKit.WebsiteDataTypes.COOKIES, 0, None, None, None)

            webview = WebKit.WebView(network_session=session)
            webview.get_settings().set_user_agent(CHROME_UA)

            win = Gtk.ApplicationWindow(application=gtk_app, title="Sign in to YouTube Music")
            win.set_default_size(480, 700)
            win.set_child(webview)

            def on_cookies_ready(manager, res):
                try:
                    soup_cookies = manager.get_cookies_finish(res)
                except Exception:
                    return
                items = []
                for sc in soup_cookies:
                    exp_dt = sc.get_expires()
                    items.append({
                        "domain": sc.get_domain() or ".youtube.com",
                        "path": sc.get_path() or "/",
                        "name": sc.get_name(),
                        "value": sc.get_value(),
                        "secure": bool(sc.get_secure()),
                        "expires": int(exp_dt.to_unix()) if exp_dt else 0,
                    })
                if has_yt_auth(items):
                    write_netscape_cookies(items)
                    result.clear()
                    result.update({"ok": True})
                    win.close()

            def on_load_changed(wv, event):
                uri = (wv.get_uri() or "").lower()
                if event == WebKit.LoadEvent.FINISHED and uri.startswith("https://music.youtube.com"):
                    cm.get_cookies("https://music.youtube.com", None, on_cookies_ready)

            webview.connect("load-changed", on_load_changed)
            webview.load_uri(target_url)
            win.present()

        app.connect("activate", on_activate)
        app.run(None)
        return result

    ctx = WebKit.WebContext.new_with_website_data_manager(
        WebKit.WebsiteDataManager(base_data_directory=str(WEB_PROFILE_DIR))
    )
    cm = ctx.get_cookie_manager()
    webview = WebKit.WebView.new_with_context(ctx)
    webview.get_settings().set_user_agent(CHROME_UA)

    win = Gtk.Window(title="Sign in to YouTube Music")
    win.set_default_size(480, 700)
    win.add(webview)

    def on_cookies_ready(manager, res):
        try:
            soup_cookies = manager.get_cookies_finish(res)
        except Exception:
            return
        items = []
        for sc in soup_cookies:
            exp = sc.get_expires()
            items.append({
                "domain": sc.get_domain() or ".youtube.com",
                "path": sc.get_path() or "/",
                "name": sc.get_name(),
                "value": sc.get_value(),
                "secure": bool(sc.get_secure()),
                "expires": int(exp.to_unix()) if exp else 0,
            })
        if has_yt_auth(items):
            write_netscape_cookies(items)
            result.clear()
            result.update({"ok": True})
            Gtk.main_quit()

    def on_load_changed(wv, event):
        uri = (wv.get_uri() or "").lower()
        if event == WebKit.LoadEvent.FINISHED and uri.startswith("https://music.youtube.com"):
            cm.get_cookies("https://music.youtube.com", None, on_cookies_ready)

    webview.connect("load-changed", on_load_changed)
    win.connect("destroy", lambda *_: Gtk.main_quit())
    webview.load_uri(target_url)
    win.show_all()
    Gtk.main()
    return result


def main() -> int:
    fresh = "--fresh" in sys.argv
    res = login_chrome_app(fresh)
    if res is None:
        res = login_webkit(fresh)
    if res is None:
        res = {"ok": False, "error": "No supported browser (Chrome/Chromium/Brave/WebKitGTK) found for Google sign-in."}
    print(json.dumps(res, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
