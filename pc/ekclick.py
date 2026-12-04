# -*- coding: utf-8 -*-
"""
EkClick PC - iPhone dokunma kaydedici / oynatici (jailbreak gerektirmez).

Calisma sekli:
  * iPhone'a WebDriverAgent (WDA.ipa) Sideloadly ile kurulur.
  * Bu program go-ios (ios.exe) ile telefona baglanir, WDA'yi baslatir,
    8100 (komut) ve 9100 (canli ekran) portlarini bilgisayara yonlendirir.
  * Tarayicida acilan sayfada telefon ekrani gorunur; fareyle yapilan
    dokunuslar telefona gonderilir ve kaydedilir, sonra ayni sekilde oynatilir.

Sadece Python standart kutuphanesi kullanir.
"""

import json
import os
import socket
import subprocess
import sys
import threading
import time
import traceback
import urllib.error
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

APP_NAME = "EkClick"
VERSION = "1.0.0"

if getattr(sys, "frozen", False):
    BASE = os.path.dirname(os.path.abspath(sys.executable))
    RES = getattr(sys, "_MEIPASS", BASE)
else:
    BASE = os.path.dirname(os.path.abspath(__file__))
    RES = BASE

IS_WIN = os.name == "nt"
IOS = os.environ.get("EKCLICK_IOS") or os.path.join(BASE, "ios.exe" if IS_WIN else "ios")
DATA = os.path.join(BASE, "EkClick-veri")
MACRO_FILE = os.path.join(DATA, "kayitlar.json")
WDA_URL = os.environ.get("EKCLICK_WDA", "http://127.0.0.1:8100").rstrip("/")
MJPEG_PORT = int(os.environ.get("EKCLICK_MJPEG_PORT", "9100"))
UI_PORT = int(os.environ.get("EKCLICK_PORT", "7777"))
NO_DEVICE = os.environ.get("EKCLICK_NO_DEVICE") == "1"   # test: go-ios kullanma
NO_BROWSER = os.environ.get("EKCLICK_NO_BROWSER") == "1"

os.makedirs(DATA, exist_ok=True)


# --------------------------------------------------------------------------
# Log
# --------------------------------------------------------------------------
_log_lock = threading.Lock()
_log_lines = []


def log(msg):
    line = time.strftime("%H:%M:%S ") + str(msg).rstrip()
    with _log_lock:
        _log_lines.append(line)
        if len(_log_lines) > 400:
            del _log_lines[:100]
    try:
        print(line, flush=True)
    except Exception:
        pass


def recent_logs(n=120):
    with _log_lock:
        return list(_log_lines[-n:])


# --------------------------------------------------------------------------
# Windows: alt surecler program kapaninca otomatik olsun (Job Object)
# --------------------------------------------------------------------------
_job = None


