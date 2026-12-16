#!/usr/bin/env python3
"""Persistent mpv JSON-IPC bridge for Quickshell YouTube Music playback."""

from __future__ import annotations

import json
import os
import select
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path


def emit(payload: dict) -> None:
    """Write a single JSON event line to stdout and flush."""
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


class MpvBridge:
    """Manage an idle audio-only mpv subprocess and relay commands/state."""

    def __init__(self) -> None:
        self.tmpdir = tempfile.mkdtemp(prefix="qs-ytm-")
        self.sock_path = str(Path(self.tmpdir) / "mpv.sock")
        self.proc: subprocess.Popen | None = None
        self.sock: socket.socket | None = None
        self.sock_lock = threading.Lock()
        self.running = True
        self.req_id = 1
        self.loading = False
        self.has_track = False
        self.last_pos = 0.0
        self.last_dur = 0.0
        self.last_playing = False
        self.last_volume = 1.0

    def start(self) -> None:
        self.proc = subprocess.Popen(
            [
                "mpv",
                "--no-video",
                "--idle=yes",
                "--audio-display=no",
                "--really-quiet",
                "--ytdl=no",
                f"--input-ipc-server={self.sock_path}",
            ],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        for _ in range(50):
            if os.path.exists(self.sock_path):
                break
            time.sleep(0.05)

        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(self.sock_path)
        self.sock.setblocking(False)
        emit({"event": "ready"})

    def send_mpv(self, command: list) -> None:
        if not self.sock:
            return
        with self.sock_lock:
            msg = json.dumps({"command": command, "request_id": self.req_id}) + "\n"
            self.req_id += 1
            try:
                self.sock.sendall(msg.encode("utf-8"))
            except OSError as exc:
                emit({"event": "error", "msg": str(exc)})

    def reader_loop(self) -> None:
        buf = b""
        while self.running and self.sock:
            try:
                rlist, _, _ = select.select([self.sock], [], [], 0.2)
                if not rlist:
                    continue
                chunk = self.sock.recv(4096)
                if not chunk:
                    break
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    if not line.strip():
                        continue
                    try:
                        msg = json.loads(line.decode("utf-8", errors="ignore"))
                    except json.JSONDecodeError:
                        continue
                    self.handle_mpv_msg(msg)
            except Exception:
                break

    def handle_mpv_msg(self, msg: dict) -> None:
        ev = msg.get("event")
        if ev == "end-file":
            reason = msg.get("reason")
            if reason == "eof" and self.has_track:
                self.has_track = False
                self.last_playing = False
                emit({"event": "eof"})
            elif reason == "error":
                emit({"event": "error", "msg": msg.get("file_error", "Playback error")})
            return

        if ev == "property-change":
            name = msg.get("name")
            data = msg.get("data")
            if name == "time-pos" and isinstance(data, (int, float)):
                self.last_pos = max(0.0, float(data))
            elif name == "duration" and isinstance(data, (int, float)):
                self.last_dur = max(0.0, float(data))
            elif name == "pause" and isinstance(data, bool):
                self.last_playing = (not data) and self.has_track
            elif name == "volume" and isinstance(data, (int, float)):
                self.last_volume = max(0.0, min(1.0, float(data) / 100.0))
            elif name == "idle-active" and data is True:
                self.last_playing = False
            self.emit_state()

    def emit_state(self) -> None:
        emit(
            {
                "event": "state",
                "playing": self.last_playing,
                "pos": self.last_pos,
                "dur": self.last_dur,
                "volume": self.last_volume,
            }
        )

    def observe_properties(self) -> None:
        for idx, prop in enumerate(("time-pos", "duration", "pause", "volume", "idle-active"), start=1):
            self.send_mpv(["observe_property", idx, prop])

    def handle_cmd(self, cmd_obj: dict) -> None:
        cmd = cmd_obj.get("cmd")
        if cmd == "load":
            url = str(cmd_obj.get("url", ""))
            vol = float(cmd_obj.get("volume", self.last_volume))
            if not url:
                return
            self.has_track = True
            self.last_pos = 0.0
            self.last_dur = 0.0
            self.last_playing = True
            self.send_mpv(["set_property", "volume", max(0.0, min(100.0, vol * 100.0))])
            self.send_mpv(["set_property", "pause", False])
            self.send_mpv(["loadfile", url, "replace"])
            self.emit_state()
        elif cmd == "pause":
            self.send_mpv(["set_property", "pause", True])
        elif cmd == "resume":
            self.send_mpv(["set_property", "pause", False])
        elif cmd == "toggle":
            self.send_mpv(["cycle", "pause"])
        elif cmd == "seek":
            pos = max(0.0, float(cmd_obj.get("pos", 0.0)))
            self.send_mpv(["seek", pos, "absolute"])
        elif cmd == "volume":
            val = max(0.0, min(1.0, float(cmd_obj.get("val", 1.0))))
            self.last_volume = val
            self.send_mpv(["set_property", "volume", val * 100.0])
        elif cmd == "stop":
            self.has_track = False
            self.last_playing = False
            self.last_pos = 0.0
            self.send_mpv(["stop"])
            self.emit_state()
        elif cmd == "quit":
            self.running = False

    def cleanup(self) -> None:
        self.running = False
        if self.sock:
            try:
                self.sock.close()
            except Exception:
                pass
        if self.proc:
            try:
                self.proc.terminate()
                self.proc.wait(timeout=2)
            except Exception:
                try:
                    self.proc.kill()
                except Exception:
                    pass
        try:
            if os.path.exists(self.sock_path):
                os.unlink(self.sock_path)
            os.rmdir(self.tmpdir)
        except Exception:
            pass


def main() -> int:
    bridge = MpvBridge()

    def handle_sig(_signum, _frame):
        bridge.running = False

    signal.signal(signal.SIGTERM, handle_sig)
    signal.signal(signal.SIGINT, handle_sig)

    try:
        bridge.start()
        bridge.observe_properties()
        t = threading.Thread(target=bridge.reader_loop, daemon=True)
        t.start()

        while bridge.running:
            line = sys.stdin.readline()
            if not line or not bridge.running:
                break
            line = line.strip()
            if not line:
                continue
            try:
                cmd_obj = json.loads(line)
                bridge.handle_cmd(cmd_obj)
            except Exception as exc:
                emit({"event": "error", "msg": str(exc)})
    except Exception as exc:
        emit({"event": "error", "msg": str(exc)})
    finally:
        bridge.cleanup()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
