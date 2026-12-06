"""Marvelous Designer plug-in using its Windows GUI message loop."""

import ctypes
from ctypes import wintypes
import json
import socket
import sys
import time
import traceback
import types
from pathlib import Path


TIMER_INTERVAL_MS = 20
CLIENT_IDLE_TIMEOUT = 5
MAX_REQUEST_BYTES = 8 * 1024 * 1024
STATE_KEY = "_md_responsive_listener_state"
TIMER_CALLBACK = ctypes.WINFUNCTYPE(
    None, wintypes.HWND, wintypes.UINT, ctypes.c_size_t, wintypes.DWORD
)
user32 = ctypes.WinDLL("user32", use_last_error=True)
user32.SetTimer.argtypes = (
    wintypes.HWND, ctypes.c_size_t, wintypes.UINT, TIMER_CALLBACK
)
user32.SetTimer.restype = ctypes.c_size_t
user32.KillTimer.argtypes = (wintypes.HWND, ctypes.c_size_t)
user32.KillTimer.restype = wintypes.BOOL


class Listener:
    def __init__(self, upstream):
        self.upstream = upstream
        self.server = socket.socket()
        self.client = None
        self.stopped = False
        self.shutdown_requested = False
        self.running_callback = False
        self.callback = TIMER_CALLBACK(self.tick)
        try:
            self.server.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            self.server.bind((upstream.HOST, upstream.PORT))
            self.server.listen(4)
            self.server.setblocking(False)
            self.timer = user32.SetTimer(None, 0, TIMER_INTERVAL_MS, self.callback)
            if not self.timer:
                raise ctypes.WinError(ctypes.get_last_error())
        except BaseException:
            self.server.close()
            raise

    def close_client(self):
        self.client.close()
        self.client = None

    def stop(self):
        user32.KillTimer(None, self.timer)
        if self.client is not None:
            self.close_client()
        self.server.close()
        # Keep the ctypes callback alive even if a WM_TIMER message was queued.
        self.stopped = True

    def tick(self, _window, _message, _timer, _timestamp):
        if self.running_callback or self.stopped:
            return
        self.running_callback = True
        try:
            self.poll()
        except BlockingIOError:
            pass
        except OSError:
            if self.client is not None:
                self.close_client()
        except Exception:
            traceback.print_exc()
            if self.client is not None:
                self.close_client()
        finally:
            if self.shutdown_requested and self.client is None:
                self.stop()
            self.running_callback = False

    def poll(self):
        if self.client is None:
            self.client, _address = self.server.accept()
            self.client.setblocking(False)
            self.request = bytearray()
            self.response = None
            self.sent = 0
            self.deadline = time.monotonic() + CLIENT_IDLE_TIMEOUT
        if time.monotonic() >= self.deadline:
            self.close_client()
            return
        if self.response is None:
            chunk = self.client.recv(65536)
            if not chunk:
                self.close_client()
                return
            self.deadline = time.monotonic() + CLIENT_IDLE_TIMEOUT
            self.request.extend(chunk)
            if len(self.request) > MAX_REQUEST_BYTES:
                self.close_client()
                return
            if b"\n" not in chunk:
                return
            line, _newline, _rest = self.request.partition(b"\n")
            response = self.handle(line)
            self.response = (json.dumps(response) + "\n").encode("utf-8")
            self.deadline = time.monotonic() + CLIENT_IDLE_TIMEOUT
        sent = self.client.send(memoryview(self.response)[self.sent:self.sent + 65536])
        if not sent:
            self.close_client()
            return
        self.sent += sent
        self.deadline = time.monotonic() + CLIENT_IDLE_TIMEOUT
        if self.sent == len(self.response):
            self.close_client()

    def handle(self, line):
        request_id = None
        try:
            request = json.loads(line)
            request_id = request.get("id")
            method = request.get("method")
            if method == "shutdown":
                self.shutdown_requested = True
                return {"id": request_id, "result": {"bye": True}}
            handler = self.upstream.HANDLERS.get(method)
            if handler is None:
                return {"id": request_id, "error": f"unknown method: {method}"}
            return {"id": request_id, "result": handler(request.get("params") or {})}
        except Exception:
            return {"id": request_id, "error": traceback.format_exc()}


def start():
    state = sys.modules.setdefault(STATE_KEY, types.ModuleType(STATE_KEY))
    if getattr(state, "listener", None) and not state.listener.stopped:
        print("[md-mcp] responsive listener already running")
        return

    addon_dir = str(Path.home() / "marvelous-designer-mcp" / "md_addon")
    sys.path.insert(0, addon_dir)
    try:
        import md_listener
    finally:
        sys.path.remove(addon_dir)

    listener = Listener(md_listener)
    # Preserve stopped callbacks across restarts in case Windows queued a timer message.
    if not hasattr(state, "listeners"):
        state.listeners = []
    state.listeners.append(listener)
    state.listener = listener
    print(f"[md-mcp] responsive listener on {md_listener.HOST}:{md_listener.PORT}")


start()
