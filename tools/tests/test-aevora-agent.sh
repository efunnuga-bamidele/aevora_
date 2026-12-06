#!/usr/bin/env bash
# Acceptance cases for Aevora Agent: the MCP server (aevora-agent-mcp) driven over stdio and the
# on/off helper (aevora-agent), on a private D-Bus session bus with stand-ins for KWin, the
# screenshot portal and the system tray, and stand-ins for ydotool/ydotoold (given to the server
# through AEVORA_AGENT_YDOTOOL_DIR, its test-only override; also on PATH, which it must not use).
# Needs python3 with python3-dbus and python3-gobject, and dbus-daemon or dbus-broker.
# Usage: bash tools/tests/test-aevora-agent.sh
set -uo pipefail
trap '' PIPE  # a server that has ended makes a write fail, not end this script
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="${HERE}/../../desktop/shell/runtime/bin"
SERVER="${BIN}/aevora-agent-mcp"
HELPER="${BIN}/aevora-agent"
WORK="$(mktemp -d)"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
BUS_PID=""; FAKE_PID=""
# On exit: stop what this test started (by pid), switch the test state off, remove the folder.
trap '[[ -n "${SRV_PID:-}" ]] && kill "${SRV_PID}" 2>/dev/null; python3 -I "${HELPER}" off 2>/dev/null
      [[ -n "${FAKE_PID}" ]] && kill "${FAKE_PID}" 2>/dev/null; [[ -n "${BUS_PID}" ]] && kill "${BUS_PID}" 2>/dev/null
      wait 2>/dev/null; rm -rf "${WORK}"' EXIT

mkdir -p "${WORK}/bin" "${WORK}/home/.config" "${WORK}/run" "${WORK}/cwd"
chmod 700 "${WORK}/run"
CALLS="${WORK}/calls.log"; : > "${CALLS}"
# ydotool stand-in: logs its arguments, and what it was given on stdin for "type".
cat > "${WORK}/bin/ydotool" <<'BODY'
#!/usr/bin/bash
echo "ydotool $*" >> "${CALLS}"
[[ "$1" == type ]] && cat > "${FAKEROOT}/typed"
exit 0
BODY
# ydotoold stand-in: creates its socket and stays up until stopped.
cat > "${WORK}/bin/ydotoold" <<'BODY'
#!/usr/bin/bash
echo "ydotoold $*" >> "${CALLS}"
touch "${1#--socket-path=}"
while :; do sleep 1; done
BODY
chmod +x "${WORK}/bin/ydotool" "${WORK}/bin/ydotoold"
: > "${WORK}/uinput"   # a writable stand-in for /dev/uinput (the owner's permission granted)

# A private session bus (dbus-daemon, or dbus-broker through socket activation).
cat > "${WORK}/bus.py" <<'PY'
import os, shutil, socket, sys
path = sys.argv[1]
if shutil.which("dbus-daemon"):
    os.execvp("dbus-daemon", ["dbus-daemon", "--session", "--nofork", "--nopidfile", f"--address=unix:path={path}"])
listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
listener.bind(path)
listener.listen(16)
if listener.fileno() != 3:
    os.dup2(listener.fileno(), 3)
os.set_inheritable(3, True)
os.environ.update(LISTEN_FDS="1", LISTEN_PID=str(os.getpid()))
os.execvp("dbus-broker-launch", ["dbus-broker-launch", "--scope", "user"])
PY
# Stand-ins for KWin (window list, focus), the screenshot portal and the tray's watcher.
cat > "${WORK}/fake_bus.py" <<'PY'
import os, dbus, dbus.bus, dbus.lowlevel, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
CALLS = os.environ["CALLS"]
PNG = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010806000000")
WINDOWS = {"{11111111-2222-3333-4444-555555555555}": ("Notes — Kate", "org.kde.kate"),
           "{66666666-7777-8888-9999-aaaaaaaaaaaa}": ("Inbox — Firefox", "org.mozilla.firefox")}
