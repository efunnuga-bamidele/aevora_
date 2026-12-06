"""Aevora status icons: the small monochrome icons in the top bar's tray (Wi-Fi, battery,
Bluetooth, sound, microphone, brightness, night light, notifications, clipboard, media,
phone). Imported by make-icons.py, which writes them into both icon themes.

One visual language, in the spirit of the system symbols on macOS: a 22 px grid, 1.6 px
rounded strokes, no outlines doubled up, and levels shown by fading the unused parts to 30 %.
Every shape uses Plasma's ColorScheme-Text class with currentColor, so Plasma recolours the
icons for light and dark themes; only warnings use ColorScheme-NegativeText and charging uses
ColorScheme-Highlight. The names are the ones KDE's tray widgets ask for (Breeze's status
icons), each written with and without "-symbolic". Original Aevora work.
"""
import math

STYLE = ('<style type="text/css" id="current-color-scheme">'
         '.ColorScheme-Text{color:#232629;}'
         '.ColorScheme-Highlight{color:#2f6feb;}'
         '.ColorScheme-NegativeText{color:#da4453;}'
         '</style>')
STROKE = "fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round"
FILL = "fill:currentColor;stroke:none"
FADE = 0.3


def f(x):
    return ("%.2f" % x).rstrip("0").rstrip(".")


def svg(body):
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            '<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22" viewBox="0 0 22 22">\n'
            f'<defs>{STYLE}</defs>\n{body}\n</svg>\n')


def el(tag, attrs, cls="ColorScheme-Text", style=STROKE, opacity=1.0):
    a = " ".join(f'{k}="{v}"' for k, v in attrs.items())
    op = "" if opacity >= 1 else f";opacity:{f(opacity)}"
    return f'<{tag} class="{cls}" style="{style}{op}" {a}/>'


def path(d, **kw):
    return el("path", {"d": d}, **kw)


def slash():
    return path("M4 4L18 18", cls="ColorScheme-Text")


# --- Wi-Fi: a dot and three arcs opening upwards; `bars` of them (0-3) drawn solid. ------------
def arc(r, cx=11, cy=17, a0=-135, a1=-45):
    p0 = (cx + r * math.cos(math.radians(a0)), cy + r * math.sin(math.radians(a0)))
    p1 = (cx + r * math.cos(math.radians(a1)), cy + r * math.sin(math.radians(a1)))
    return f"M{f(p0[0])} {f(p0[1])}A{f(r)} {f(r)} 0 0 1 {f(p1[0])} {f(p1[1])}"


def wifi(bars, crossed=False, dashed=False):
    body = [el("circle", {"cx": "11", "cy": "17", "r": "1.5"}, style=FILL,
               opacity=FADE if crossed else 1)]
    for i, r in enumerate((4.6, 8.4, 12.2)):
        style = STROKE + (";stroke-dasharray:1.6 2.4" if dashed else "")
        body.append(path(arc(r), style=style, opacity=1 if (i < bars and not crossed) else FADE))
    if crossed:
        body.append(slash())
    return svg("".join(body))


# --- Wired network: a plug. ----------------------------------------------------------------
def wired(crossed=False):
    body = [path("M7 4v4M15 4v4M5 8h12v3a6 6 0 0 1-12 0zM11 17v2", opacity=FADE if crossed else 1)]
    if crossed:
        body.append(slash())
    return svg("".join(body))


# --- Battery: body, terminal, and a fill for the level; bolt when charging. ------------------
def battery(level, charging=False, missing=False):
    body = [path("M4.5 7h11a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2h-11a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2z"),
            el("rect", {"x": "18.6", "y": "9.4", "width": "1.6", "height": "3.2", "rx": "0.8"}, style=FILL)]
    if missing:
        body.append(path("M9 9.6a1.6 1.6 0 1 1 2.4 1.4c-.5.3-.8.6-.8 1.2M10.6 13.6v.01"))
        return svg("".join(body))
    width = 11.4 * max(0, min(level, 100)) / 100
    if width > 0.3:
        low = level <= 10 and not charging
        body.append(el("rect", {"x": "4.3", "y": "8.8", "width": f(width), "height": "4.4", "rx": "1"},
                       cls="ColorScheme-NegativeText" if low else "ColorScheme-Text", style=FILL,
                       opacity=0.45 if charging else 1))
    if charging:
        body.append(el("path", {"d": "M10.9 6.2L7.6 11.5h2.6l-.8 4.3 3.4-5.4h-2.6z"},
                       cls="ColorScheme-Highlight", style=FILL))
    return svg("".join(body))


