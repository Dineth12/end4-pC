#!/usr/bin/env python3
"""Interactive browser-window Google Sign-In for YouTube Music.

Opens a dedicated browser window to Google Sign-In, waits until authentication
completes on https://music.youtube.com/, persists the resulting session cookies
to ~/.local/state/quickshell/ytmusic/session.txt (0600), and closes cleanly.
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")) / "quickshell" / "ytmusic"
SESSION_PATH = STATE_DIR / "session.txt"
WEB_PROFILE_DIR = STATE_DIR / "webprofile"
LOGIN_URL = (
    "https://accounts.google.com/ServiceLogin"
    "?service=youtube&uilel=3&passive=true"
    "&continue=https%3A%2F%2Fmusic.youtube.com%2F"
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
        if not name:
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


def login_qtwebengine(fresh: bool) -> dict | None:
    """Run sign-in via PyQt6 or PySide6 QtWebEngineWidgets."""
    qt_mod = None
    for candidate in ("PyQt6", "PySide6"):
        try:
            __import__(f"{candidate}.QtWebEngineWidgets")
            qt_mod = candidate
            break
        except Exception:
            continue
    if not qt_mod:
        return None

    if qt_mod == "PyQt6":
        from PyQt6.QtCore import QTimer, QUrl
        from PyQt6.QtWidgets import QApplication
        from PyQt6.QtWebEngineCore import QWebEnginePage, QWebEngineProfile
        from PyQt6.QtWebEngineWidgets import QWebEngineView
    else:
        from PySide6.QtCore import QTimer, QUrl
        from PySide6.QtWidgets import QApplication
        from PySide6.QtWebEngineCore import QWebEnginePage, QWebEngineProfile
        from PySide6.QtWebEngineWidgets import QWebEngineView

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    WEB_PROFILE_DIR.mkdir(parents=True, exist_ok=True)

    app = QApplication(["ytmusic-login"])
    app.setApplicationName("YouTube Music Sign In")

    profile = QWebEngineProfile("ytmusic", app)
    profile.setPersistentStoragePath(str(WEB_PROFILE_DIR))
    profile.setPersistentCookiesPolicy(QWebEngineProfile.PersistentCookiesPolicy.ForcePersistentCookies)
    profile.setHttpUserAgent(CHROME_UA)

    captured: dict[tuple[str, str, str], dict] = {}
    state = {"done": False, "on_ytm": False}

    cookie_store = profile.cookieStore()
    if fresh:
        cookie_store.deleteAllCookies()

    def on_cookie_added(qcookie) -> None:
        domain = qcookie.domain()
        path = qcookie.path() or "/"
        name = bytes(qcookie.name()).decode("utf-8", errors="ignore")
        value = bytes(qcookie.value()).decode("utf-8", errors="ignore")
        if "youtube.com" not in domain and "google.com" not in domain:
            return
        exp_dt = qcookie.expirationDate()
        exp = int(exp_dt.toSecsSinceEpoch()) if exp_dt.isValid() else 0
        captured[(domain, path, name)] = {
            "domain": domain,
            "path": path,
            "name": name,
            "value": value,
            "secure": bool(qcookie.isSecure()),
            "expires": exp,
        }

    cookie_store.cookieAdded.connect(on_cookie_added)
    cookie_store.loadAllCookies()

    view = QWebEngineView()
    view.setPage(QWebEnginePage(profile, view))
    view.setWindowTitle("Sign in to YouTube Music")
    view.resize(480, 700)

    def try_finish() -> None:
        if state["done"] or not state["on_ytm"]:
            return
        items = list(captured.values())
        if has_yt_auth(items):
            state["done"] = True
            write_netscape_cookies(items)
            QTimer.singleShot(400, app.quit)

    def on_url_changed(qurl) -> None:
        host = (qurl.host() or "").lower()
        state["on_ytm"] = host == "music.youtube.com"
        try_finish()

    view.urlChanged.connect(on_url_changed)

    poll = QTimer()
    poll.setInterval(400)
    poll.timeout.connect(try_finish)
    poll.start()

    view.load(QUrl(LOGIN_URL))
    view.show()
    app.exec()

    if state["done"]:
        return {"ok": True}
    return {"ok": False, "cancelled": True, "error": "Sign-in window closed before completing login"}


def login_webkit(fresh: bool) -> dict | None:
    """Fallback sign-in via PyGObject WebKit 6.0 / WebKit2 4.1."""
    try:
        import gi
    except Exception:
        return None

    is_v6 = False
    try:
        gi.require_version("WebKit", "6.0")
        gi.require_version("Gtk", "4.0")
        from gi.repository import GLib, Gtk, WebKit
        is_v6 = True
    except Exception:
        try:
            gi.require_version("WebKit2", "4.1")
            gi.require_version("Gtk", "3.0")
            from gi.repository import GLib, Gtk, WebKit2 as WebKit
        except Exception:
            return None

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    result = {"ok": False, "cancelled": True, "error": "Sign-in window closed before completing login"}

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
            webview.load_uri(LOGIN_URL)
            win.present()

        app.connect("activate", on_activate)
        app.run(None)
        return result

    # WebKit2 4.1 (GTK3)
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
    webview.load_uri(LOGIN_URL)
    win.show_all()
    Gtk.main()
    return result


def login_chrome_app(fresh: bool) -> dict | None:
    """Fallback using system Chromium/Chrome --app with isolated basic-store profile."""
    browser = None
    for cand in ("google-chrome-stable", "google-chrome", "chromium", "brave", "vivaldi-stable"):
        found = shutil.which(cand)
        if found:
            browser = found
            break
    if not browser:
        return None

    profile_dir = STATE_DIR / "chrome-login-profile"
    if fresh and profile_dir.exists():
        shutil.rmtree(profile_dir, ignore_errors=True)
    profile_dir.mkdir(parents=True, exist_ok=True)
    cookies_db = profile_dir / "Default" / "Cookies"

    proc = subprocess.Popen(
        [
            browser,
            f"--user-data-dir={profile_dir}",
            "--password-store=basic",
            f"--app={LOGIN_URL}",
            "--window-size=480,700",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    def read_db_cookies() -> list[dict]:
        if not cookies_db.is_file():
            return []
        try:
            conn = sqlite3.connect(f"file:{cookies_db}?mode=ro", uri=True)
            rows = conn.execute(
                "SELECT host_key, path, is_secure, expires_utc, name, value FROM cookies "
                "WHERE host_key LIKE '%youtube.com%' OR host_key LIKE '%google.com%'"
            ).fetchall()
            conn.close()
            out = []
            for host, path, sec, exp_utc, name, val in rows:
                exp = int(exp_utc / 1_000_000 - 11644473600) if exp_utc else 0
                out.append({
                    "domain": host,
                    "path": path or "/",
                    "secure": bool(sec),
                    "expires": max(0, exp),
                    "name": name,
                    "value": val,
                })
            return out
        except Exception:
            return []

    try:
        while proc.poll() is None:
            time.sleep(0.8)
            items = read_db_cookies()
            if has_yt_auth(items):
                write_netscape_cookies(items)
                proc.terminate()
                return {"ok": True}
        items = read_db_cookies()
        if has_yt_auth(items):
            write_netscape_cookies(items)
            return {"ok": True}
        return {"ok": False, "cancelled": True, "error": "Sign-in window closed before completing login"}
    finally:
        if proc.poll() is None:
            proc.terminate()


def main() -> int:
    fresh = "--fresh" in sys.argv
    res = login_qtwebengine(fresh)
    if res is None:
        res = login_webkit(fresh)
    if res is None:
        res = login_chrome_app(fresh)
    if res is None:
        res = {"ok": False, "error": "No supported browser/WebView runtime found for Google sign-in."}
    print(json.dumps(res, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