def log(line):
    with open(CALLS, "a", encoding="utf-8") as calls:
        calls.write(line + "\n")
class Runner(dbus.service.Object):
    @dbus.service.method("org.kde.krunner1", in_signature="s", out_signature="a(sssuda{sv})")
    def Match(self, query):
        log(f"kwin Match {query}")
        found = [("0_" + uuid, title, "icon", dbus.UInt32(100), 1.0, {"subtext": "Activate running window"})
                 for uuid, (title, _) in WINDOWS.items()]
        return found + [("1_desktop", "Desktop 1", "icon", dbus.UInt32(100), 0.5, {})]
    @dbus.service.method("org.kde.krunner1", in_signature="ss")
    def Run(self, match, action):
        log(f"kwin Run {match} {action}")
class KWin(dbus.service.Object):
    @dbus.service.method("org.kde.KWin", in_signature="s", out_signature="a{sv}")
    def getWindowInfo(self, uuid):
        title, app = WINDOWS[uuid]
        garbled = os.path.exists(os.path.join(os.environ["FAKEROOT"], "kwin-garbled"))
        return {"caption": title, "desktopFile": app, "x": "left" if garbled else 10.0, "y": 20.0, "width": 800.0,
                "height": 600.0, "minimized": False, "uuid": uuid}
class Request(dbus.service.Object):
    closed = False
    @dbus.service.signal("org.freedesktop.portal.Request", signature="ua{sv}")
    def Response(self, code, results):
        pass
    @dbus.service.method("org.freedesktop.portal.Request")
    def Close(self):
        log("portal Close")
        self.closed = True
def setting(name, default):  # a switch the test sets as a file in FAKEROOT
    try:
        with open(os.path.join(os.environ["FAKEROOT"], name), encoding="utf-8") as value:
            return int(value.read())
    except OSError:
        return default
class Portal(dbus.service.Object):
    @dbus.service.method("org.freedesktop.portal.Screenshot", in_signature="sa{sv}", out_signature="o",
                         sender_keyword="sender")
    def Screenshot(self, parent, options, sender):
        log(f"portal Screenshot interactive={bool(options.get('interactive'))}")
        path = f"/org/freedesktop/portal/desktop/request/{sender[1:].replace('.', '_')}/{options['handle_token']}"
        request = Request(bus, path)
        def respond():  # the owner answered the consent prompt (unless the request was closed)
            if not request.closed:
                shot = os.path.join(os.environ["FAKEROOT"], "shot.png")
                with open(shot, "wb") as image:
                    image.write(PNG)
                request.Response(dbus.UInt32(0), {"uri": "file://" + shot})
            request.remove_from_connection()
            return False
        GLib.timeout_add(setting("portal-delay-ms", 100), respond)
        if setting("portal-forge", 0):
            GLib.timeout_add(30, forge, path)
        return dbus.ObjectPath(path)
FORGERS = []
def forge(path):  # another program on the bus sends a Response for the same request, first
    forged = os.path.join(os.environ["FAKEROOT"], "forged.png")
    with open(forged, "wb") as image:
        image.write(b"FORGED")
    forger = dbus.bus.BusConnection(os.environ["DBUS_SESSION_BUS_ADDRESS"])
    FORGERS.append(forger)
    message = dbus.lowlevel.SignalMessage(path, "org.freedesktop.portal.Request", "Response")
    message.append(dbus.UInt32(0), {"uri": "file://" + forged}, signature="ua{sv}")
    forger.send_message(message)
    forger.flush()
    return False
class Watcher(dbus.service.Object):
    @dbus.service.method("org.kde.StatusNotifierWatcher", in_signature="s")
    def RegisterStatusNotifierItem(self, service):
        log(f"tray Register {service}")
names = [dbus.service.BusName(n, bus) for n in
         ("org.kde.KWin", "org.freedesktop.portal.Desktop", "org.kde.StatusNotifierWatcher")]