# --- Bluetooth rune. -------------------------------------------------------------------------
def bluetooth(state="on"):
    body = [path("M7 7.5l8 7-4 3.5V4l4 3.5-8 7", opacity=0.45 if state == "inactive" else 1)]
    if state == "off":
        body = [path("M7 7.5l8 7-4 3.5V4l4 3.5-8 7", opacity=FADE), slash()]
    return svg("".join(body))


# --- Speaker with 0-3 waves, or crossed out when muted. --------------------------------------
SPEAKER = "M3.5 8.5h3l4-3.5v12l-4-3.5h-3z"


def volume(waves, muted=False):
    body = [path(SPEAKER)]
    if muted:
        body.append(path("M14 8.5l5 5M19 8.5l-5 5"))
    else:
        for i, d in enumerate(("M13.5 9a3 3 0 0 1 0 4", "M15.8 7a6 6 0 0 1 0 8", "M18 5a9 9 0 0 1 0 12")):
            body.append(path(d, opacity=1 if i < waves else FADE))
    return svg("".join(body))


# --- Microphone with 0-3 level bars beside it, or crossed out. -------------------------------
def microphone(level, muted=False):
    body = [path("M9 3.5a2.5 2.5 0 0 1 2.5 2.5v5a2.5 2.5 0 0 1-5 0V6A2.5 2.5 0 0 1 9 3.5zM4.5 10.5a4.5 4.5 0 0 0 9 0M9 15v3",
                 opacity=FADE if muted else 1)]
    if muted:
        body.append(slash())
    else:
        for i, x in enumerate((16, 18, 20)):
            h = 2 + 2 * i
            body.append(path(f"M{x} {f(12 - h / 2)}v{h}", opacity=1 if i < level else FADE))
    return svg("".join(body))


# --- Sun (brightness, day) and moon (night light). -------------------------------------------
def sun(long_rays=True, r=3.2):
    body = [el("circle", {"cx": "11", "cy": "11", "r": f(r)})]
    inner, outer = r + 2.2, r + (5.4 if long_rays else 3.6)
    for k in range(8):
        a = math.radians(k * 45)
        body.append(path(f"M{f(11 + inner * math.cos(a))} {f(11 + inner * math.sin(a))}"
                         f"L{f(11 + outer * math.cos(a))} {f(11 + outer * math.sin(a))}"))
    return svg("".join(body))


MOON = "M17.5 13.2A7 7 0 1 1 8.8 4.5a5.6 5.6 0 0 0 8.7 8.7z"


def moon(off=False):
    body = [path(MOON, opacity=FADE if off else 1)]
    if off:
        body.append(slash())
    return svg("".join(body))


# --- Bell: plain, with an accent dot (new), faded (none), crossed (do not disturb). ----------
BELL = "M6 15.5V10a5 5 0 0 1 10 0v5.5l1.5 1.5h-13zM9.5 19a1.6 1.6 0 0 0 3 0"


def bell(state="plain"):
    body = [path(BELL, opacity=0.5 if state == "inactive" else (FADE if state == "off" else 1))]
    if state == "active":
        body.append(el("circle", {"cx": "16.5", "cy": "5.5", "r": "2.6"}, cls="ColorScheme-Highlight", style=FILL))
    if state == "off":
        body.append(slash())
    return svg("".join(body))


# --- Clipboard, media controls, phone. -------------------------------------------------------
def clipboard():
    return svg(path("M8 4.5h6v2.5H8zM8 5.5H6.5A1.5 1.5 0 0 0 5 7v11a1.5 1.5 0 0 0 1.5 1.5h9A1.5 1.5 0 0 0 17 18V7"
                    "a1.5 1.5 0 0 0-1.5-1.5H14M8 11.5h6M8 15h4"))


def play():
    return svg(el("path", {"d": "M7.5 5.2v11.6a.8.8 0 0 0 1.2.7l9.2-5.8a.8.8 0 0 0 0-1.4L8.7 4.5a.8.8 0 0 0-1.2.7z"}, style=FILL))