def _init_job():
    global _job
    if not IS_WIN:
        return
    try:
        import ctypes
        from ctypes import wintypes

        k32 = ctypes.WinDLL("kernel32", use_last_error=True)

        class IO_COUNTERS(ctypes.Structure):
            _fields_ = [(n, ctypes.c_ulonglong) for n in (
                "ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
                "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]

        class BASIC(ctypes.Structure):
            _fields_ = [
                ("PerProcessUserTimeLimit", ctypes.c_longlong),
                ("PerJobUserTimeLimit", ctypes.c_longlong),
                ("LimitFlags", wintypes.DWORD),
                ("MinimumWorkingSetSize", ctypes.c_size_t),
                ("MaximumWorkingSetSize", ctypes.c_size_t),
                ("ActiveProcessLimit", wintypes.DWORD),
                ("Affinity", ctypes.c_size_t),
                ("PriorityClass", wintypes.DWORD),
                ("SchedulingClass", wintypes.DWORD),
            ]

        class EXT(ctypes.Structure):
            _fields_ = [
                ("BasicLimitInformation", BASIC),
                ("IoInfo", IO_COUNTERS),
                ("ProcessMemoryLimit", ctypes.c_size_t),
                ("JobMemoryLimit", ctypes.c_size_t),
                ("PeakProcessMemoryUsed", ctypes.c_size_t),
                ("PeakJobMemoryUsed", ctypes.c_size_t),
            ]

        k32.CreateJobObjectW.restype = wintypes.HANDLE
        h = k32.CreateJobObjectW(None, None)
        info = EXT()
        info.BasicLimitInformation.LimitFlags = 0x2000  # KILL_ON_JOB_CLOSE
        k32.SetInformationJobObject(h, 9, ctypes.byref(info), ctypes.sizeof(info))
        _job = (k32, h)
    except Exception as e:
        log("Job object kurulamadi: %s" % e)


def _attach_job(proc):
    if not _job:
        return
    try:
        import ctypes
        k32, h = _job
        PROCESS_ALL_ACCESS = 0x1F0FFF
        k32.OpenProcess.restype = ctypes.c_void_p
        ph = k32.OpenProcess(PROCESS_ALL_ACCESS, False, proc.pid)
        if ph:
            k32.AssignProcessToJobObject(h, ctypes.c_void_p(ph))
            k32.CloseHandle(ctypes.c_void_p(ph))
    except Exception:
        pass


_children = []


def _kill_children():
    for p in list(_children):
        try:
            if p.poll() is None:
                p.kill()
        except Exception:
            pass


# --------------------------------------------------------------------------
# go-ios cagrilari
# --------------------------------------------------------------------------
def _popen_kwargs():
    kw = dict(stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, cwd=DATA)
    if IS_WIN:
        kw["creationflags"] = 0x08000000  # CREATE_NO_WINDOW
    return kw


def ios_run(args, timeout=60):
    """ios.exe'yi calistirir, (kod, cikti) dondurur."""
    try:
        r = subprocess.run([IOS] + args, timeout=timeout, **_popen_kwargs())
        out = r.stdout.decode("utf-8", "replace") if r.stdout else ""
        return r.returncode, out
    except subprocess.TimeoutExpired:
        return -1, "zaman asimi"
    except FileNotFoundError:
        return -2, "ios.exe bulunamadi: " + IOS


def ios_start(args, tag):
    """Uzun suren bir ios.exe surecini baslatir, ciktisini log'a aktarir."""
    p = subprocess.Popen([IOS] + args, **_popen_kwargs())
    _attach_job(p)
    _children.append(p)

    def pump():
        for raw in iter(p.stdout.readline, b""):
            s = raw.decode("utf-8", "replace").strip()
            if s:
                log("[%s] %s" % (tag, s[:300]))
        log("[%s] surec bitti (kod %s)" % (tag, p.poll()))

    threading.Thread(target=pump, daemon=True).start()
    return p


def port_open(port, host="127.0.0.1"):
    s = socket.socket()
    s.settimeout(0.5)
    try:
        s.connect((host, port))
        return True
    except OSError:
        return False
    finally:
        s.close()


# --------------------------------------------------------------------------
# WDA istemcisi
# --------------------------------------------------------------------------
class WDAError(Exception):
    pass


class WDA:
    def __init__(self, base):
        self.base = base
        self.sid = None
        self.size = None
        self.lock = threading.RLock()

    def req(self, method, path, body=None, timeout=30, raw=False):
        data = None
        headers = {}
        if body is not None:
            data = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
        r = urllib.request.Request(self.base + path, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(r, timeout=timeout) as resp:
                content = resp.read()
        except urllib.error.HTTPError as e:
            content = e.read()
            try:
                j = json.loads(content.decode("utf-8", "replace"))
            except Exception:
                j = {}
            v = j.get("value") if isinstance(j, dict) else None
            err = (v or {}).get("error", "") if isinstance(v, dict) else ""
            msg = (v or {}).get("message", "") if isinstance(v, dict) else ""
            raise WDAError("%s %s -> HTTP %s %s %s" % (method, path, e.code, err, msg[:200]))
        except (urllib.error.URLError, OSError) as e:
            raise WDAError("WDA'ya ulaşılamadı (%s)" % e)
        if raw:
            return content
        try:
            return json.loads(content.decode("utf-8", "replace"))
        except Exception:
            return {}

    def alive(self):
        try:
            self.req("GET", "/status", timeout=3)
            return True
        except WDAError:
            return False

    def ensure_session(self):
        with self.lock:
            if self.sid:
                return self.sid
            caps = {
                "shouldWaitForQuiescence": False,
                "shouldUseTestManagerForVisibilityDetection": False,
                "maxTypingFrequency": 60,
            }
            r = self.req("POST", "/session", {"capabilities": {"alwaysMatch": caps, "firstMatch": [{}]}}, timeout=60)
            sid = r.get("sessionId") or (r.get("value") or {}).get("sessionId")
            if not sid:
                raise WDAError("oturum acilamadi: %s" % str(r)[:200])
            self.sid = sid
            self.size = None
            try:
                self.req("POST", "/session/%s/appium/settings" % sid, {"settings": {
                    "mjpegServerFramerate": 15,
                    "mjpegScalingFactor": 50,
                    "mjpegServerScreenshotQuality": 30,
                    "waitForIdleTimeout": 0,
                    "animationCoolOffTimeout": 0,
                }}, timeout=15)
            except WDAError as e:
                log("Ayarlar uygulanamadi: %s" % e)
            log("WDA oturumu acildi: %s" % sid)
            return sid

    def _call(self, method, path, body=None, timeout=60):
        for attempt in range(2):
            sid = self.ensure_session()
            try:
                return self.req(method, "/session/%s%s" % (sid, path), body, timeout=timeout)
            except WDAError as e:
                if attempt == 0 and ("invalid session" in str(e) or "HTTP 404" in str(e)):
                    with self.lock:
                        self.sid = None
                    continue
                raise

    def window_size(self):
        if self.size:
            return self.size
        r = self._call("GET", "/window/size", timeout=20)
        v = r.get("value") or {}
        w, h = float(v.get("width") or 0), float(v.get("height") or 0)
        if w <= 0 or h <= 0:
            raise WDAError("ekran boyutu alinamadi")
        self.size = (w, h)
        log("Ekran boyutu: %dx%d pt" % (w, h))
        return self.size

    def actions(self, acts):
        return self._call("POST", "/actions", {"actions": acts}, timeout=120)

    def home(self):
        return self.req("POST", "/wda/homescreen", {}, timeout=20)

    def screenshot_png(self):
        import base64
        r = self.req("GET", "/screenshot", timeout=20)
        return base64.b64decode(r.get("value") or "")


wda = WDA(WDA_URL)


def _clamp(v, lo, hi):
    return max(lo, min(hi, v))


def perform_step(step):
    """Bir adimi (tap / hold / swipe) telefonda uygular.
    Noktalar 0..1 arasi normalize; t milisaniye (adim basindan)."""
    w, h = wda.window_size()
    pts = step.get("pts") or []
    if not pts:
        return

    def xy(p):
        return (int(round(_clamp(float(p[0]), 0.0, 1.0) * (w - 1))),
                int(round(_clamp(float(p[1]), 0.0, 1.0) * (h - 1))))

    kind = step.get("kind", "tap")
    x0, y0 = xy(pts[0])
    seq = [{"type": "pointerMove", "duration": 0, "x": x0, "y": y0},
           {"type": "pointerDown", "button": 0}]
    if kind == "swipe" and len(pts) > 1:
        prev_t = 0
        for p in pts[1:]:
            t = int(p[2]) if len(p) > 2 else prev_t + 30
            d = max(10, t - prev_t)
            x, y = xy(p)
            seq.append({"type": "pointerMove", "duration": d, "x": x, "y": y})
            prev_t = t
    else:
        dur = int(step.get("dur") or (600 if kind == "hold" else 60))
        seq.append({"type": "pause", "duration": _clamp(dur, 20, 20000)})
    seq.append({"type": "pointerUp", "button": 0})
    wda.actions([{"type": "pointer", "id": "finger1",
                  "parameters": {"pointerType": "touch"}, "actions": seq}])


# --------------------------------------------------------------------------
# Baglanti yoneticisi (go-ios)
# --------------------------------------------------------------------------
STATE = {
    "phase": "basliyor",     # basliyor | bekliyor | hazir | hata
    "message": "Başlatılıyor...",
    "ready": False,
    "device": "",
}


def set_state(phase, message, ready=False):
    if STATE.get("message") != message:
        log(message)
    STATE.update(phase=phase, message=message, ready=ready)


def find_wda_bundle():
    code, out = ios_run(["apps", "--list"], timeout=60)
    for line in out.splitlines():
        low = line.lower()
        if "webdriveragent" in low or "xctrunner" in low:
            parts = line.strip().split()
            if parts:
                return parts[0]
    return None


def connector():
    if NO_DEVICE:
        set_state("bekliyor", "Test modu: WDA bekleniyor (%s)" % WDA_URL)
        while not wda.alive():
            time.sleep(1)
        _finish_ready()
        _watch(None)
        return

    if not os.path.exists(IOS):
        set_state("hata", "ios.exe bulunamadı. EkClick.exe ile aynı klasörde olmalı: " + IOS)
        return

    # 1) Cihaz
    while True:
        code, out = ios_run(["list"], timeout=20)
        udids = []
        try:
            j = json.loads(out.strip().splitlines()[-1]) if out.strip() else {}
            udids = j.get("deviceList") or []
        except Exception:
            udids = [l.strip() for l in out.splitlines() if len(l.strip()) >= 24 and " " not in l.strip()]
        if udids:
            STATE["device"] = udids[0]
            break
        set_state("bekliyor", "iPhone bulunamadı. Kabloyla bağla, kilidini aç, 'Bu bilgisayara güvenilsin mi?' çıkarsa Güven'e bas. "
                              "(iTunes kurulu olmalı)")
        time.sleep(3)
    log("Cihaz: %s" % STATE["device"])

    # 2) Tunel (iOS 17+)
    if not port_open(60105):
        set_state("bekliyor", "Telefonla bağlantı (tünel) kuruluyor... (telefonda 'Güven' sorarsa onayla)")
        ios_start(["tunnel", "start", "--userspace"], "tunel")
    for _ in range(90):
        code, out = ios_run(["tunnel", "ls"], timeout=15)
        if STATE["device"] in out or "Address" in out or "address" in out:
            break
        time.sleep(1)
    else:
        log("Tunel listesi bos gorunuyor, yine de devam ediliyor.")

    # 3) Gelistirici imaji
    while True:
        set_state("bekliyor", "Geliştirici imajı yükleniyor (ilk seferde internetten indirir, biraz sürebilir)...")
        code, out = ios_run(["image", "auto", "--basedir=" + os.path.join(DATA, "devimage")], timeout=600)
        log("[imaj] " + out.strip()[-500:])
        if code == 0:
            break
        low = out.lower()
        if "developer mode" in low or "devmode" in low or "developermode" in low:
            set_state("bekliyor", "Telefonda Geliştirici Modu kapalı. Ayarlar > Gizlilik ve Güvenlik > Geliştirici Modu'nu aç, "
                                  "telefon yeniden başlasın, sonra 'Aç' de.")
        else:
            set_state("bekliyor", "Geliştirici imajı yüklenemedi. Telefonun kilidi açık ve Geliştirici Modu açık olmalı. Tekrar deneniyor...")
        time.sleep(5)

    # 4) WDA kurulu mu
    while True:
        bundle = find_wda_bundle()
        if bundle:
            break
        set_state("bekliyor", "Telefonda WebDriverAgent bulunamadı. WDA.ipa'yı Sideloadly ile yükle (KURULUM rehberine bak).")
        time.sleep(5)
    log("WDA paketi: %s" % bundle)

    # 5) Port yonlendirme
    ios_start(["forward", "--port=8100:8100", "--port=%d:9100" % MJPEG_PORT], "port")

    _run_wda_loop(bundle)


def _run_wda_loop(bundle):
    while True:
        if wda.alive():
            _finish_ready()
        else:
            set_state("bekliyor", "WebDriverAgent başlatılıyor... (telefonda kısa süre beyaz ekran görebilirsin)")
            p = ios_start(["runwda", "--bundleid=" + bundle, "--testrunnerbundleid=" + bundle,
                           "--xctestconfig=WebDriverAgentRunner.xctest"], "wda")
            ok = False
            for _ in range(120):
                if p.poll() is not None:
                    break
                if wda.alive():
                    ok = True
                    break
                time.sleep(1)
            if not ok:
                set_state("bekliyor",
                          "WDA açılamadı. Telefonda Ayarlar > Genel > VPN ve Cihaz Yönetimi'nden geliştiriciye 'Güven' "
                          "dediğini ve Geliştirici Modu'nun açık olduğunu kontrol et. 5 sn sonra tekrar denenecek.")
                try:
                    p.kill()
                except Exception:
                    pass
                time.sleep(5)
                continue
            _finish_ready()
        _watch(bundle)
        log("WDA baglantisi koptu, yeniden baslatiliyor...")
        wda.sid = None


def _finish_ready():
    try:
        wda.ensure_session()
        wda.window_size()
        set_state("hazir", "Hazır. Soldaki telefon ekranına tıklayarak kontrol edebilirsin.", ready=True)
    except WDAError as e:
        set_state("hata", "WDA oturum hatası: %s" % e)


def _watch(bundle):
    fails = 0
    while True:
        time.sleep(3)
        if wda.alive():
            fails = 0
            if not STATE["ready"]:
                _finish_ready()
            continue
        fails += 1
        if fails >= 3:
            STATE["ready"] = False
            set_state("bekliyor", "WDA cevap vermiyor, yeniden bağlanılıyor...")
            return


# --------------------------------------------------------------------------
# Kayitlar
# --------------------------------------------------------------------------
_macro_lock = threading.Lock()


def load_macros():
    with _macro_lock:
        try:
            with open(MACRO_FILE, "r", encoding="utf-8") as f:
                d = json.load(f)
            return d if isinstance(d, list) else []
        except FileNotFoundError:
            return []
        except Exception as e:
            log("Kayit dosyasi okunamadi: %s" % e)
            return []


def save_macros(lst):
    with _macro_lock:
        tmp = MACRO_FILE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(lst, f, ensure_ascii=False, indent=1)
        os.replace(tmp, MACRO_FILE)


# --------------------------------------------------------------------------
# Oynatici
# --------------------------------------------------------------------------
class Player:
    def __init__(self):
        self.stop_ev = threading.Event()
        self.thread = None
        self.progress = ""
        self.last_error = ""

    @property
    def playing(self):
        return bool(self.thread and self.thread.is_alive())

    def start(self, steps, repeat, gap_ms, speed):
        self.stop()
        self.stop_ev = threading.Event()
        self.last_error = ""
        self.thread = threading.Thread(target=self._run, args=(steps, repeat, gap_ms, speed, self.stop_ev), daemon=True)
        self.thread.start()

    def stop(self):
        self.stop_ev.set()
        if self.thread and self.thread.is_alive() and self.thread is not threading.current_thread():
            self.thread.join(timeout=3)

    def _run(self, steps, repeat, gap_ms, speed, ev):
        speed = speed if speed > 0 else 1.0
        n = len(steps)
        rnd = 0
        log("Oynatma basladi: %d adim, tekrar=%s, hiz=%sx" % (n, repeat or "sonsuz", speed))
        try:
            while not ev.is_set() and (repeat <= 0 or rnd < repeat):
                rnd += 1
                for i, st in enumerate(steps):
                    if ev.is_set():
                        break
                    wait = max(0, int(st.get("wait") or 0)) / 1000.0 / speed
                    self.progress = "Tur %d%s - adım %d/%d" % (rnd, "" if repeat <= 0 else "/%d" % repeat, i + 1, n)
                    if ev.wait(wait):
                        break
                    if not STATE["ready"]:
                        self.progress = "Bağlantı bekleniyor..."
                        while not STATE["ready"] and not ev.wait(1):
                            pass
                    try:
                        perform_step(st)
                    except WDAError as e:
                        self.last_error = str(e)
                        log("Adim %d hatasi: %s" % (i + 1, e))
                        if ev.wait(2):
                            break
                if ev.is_set() or (repeat > 0 and rnd >= repeat):
                    break
                if ev.wait(max(0, gap_ms) / 1000.0):
                    break
        except Exception:
            log("Oynatma hatasi: " + traceback.format_exc())
        self.progress = "Durduruldu (%d tur)" % rnd if ev.is_set() else "Bitti (%d tur)" % rnd
        log(self.progress)


player = Player()


# --------------------------------------------------------------------------
# Web arayuzu
# --------------------------------------------------------------------------
def _load_ui():
    for p in (os.path.join(RES, "ui.html"), os.path.join(BASE, "ui.html")):
        if os.path.exists(p):
            with open(p, "rb") as f:
                return f.read()
    return b"<h1>ui.html bulunamadi</h1>"


class Handler(BaseHTTPRequestHandler):
    server_version = "EkClick/" + VERSION

    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        elif isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0:
            return {}
        try:
            return json.loads(self.rfile.read(n).decode("utf-8"))
        except Exception:
            return {}

    def do_GET(self):
        path = self.path.split("?")[0]
        if path in ("/", "/index.html"):
            return self._send(200, _load_ui(), "text/html; charset=utf-8")
        if path == "/api/state":
            size = wda.size or (0, 0)
            return self._send(200, {
                "phase": STATE["phase"], "message": STATE["message"], "ready": STATE["ready"],
                "device": STATE["device"], "size": {"w": size[0], "h": size[1]},
                "playing": player.playing, "progress": player.progress, "playError": player.last_error,
                "mjpegPort": MJPEG_PORT, "logs": recent_logs(80), "version": VERSION,
            })
        if path == "/api/macros":
            return self._send(200, load_macros())
        if path == "/api/shot":
            try:
                png = wda.screenshot_png()
                return self._send(200, png, "image/png")
            except WDAError as e:
                return self._send(503, {"ok": False, "error": str(e)})
        return self._send(404, {"ok": False, "error": "yok"})

    def do_POST(self):
        path = self.path.split("?")[0]
        body = self._json()
        try:
            if path == "/api/do":
                if not STATE["ready"]:
                    return self._send(409, {"ok": False, "error": "Telefon hazır değil"})
                if player.playing:
                    return self._send(409, {"ok": False, "error": "Oynatma sürüyor"})
                perform_step(body.get("step") or {})
                return self._send(200, {"ok": True})
            if path == "/api/home":
                wda.home()
                return self._send(200, {"ok": True})
            if path == "/api/macros":
                name = (body.get("name") or "").strip()
                steps = body.get("steps") or []
                if not name or not steps:
                    return self._send(400, {"ok": False, "error": "İsim ve en az bir adım gerekli"})
                lst = [m for m in load_macros() if m.get("name") != name]
                lst.append({"name": name, "steps": steps, "saved": int(time.time() * 1000)})
                save_macros(lst)
                log("Kayit kaydedildi: %s (%d adim)" % (name, len(steps)))
                return self._send(200, {"ok": True})
            if path == "/api/macros/delete":
                name = body.get("name") or ""
                save_macros([m for m in load_macros() if m.get("name") != name])
                return self._send(200, {"ok": True})
            if path == "/api/play":
                steps = body.get("steps") or []
                if not steps:
                    return self._send(400, {"ok": False, "error": "Oynatılacak adım yok"})
                if not STATE["ready"]:
                    return self._send(409, {"ok": False, "error": "Telefon hazır değil"})
                player.start(steps, int(body.get("repeat") or 0), int(body.get("gap") or 0),
                             float(body.get("speed") or 1.0))
                return self._send(200, {"ok": True})
            if path == "/api/stop":
                player.stop()
                return self._send(200, {"ok": True})
            return self._send(404, {"ok": False, "error": "yok"})
        except WDAError as e:
            return self._send(502, {"ok": False, "error": str(e)})
        except Exception as e:
            log("Sunucu hatasi: " + traceback.format_exc())
            return self._send(500, {"ok": False, "error": str(e)})


def main():
    log("%s %s basliyor. Klasor: %s" % (APP_NAME, VERSION, BASE))
    _init_job()
    try:
        srv = ThreadingHTTPServer(("127.0.0.1", UI_PORT), Handler)
    except OSError:
        log("Port %d dolu - program zaten acik olabilir. Tarayicida http://127.0.0.1:%d adresini ac." % (UI_PORT, UI_PORT))
        if not NO_BROWSER:
            webbrowser.open("http://127.0.0.1:%d" % UI_PORT)
        time.sleep(8)
        return
    threading.Thread(target=connector, daemon=True).start()
    url = "http://127.0.0.1:%d" % UI_PORT
    log("Arayuz: %s  (bu pencereyi kapatma; kapatinca program durur)" % url)
    if not NO_BROWSER:
        threading.Timer(1.0, lambda: webbrowser.open(url)).start()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        player.stop()
        _kill_children()


if __name__ == "__main__":
    main()