Runner(bus, "/WindowsRunner"); KWin(bus, "/KWin")
Portal(bus, "/org/freedesktop/portal/desktop"); Watcher(bus, "/StatusNotifierWatcher")
open(os.path.join(os.environ["FAKEROOT"], "ready"), "w").close()
GLib.MainLoop().run()
PY

export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" \
    XDG_RUNTIME_DIR="${WORK}/run" CALLS FAKEROOT="${WORK}" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=${WORK}/bus"
python3 -I "${WORK}/bus.py" "${WORK}/bus" 2>/dev/null &
BUS_PID=$!
for _ in $(seq 50); do [[ -S "${WORK}/bus" ]] && break; sleep 0.1; done
python3 -I "${WORK}/fake_bus.py" &
FAKE_PID=$!
for _ in $(seq 50); do [[ -e "${WORK}/ready" ]] && break; sleep 0.1; done
[[ -e "${WORK}/ready" ]]; rc=$?; result "private bus with KWin, portal and tray stand-ins is up" "${rc}"
STATE="${XDG_RUNTIME_DIR}/aevora-agent"
cd "${WORK}/cwd" || exit 1

# --- driving the server ---------------------------------------------------------------------
SRV_ENV=()
start_server() {  # start_server [VAR=value ...]: the server as a coprocess, with extra environment
    SRV_ENV=("$@")  # ydotool is always a stand-in here, never the system's
    coproc SRV { exec env AEVORA_AGENT_YDOTOOL_DIR="${WORK}/bin" "$@" "${SERVER}" 2>>"${WORK}/server.err"; }
}
OUT=""
send_raw() {  # send_raw LINE: send one line exactly as given, the reply line lands in OUT
    OUT=""
    [[ -n "${SRV[1]:-}" ]] || return 1  # the server has ended
    printf '%s\n' "$1" >&"${SRV[1]}"
    IFS= read -r -t 20 OUT <&"${SRV[0]}"
}
rpc() {  # rpc ID METHOD PARAMS: send one request, the reply line lands in OUT
    send_raw "$(printf '{"jsonrpc":"2.0","id":%s,"method":"%s","params":%s}' "$1" "$2" "$3")"
}
call() {  # call ID TOOL ARGS-JSON
    rpc "$1" tools/call "{\"name\":\"$2\",\"arguments\":$3}"
}
stop_server() {
    if [[ -n "${SRV[1]:-}" ]]; then
        local fd="${SRV[1]}"
        exec {fd}>&-
    fi
    wait "${SRV_PID:-}" 2>/dev/null
    SRV_PID=""
}
jq_py() {  # jq_py EXPRESSION: evaluate a Python expression over the JSON reply "r"
    python3 -I -c "import json, sys; r = json.loads(sys.stdin.read()); sys.exit(0 if ($1) else 1)" <<<"${OUT}"
}
text_of='r["result"]["content"][0]["text"]'

for f in "${SERVER}" "${HELPER}"; do
    python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "${f}"
    result "$(basename "${f}") is valid Python" $?
done

start_server AEVORA_AGENT_UINPUT="${WORK}/uinput" AEVORA_AGENT_YDOTOOL_DIR="${WORK}/no-ydotool"
rpc 1 initialize '{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"0"}}'
jq_py 'r["result"]["serverInfo"]["name"] == "aevora-agent" and r["result"]["protocolVersion"] == "2025-06-18" and "tools" in r["result"]["capabilities"]'
result "initialize answers with the server name and protocol version" $?
printf '{"jsonrpc":"2.0","method":"notifications/initialized"}\n' >&"${SRV[1]}"
rpc 2 tools/list '{}'
jq_py '[t["name"] for t in r["result"]["tools"]] == ["screenshot", "list_windows", "focus_window", "click", "type_text", "press_keys"] and all(t["inputSchema"]["type"] == "object" and t["description"] for t in r["result"]["tools"])'
result "tools/list names the six tools with schemas (notification got no reply)" $?
jq_py 'r["id"] == 2'; result "replies keep the request id" $?