def pause():
    return svg(el("rect", {"x": "6", "y": "5", "width": "3.6", "height": "12", "rx": "1"}, style=FILL)
               + el("rect", {"x": "12.4", "y": "5", "width": "3.6", "height": "12", "rx": "1"}, style=FILL))


def stop():
    return svg(el("rect", {"x": "5.5", "y": "5.5", "width": "11", "height": "11", "rx": "2"}, style=FILL))


def phone(connected=True):
    body = [path("M8 3h6a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM10 16.5h2",
                 opacity=1 if connected else 0.5)]
    return svg("".join(body))


# --- Name table: every icon written as <name>.svg and <name>-symbolic.svg. ------------------
def _table():
    t = {}

    def both(name, make):
        t[name] = make
        t[name + "-symbolic"] = make

    # Wi-Fi: NetworkManager's names (signal, connected-NN, NN) all map onto 0-3 bars.
    for name, bars in (("excellent", 3), ("good", 3), ("ok", 2), ("weak", 1), ("none", 0)):
        both(f"network-wireless-signal-{name}", lambda b=bars: wifi(b))
    for pct in (0, 20, 25, 40, 50, 60, 75, 80, 100):
        bars = 0 if pct < 20 else 1 if pct < 50 else 2 if pct < 75 else 3
        both(f"network-wireless-connected-{pct:02d}" if pct == 0 else f"network-wireless-connected-{pct}",
             lambda b=bars: wifi(b))
        both(f"network-wireless-{pct}", lambda b=bars: wifi(b))
    both("network-wireless-disconnected", lambda: wifi(0, crossed=True))
    both("network-wireless-off", lambda: wifi(0, crossed=True))
    both("network-wireless-acquiring", lambda: wifi(3, dashed=True))
    both("network-wired-activated", lambda: wired())
    both("network-wired", lambda: wired())
    both("network-wired-disconnected", lambda: wired(crossed=True))
    both("network-wired-unavailable", lambda: wired(crossed=True))
    # Battery: 000-100 in tens, with and without charging, plus the named levels.
    for lvl in range(0, 101, 10):
        both(f"battery-{lvl:03d}", lambda v=lvl: battery(v))
        both(f"battery-{lvl:03d}-charging", lambda v=lvl: battery(v, charging=True))
    for name, lvl in (("empty", 0), ("caution", 10), ("low", 30), ("good", 70), ("full", 100)):
        both(f"battery-{name}", lambda v=lvl: battery(v))
        both(f"battery-{name}-charging", lambda v=lvl: battery(v, charging=True))
    both("battery-missing", lambda: battery(0, missing=True))
    # Bluetooth.
    both("network-bluetooth", lambda: bluetooth("on"))
    both("network-bluetooth-activated", lambda: bluetooth("on"))
    both("network-bluetooth-inactive", lambda: bluetooth("inactive"))
    both("bluetooth-disabled", lambda: bluetooth("off"))
    # Sound and microphone.
    for name, waves in (("high", 3), ("medium", 2), ("low", 1)):
        both(f"audio-volume-{name}", lambda w=waves: volume(w))
    both("audio-volume-muted", lambda: volume(0, muted=True))
    for name, level in (("high", 3), ("medium", 2), ("low", 1)):
        both(f"microphone-sensitivity-{name}", lambda v=level: microphone(v))
    both("microphone-sensitivity-muted", lambda: microphone(0, muted=True))
    # Brightness and night light.
    both("brightness-high", lambda: sun(True))
    both("brightness-low", lambda: sun(False, r=2.6))
    both("redshift-status-on", lambda: moon())
    both("redshift-status-off", lambda: moon(off=True))
    both("redshift-status-day", lambda: sun(False, r=2.8))
    # Notifications.
    both("notifications", lambda: bell("plain"))
    both("notification-active", lambda: bell("active"))
    both("notification-inactive", lambda: bell("inactive"))
    both("notifications-disabled", lambda: bell("off"))
    both("notification-disabled", lambda: bell("off"))
    # Clipboard, media, phone link.
    both("klipper", clipboard)
    both("media-playback-playing", play)
    both("media-playback-paused", pause)
    both("media-playback-stopped", stop)
    both("kdeconnect-tray", lambda: phone(True))
    both("kdeconnect", lambda: phone(True))
    both("kdeconnect-tray-off", lambda: phone(False))
    return t


STATUS_ICONS = _table()