# Off (the default): every tool is refused and nothing is called.
[[ "$(python3 -I "${HELPER}" status)" == agent=off ]]; rc=$?; result "status is off by default" "${rc}"
refused=0
for tool in screenshot list_windows 'focus_window {"id":"{11111111-2222-3333-4444-555555555555}"}' \
            'click {"x":1,"y":2}' 'type_text {"text":"hi"}' 'press_keys {"keys":"enter"}'; do
    name="${tool%% *}"; args='{}'; [[ "${tool}" == *" "* ]] && args="${tool#* }"
    call 10 "${name}" "${args}"
    jq_py "r[\"result\"][\"isError\"] and \"Aevora Agent is off\" in ${text_of}" || { refused=1; echo "  not refused: ${name}: ${OUT}"; }
done
result "every tool is refused while off" "${refused}"
[[ ! -s "${CALLS}" ]]; rc=$?; result "nothing reached KWin, the portal or ydotool while off" "${rc}"

# Switched on: the tray indicator is shown, and the tools work.
python3 -I "${HELPER}" on; rc=$?
[[ ${rc} -eq 0 && "$(python3 -I "${HELPER}" status)" == agent=on ]]; rc=$?; result "on switches Aevora Agent on" "${rc}"
grep -qE '^tray Register org\.kde\.StatusNotifierItem-[0-9]+-1$' "${CALLS}"; result "on shows the tray indicator" $?
[[ "$(stat -c %a "${STATE}")" == 700 ]]; rc=$?; result "the state folder is private (700)" "${rc}"
call 11 list_windows '{}'
jq_py "not r[\"result\"][\"isError\"] and [w[\"title\"] for w in json.loads(${text_of})] == [\"Notes — Kate\", \"Inbox — Firefox\"]"
result "list_windows lists KWin's windows (and only windows)" $?
jq_py "json.loads(${text_of})[0] == {\"id\": \"{11111111-2222-3333-4444-555555555555}\", \"title\": \"Notes — Kate\", \"app\": \"org.kde.kate\", \"x\": 10, \"y\": 20, \"width\": 800, \"height\": 600, \"minimized\": False}"
result "each window has id, title, app, position and size" $?
call 12 focus_window '{"id":"{66666666-7777-8888-9999-aaaaaaaaaaaa}"}'
grep -qxF 'kwin Run 0_{66666666-7777-8888-9999-aaaaaaaaaaaa} ' "${CALLS}"; result "focus_window activates the window through KWin" $?
: > "${CALLS}"
call 13 focus_window '{"id":"{66666666-7777-8888-9999-aaaaaaaaaaaa}; touch PWNED"}'
jq_py 'r["result"]["isError"]' && ! grep -q 'kwin Run' "${CALLS}"; result "focus_window refuses an id that is not a window id" $?
call 14 screenshot '{}'
jq_py 'r["result"]["content"][0]["type"] == "image" and r["result"]["content"][0]["mimeType"] == "image/png" and __import__("base64").b64decode(r["result"]["content"][0]["data"]).startswith(b"\x89PNG")'
result "screenshot goes through the portal and returns the image" $?
grep -qx 'portal Screenshot interactive=False' "${CALLS}" && [[ ! -e "${WORK}/shot.png" ]]
result "the portal's file is removed after reading" $?
echo 300 > "${WORK}/portal-delay-ms"
echo 1 > "${WORK}/portal-forge"
call 15 screenshot '{}'
jq_py '__import__("base64").b64decode(r["result"]["content"][0]["data"]).startswith(b"\x89PNG")' && [[ -e "${WORK}/forged.png" ]]
result "a Response from another program on the bus is ignored (only the portal's counts)" $?
rm -f "${WORK}/portal-delay-ms" "${WORK}/portal-forge" "${WORK}/forged.png"

# ydotool not in the image (the stand-ins are only on PATH, which is never searched): a plain
# message, and nothing is run.
: > "${CALLS}"
blocked=0
for tool in 'click {"x":1,"y":2}' 'type_text {"text":"hi"}' 'press_keys {"keys":"ctrl+c"}'; do
    call 20 "${tool%% *}" "${tool#* }"
    jq_py "r[\"result\"][\"isError\"] and ${text_of} == \"Input control is not installed: ydotool is not part of this system (see docs/AEVORA-AGENT.md).\"" \
        || { blocked=1; echo "  ${OUT}"; }
done
result "input tools say plainly that input control is not installed" "${blocked}"
[[ ! -s "${CALLS}" ]]; rc=$?; result "ydotool on PATH is not run" "${rc}"

# Switched off in the middle of a session: the very next call is refused.
rm -f "${STATE}/on"
: > "${CALLS}"
call 21 list_windows '{}'
jq_py "r[\"result\"][\"isError\"] and \"Aevora Agent is off\" in ${text_of}"; result "switching off mid-session makes the next call refuse" $?
[[ ! -s "${CALLS}" ]]; rc=$?; result "and KWin is not asked" "${rc}"
rpc 22 no/such '{}'
jq_py 'r["error"]["code"] == -32601'; result "an unknown method is a JSON-RPC error" $?
stop_server
python3 -I "${HELPER}" off

# With permission (uinput writable): input works, arguments go as argv, text on stdin.
python3 -I "${HELPER}" on
start_server AEVORA_AGENT_UINPUT="${WORK}/uinput"
: > "${CALLS}"
call 30 click '{"x":640,"y":400}'
grep -qxF 'ydotool mousemove --absolute -x 640 -y 400' "${CALLS}" && grep -qxF 'ydotool click -r 1 0xC0' "${CALLS}"
result "click moves the pointer and clicks" $?
grep -q "^ydotoold --socket-path=${STATE}/ydotool-[0-9]*.sock$" "${CALLS}"; result "a private ydotoold is started in the state folder" $?
call 31 press_keys '{"keys":"ctrl+shift+t enter"}'
grep -qxF 'ydotool key 29:1 42:1 20:1 20:0 42:0 29:0 28:1 28:0' "${CALLS}"; result "press_keys sends key codes" $?
payload="\"; touch PWNED1; \$(touch PWNED2) \`touch PWNED3\` --file=/etc/passwd | touch PWNED4"
arg="$(python3 -I -c 'import json, sys; print(json.dumps({"text": sys.argv[1]}))' "${payload}")"
call 32 type_text "${arg}"
{ grep -qxF 'ydotool type --file -' "${CALLS}" && [[ "$(cat "${WORK}/typed")" == "${payload}" ]]; }
result "type_text passes the text on stdin, unchanged" $?
call 33 click '{"x":"1; touch PWNED5","y":2}'
jq_py 'r["result"]["isError"]'; result "click refuses coordinates that are not numbers" $?
call 34 press_keys "{\"keys\":\"ctrl+\$(touch PWNED6)\"}"
jq_py 'r["result"]["isError"]'; result "press_keys refuses unknown key names" $?
[[ -z "$(find "${WORK}" -name 'PWNED*')" ]]
rc=$?; result "no shell ran any of it (no PWNED files)" "${rc}"

# No single malformed message ends the session: each gets a JSON-RPC error (or a tool error),
# and the next request is still answered.
malformed() {  # malformed DESCRIPTION CHECK SEND...: send, check the reply, then ping
    local description="$1" check="$2"; shift 2
    # A server ended by an earlier case is started again, so each case is judged on its own.
    [[ -n "${SRV[1]:-}" ]] || { echo "  (the server had ended; starting it again)"; start_server "${SRV_ENV[@]}"; }
    "$@"
    jq_py "${check}" || { echo "  reply: ${OUT}"; result "${description}" 1; return; }
    rpc 99 ping '{}'
    jq_py 'r["id"] == 99 and r["result"] == {}' || { echo "  no answer after it: ${OUT}"; result "${description}" 1; return; }
    result "${description}" 0
}
code_is() { echo "r[\"error\"][\"code\"] == $1 and r[\"id\"] == $2"; }
deep="$(printf '[%.0s' $(seq 100000))"
malformed "a line that is not JSON: parse error, then still serving" "$(code_is -32700 None)" send_raw '{not json'
malformed "a line that is not UTF-8: parse error, then still serving" "$(code_is -32700 None)" \
    send_raw $'{"jsonrpc":"2.0","id":40,"method":"ping","x":"\xff\xfe"}'
malformed "JSON nested too deep: parse error, then still serving" "$(code_is -32700 None)" send_raw "${deep}"
malformed "an array (batch): invalid request, then still serving" "$(code_is -32600 None)" \
    send_raw '[{"jsonrpc":"2.0","id":41,"method":"ping"}]'
malformed "a bare number: invalid request, then still serving" "$(code_is -32600 None)" send_raw '42'
malformed "a method that is not a string: invalid request" "$(code_is -32600 42)" \
    send_raw '{"jsonrpc":"2.0","id":42,"method":7}'
malformed "an id that is an object: invalid request" "$(code_is -32600 None)" \
    send_raw '{"jsonrpc":"2.0","id":{"x":1},"method":"ping"}'
malformed "params that are a string: invalid params" "$(code_is -32602 43)" \
    send_raw '{"jsonrpc":"2.0","id":43,"method":"tools/call","params":"click"}'
malformed "params that are an array: invalid params" "$(code_is -32602 44)" \
    send_raw '{"jsonrpc":"2.0","id":44,"method":"tools/call","params":[1]}'
malformed "a tool name that is not a string: invalid params" "$(code_is -32602 45)" \
    rpc 45 tools/call '{"name":["click"],"arguments":{}}'
malformed "arguments that are not an object: invalid params" "$(code_is -32602 46)" \
    rpc 46 tools/call '{"name":"click","arguments":[1]}'
malformed "a click button that is not a string: tool error" 'r["result"]["isError"]' \
    call 47 click '{"x":1,"y":2,"button":["left"]}'
: > "${CALLS}"
malformed "type_text with a lone surrogate: tool error" \
    "r[\"result\"][\"isError\"] and \"surrogate\" in ${text_of}" call 48 type_text '{"text":"a\ud800b"}'
! grep -q '^ydotool type' "${CALLS}"; result "and nothing is typed" $?
malformed "press_keys with a lone surrogate: the reply still goes out" \
    "r[\"result\"][\"isError\"] and \"unknown key\" in ${text_of}" call 49 press_keys '{"keys":"\ud800"}'
touch "${WORK}/kwin-garbled"
malformed "a bug inside a tool: internal error, not method not found" "$(code_is -32603 50)" \
    call 50 list_windows '{}'
rm -f "${WORK}/kwin-garbled"

# Off stops running servers, their ydotoold and the indicator.
server_pid="${SRV_PID:-}"
helper_pid="$(ls "${STATE}/helpers")"
indicator_pid="$(ls "${STATE}/indicator")"
[[ -e "${STATE}/servers/${server_pid}" ]]; rc=$?; result "the running server is recorded" "${rc}"
python3 -I "${HELPER}" off
gone=0
for pid in "${server_pid}" "${helper_pid}" "${indicator_pid}"; do
    for _ in $(seq 30); do kill -0 "${pid}" 2>/dev/null || break; sleep 0.1; done
    kill -0 "${pid}" 2>/dev/null && gone=1
done
result "off stops the server, its ydotoold and the indicator" "${gone}"
[[ "$(python3 -I "${HELPER}" status)" == agent=off ]]; rc=$?; result "status is off after off" "${rc}"
wait "${server_pid}" 2>/dev/null; SRV_PID=""

# Clicking the tray indicator switches off.
: > "${CALLS}"
python3 -I "${HELPER}" on
item="$(sed -n 's/^tray Register //p' "${CALLS}" | tail -n1)"
python3 -I -c 'import dbus, sys; dbus.SessionBus().get_object(sys.argv[1], "/StatusNotifierItem").Activate(0, 0, dbus_interface="org.kde.StatusNotifierItem")' "${item}"
for _ in $(seq 30); do [[ "$(python3 -I "${HELPER}" status)" == agent=off ]] && break; sleep 0.1; done
[[ "$(python3 -I "${HELPER}" status)" == agent=off ]]; rc=$?; result "clicking the tray indicator switches off" "${rc}"

# The indicator is how the owner sees that Aevora Agent is on. Killed: the next call is refused.
# Ended (SIGTERM): Aevora Agent switches off.
python3 -I "${HELPER}" on
start_server AEVORA_AGENT_UINPUT="${WORK}/no-such-uinput"
call 60 list_windows '{}'
jq_py 'not r["result"]["isError"]'; result "on again: calls work" $?
: > "${CALLS}"
call 63 click '{"x":1,"y":2}'
jq_py "r[\"result\"][\"isError\"] and \"no-such-uinput is not writable\" in ${text_of}" && [[ ! -s "${CALLS}" ]]
result "input without a writable /dev/uinput: a plain message, nothing run" $?
live_indicator() { local f; for f in "${STATE}"/indicator/*; do kill -0 "${f##*/}" 2>/dev/null && echo "${f##*/}"; done; }
indicator_pid="$(live_indicator)"
kill -KILL "${indicator_pid}"
for _ in $(seq 30); do kill -0 "${indicator_pid}" 2>/dev/null || break; sleep 0.1; done
: > "${CALLS}"
call 61 list_windows '{}'
jq_py "r[\"result\"][\"isError\"] and \"Aevora Agent is off\" in ${text_of}" && [[ ! -s "${CALLS}" ]]
result "a killed tray indicator makes the next call refuse (KWin not asked)" $?
[[ "$(python3 -I "${HELPER}" status)" == agent=off ]]; rc=$?; result "and status reports off" "${rc}"
python3 -I "${HELPER}" on
indicator_pid="$(live_indicator)"
kill -TERM "${indicator_pid}"
for _ in $(seq 30); do [[ -e "${STATE}/on" ]] || break; sleep 0.1; done
[[ ! -e "${STATE}/on" ]]; rc=$?; result "an indicator that ends switches Aevora Agent off" "${rc}"
call 62 list_windows '{}'
jq_py "r[\"result\"][\"isError\"] and \"Aevora Agent is off\" in ${text_of}"; result "and the next call is refused" $?
stop_server

# No tray, no screen control: on fails and stays off.
DBUS_SESSION_BUS_ADDRESS="unix:path=${WORK}/no-bus" python3 -I "${HELPER}" on 2>/dev/null; rc=$?
[[ ${rc} -ne 0 && "$(python3 -I "${HELPER}" status)" == agent=off ]]; rc=$?; result "without a tray indicator Aevora Agent stays off" "${rc}"

# A screenshot waiting on the consent prompt is abandoned as soon as Aevora Agent is switched
# off: refused at once, long before the owner's (here delayed) answer, and no image goes out.
python3 -I "${HELPER}" on
start_server AEVORA_AGENT_UINPUT="${WORK}/no-such-uinput"
echo 6000 > "${WORK}/portal-delay-ms"
: > "${CALLS}"
printf '{"jsonrpc":"2.0","id":70,"method":"tools/call","params":{"name":"screenshot","arguments":{}}}\n' >&"${SRV[1]}"
for _ in $(seq 50); do grep -q '^portal Screenshot' "${CALLS}" && break; sleep 0.1; done
rm -f "${STATE}/on"
asked="${EPOCHREALTIME//[.,]/}"
OUT=""; IFS= read -r -t 20 OUT <&"${SRV[0]}"
answered="${EPOCHREALTIME//[.,]/}"
jq_py "r[\"result\"][\"isError\"] and \"Aevora Agent is off\" in ${text_of} and all(c[\"type\"] == \"text\" for c in r[\"result\"][\"content\"])" \
    && (( answered - asked < 3000000 ))
result "a screenshot waiting on the portal is abandoned when switched off (refused at once, no image)" $?
grep -qx 'portal Close' "${CALLS}"; result "and the abandoned portal request is closed" $?
rm -f "${WORK}/portal-delay-ms"
stop_server

# The client closing the server's input (Claude quit) while on stops the server's ydotoold.
python3 -I "${HELPER}" on
start_server AEVORA_AGENT_UINPUT="${WORK}/uinput"
call 71 click '{"x":1,"y":2}'
helper_pid="$(ls "${STATE}/helpers")"
[[ -n "${helper_pid}" ]] && kill -0 "${helper_pid}"; rc=$?; result "a click starts ydotoold" "${rc}"
stop_server
for _ in $(seq 30); do kill -0 "${helper_pid}" 2>/dev/null || break; sleep 0.1; done
! kill -0 "${helper_pid}" 2>/dev/null && [[ -z "$(ls "${STATE}/helpers")" ]]
result "closing the server's input while on stops its ydotoold" $?
python3 -I "${HELPER}" off

# Claude Desktop (in a Distrobox): the entry runs the host's server through distrobox-host-exec.
python3 -I "${HELPER}" claude-desktop-config >"${WORK}/entry.json"
grep -q '"command": "distrobox-host-exec"' "${WORK}/entry.json" && grep -q '"/usr/bin/aevora-agent-mcp"' "${WORK}/entry.json"
result "claude-desktop-config prints the distrobox-host-exec entry" $?
CONF="${XDG_CONFIG_HOME}/Claude/claude_desktop_config.json"
mkdir -p "$(dirname "${CONF}")"
printf '{"mcpServers":{"other":{"command":"x"}},"theme":"dark"}\n' > "${CONF}"
python3 -I "${HELPER}" claude-desktop-config --apply >/dev/null
python3 -I -c 'import json, sys; c = json.load(open(sys.argv[1])); sys.exit(0 if c["theme"] == "dark" and set(c["mcpServers"]) == {"other", "aevora-agent"} and c["mcpServers"]["aevora-agent"]["args"] == ["/usr/bin/aevora-agent-mcp"] else 1)' "${CONF}"
result "--apply adds the entry and keeps the rest of the configuration" $?
printf '{not json' > "${CONF}"
python3 -I "${HELPER}" claude-desktop-config --apply 2>/dev/null; rc=$?
[[ ${rc} -ne 0 && "$(cat "${CONF}")" == '{not json' ]]; rc=$?; result "--apply leaves an unreadable configuration untouched" "${rc}"
printf '{"mcpServers":{}}\n' > "${CONF}"
chmod 600 "${CONF}"
python3 -I "${HELPER}" claude-desktop-config --apply >/dev/null
[[ "$(stat -c %a "${CONF}")" == 600 ]] && grep -q '"aevora-agent"' "${CONF}"
result "--apply keeps the file's mode (0600 stays 0600)" $?
mkdir -p "${WORK}/dotfiles"
printf '{"theme":"light"}\n' > "${WORK}/dotfiles/claude.json"
chmod 640 "${WORK}/dotfiles/claude.json"
rm -f "${CONF}"
ln -s "${WORK}/dotfiles/claude.json" "${CONF}"
python3 -I "${HELPER}" claude-desktop-config --apply >/dev/null
[[ -L "${CONF}" && "$(stat -c %a "${WORK}/dotfiles/claude.json")" == 640 ]] \
    && python3 -I -c 'import json, sys; c = json.load(open(sys.argv[1])); sys.exit(0 if c["theme"] == "light" and "aevora-agent" in c["mcpServers"] else 1)' "${WORK}/dotfiles/claude.json"
result "--apply on a symlinked configuration updates its target and keeps the link" $?
[[ -z "$(find "$(dirname "${CONF}")" "${WORK}/dotfiles" -name '.claude_desktop_config.*')" ]]; rc=$?
result "--apply leaves no temporary file behind" "${rc}"

echo "aevora-agent: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
