#!/usr/bin/env bash
# Acceptance cases for aevora-storage (the Aevora Storage backend) in a throwaway HOME, with a
# fake mountinfo and stand-ins for gio, flatpak, podman, busctl and the Flatpak lister. No real
# cleanup tool is ever run: every AEVORA_STORAGE_<TOOL> is set to a stand-in or to "" (absent).
# Usage: bash tools/tests/test-aevora-storage.sh [path-to-aevora-storage]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-storage}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
jq_py() {  # jq_py PYTHON-EXPRESSION < json: exit 0 when the expression (over d) is true
    python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if eval(sys.argv[1]) else 1)' "$@"
}
mkdir -p "${WORK}/bin" "${WORK}/fake"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake gio <<'BODY'
exit 0
BODY
fake flatpak <<'BODY'
exit 0
BODY
fake podman <<'BODY'
[[ "$1" == images ]] && cat "${F}/podman-images.json"
[[ "$1" == ps ]] && cat "${F}/podman-ps.json"
exit 0
BODY
fake python3 <<'BODY'
cat "${F}/flatpak-unused.json"
BODY
fake busctl <<'BODY'
case "$*" in
    *GetManagedObjects*) cat "${F}/objects.json" ;;
    *SmartGetAttributes*) cat "${F}/attrs.json" ;;
    *) exit 1 ;;
esac
BODY
F="${WORK}/fake"
export CALLS="${LOG}" F
export AEVORA_STORAGE_GIO="" AEVORA_STORAGE_FLATPAK="${WORK}/bin/flatpak" AEVORA_STORAGE_PODMAN="${WORK}/bin/podman"
export AEVORA_STORAGE_PYTHON3="${WORK}/bin/python3" AEVORA_STORAGE_BUSCTL="${WORK}/bin/busctl"
storage() { python3 "${SCRIPT}" "$@"; }
new_home() {  # a fresh HOME with documents, a cache, thumbnails and a full Trash
    export HOME="${WORK}/home$((++homes))"
    mkdir -p "${HOME}/Documents" "${HOME}/.cache/app/sub" "${HOME}/.cache/thumbnails/normal" \
        "${HOME}/.local/share/Trash/files" "${HOME}/.local/share/Trash/info"
    echo "my work" > "${HOME}/Documents/thesis.txt"
    head -c 20000 /dev/urandom > "${HOME}/.cache/app/sub/blob"
    head -c 5000 /dev/urandom > "${HOME}/.cache/thumbnails/normal/t.png"
    head -c 8000 /dev/urandom > "${HOME}/.local/share/Trash/files/old.txt"
    printf '[Trash Info]\nPath=/x/old.txt\n' > "${HOME}/.local/share/Trash/info/old.txt.trashinfo"
}
homes=0

# --- overview: bootc/ostree bind mounts of one device are one drive; virtual fs are skipped ---
new_home
M="${WORK}/mnt"; mkdir -p "${M}/sysroot" "${M}/var" "${M}/etc" "${M}/boot" "${M}/usb stick" "${M}/tmp" "${M}/snap" \
    "${WORK}/by-label"
cat > "${WORK}/mountinfo" <<EOF
52 1 0:43 / / ro,relatime shared:1 - overlay composefs ro,lowerdir+=/run/ostree
49 52 0:38 /root/ostree/deploy/default/deploy/abc.0/etc ${M}/etc rw,relatime shared:2 - btrfs /dev/fakedisk3 rw,subvol=/root
53 52 0:38 /root ${M}/sysroot ro,relatime shared:3 - btrfs /dev/fakedisk3 rw,subvol=/root
229 52 0:38 /root/ostree/deploy/default/var ${M}/var rw,relatime shared:137 master:4 - btrfs /dev/fakedisk3 rw,subvol=/root
79 52 259:2 / ${M}/boot ro,relatime shared:171 - ext4 /dev/fakedisk2 rw
90 52 8:17 / ${M}/usb\\040stick rw,relatime shared:180 - exfat /dev/fakeusb1 rw
33 52 0:30 / ${M}/tmp rw,nosuid shared:5 - tmpfs tmpfs rw
34 52 7:1 / ${M}/snap ro shared:6 - squashfs /dev/loop1 ro
EOF
ln -s /dev/fakedisk3 "${WORK}/by-label/aevora_fedora"
ln -s /dev/fakeusb1 "${WORK}/by-label/USB\\x20STICK"
export AEVORA_STORAGE_MOUNTINFO="${WORK}/mountinfo" AEVORA_STORAGE_BY_LABEL="${WORK}/by-label"
out="$(storage overview)"
jq_py 'len(d["drives"]) == 3' <<< "${out}"; result "overview: three drives (bind mounts deduped, tmpfs/overlay/squashfs skipped)" $?
jq_py '[sorted(x["mount_points"]) for x in d["drives"] if x["device"] == "/dev/fakedisk3"] == [sorted(sys.argv[2] + p for p in ("/etc", "/sysroot", "/var"))]' "${M}" <<< "${out}"
result "overview: /etc, /sysroot and /var of one device are a single entry" $?
jq_py 'not [x for x in d["drives"] if x["fstype"] in ("tmpfs", "overlay", "squashfs")]' <<< "${out}"
result "overview: no tmpfs, overlay (composefs) or squashfs entries" $?
jq_py '{x["device"]: x["label"] for x in d["drives"]} == {"/dev/fakedisk3": "aevora_fedora", "/dev/fakedisk2": "boot", "/dev/fakeusb1": "USB STICK"}' <<< "${out}"
result "overview: labels from by-label (escaped space decoded), else the mount folder name" $?
jq_py 'all(x["total_bytes"] > 0 and x["used_bytes"] + x["free_bytes"] <= x["total_bytes"] and 0 <= x["percent"] <= 100 for x in d["drives"])' <<< "${out}"
result "overview: total, used, free and percent are filled in" $?
jq_py '{c["key"]: c["bytes"] for c in d["categories"]}["documents"] > 0 and {c["key"]: c["bytes"] for c in d["categories"]}["cache"] >= 25000 and {c["key"] for c in d["categories"]} >= {"documents","downloads","pictures","videos","music","desktop","cache","trash","flatpak-data","flatpak-apps","containers"}' <<< "${out}"
result "overview: home categories with sizes (Documents, cache, Trash, Flatpak, containers...)" $?
fast="$(storage overview --drives-only)"
# Used and free bytes move between the two runs on a live disk, so the drives are compared
# by everything else (which drives, where, how big), not by their momentary fill.
python3 -c 'import json,sys
vol = {"used", "free", "percent", "used_bytes", "free_bytes", "available"}
key = lambda d: [{k: v for k, v in x.items() if k not in vol} for x in d["drives"]]
a = json.loads(sys.argv[1]); b = json.loads(sys.argv[2])
sys.exit(0 if key(a) == key(b) and "categories" not in a else 1)' "${fast}" "${out}"
result "overview --drives-only: the same drives, no home category scan" $?

# --- largest: biggest file and folder, symlinks never followed, limit and time budget ---
T="${WORK}/tree"; mkdir -p "${T}/big/deep" "${T}/small" "${WORK}/outside"
head -c 3000000 /dev/urandom > "${T}/big/deep/huge.bin"
head -c 100000 /dev/urandom > "${T}/small/a.bin"
head -c 200000 /dev/urandom > "${T}/small/b.bin"
head -c 9000000 /dev/urandom > "${WORK}/outside/enormous.bin"
ln -s "${WORK}/outside" "${T}/link-to-dir"
ln -s "${WORK}/outside/enormous.bin" "${T}/link-to-file"
out="$(storage largest --path "${T}" --limit 5)"
jq_py 'd["files"][0]["name"] == "huge.bin" and d["folders"][0]["name"] == "big"' <<< "${out}"
result "largest: finds the biggest file and the biggest folder" $?
jq_py '"enormous.bin" not in json.dumps(d) and d["total_bytes"] < 6000000 and all(f["name"] != "link-to-dir" for f in d["folders"])' <<< "${out}"
result "largest: never follows a symlink (to a folder or to a file)" $?
jq_py 'len(d["files"]) == 1 and len(d["folders"]) == 1' <<< "$(storage largest --path "${T}" --limit 1)"
result "largest: --limit caps both lists" $?
jq_py 'd["partial"] is True' <<< "$(storage largest --path "${T}" --budget 0)"
result "largest: an exhausted time budget is reported as partial" $?
jq_py 'd["path"] == sys.argv[2]' "${HOME}" <<< "$(storage largest --limit 2)"
result "largest: defaults to HOME" $?

# --- cleanable: ids and sizes ---
# Dangling images that a container uses (counted by podman, or listed by podman ps) are kept by
# prune, so they are not counted: only aaaa and bbbb are.
echo '[{"Id":"aaaaaaaaaaaaaaaa","Size":5000,"Containers":0},{"Id":"bbbbbbbbbbbbbbbb","Size":7000},
 {"Id":"cccccccccccccccc","Size":90000,"Containers":1},{"Id":"dddddddddddddddd","Size":80000,"Containers":0}]' > "${F}/podman-images.json"
echo '[{"Id":"c1","ImageID":"dddddddddddddddd","State":"exited"}]' > "${F}/podman-ps.json"
echo '{"user":[{"ref":"runtime/org.old.Platform/x86_64/1","bytes":300}],"system":[]}' > "${F}/flatpak-unused.json"
out="$(storage cleanable)"
jq_py '{i["id"] for i in d["items"]} == {"user-cache","thumbnails","trash","flatpak-unused","podman-images"}' <<< "${out}"
result "cleanable: lists cache, thumbnails, trash, Flatpak and podman candidates by id" $?
jq_py '{i["id"]: i["bytes"] for i in d["items"]}["podman-images"] == 12000 and {i["id"]: i["bytes"] for i in d["items"]}["flatpak-unused"] == 300 and {i["id"]: i["bytes"] for i in d["items"]}["trash"] > 0' <<< "${out}"
result "cleanable: sizes from podman, the Flatpak lister and the Trash" $?
jq_py '{i["id"]: i for i in d["items"]}["podman-images"]["count"] == 2' <<< "${out}"
result "cleanable: dangling images a container still uses are not counted (prune keeps them)" $?
jq_py '{i["id"]: i for i in d["items"]}["trash"]["paths"] == [sys.argv[2] + "/.local/share/Trash/files", sys.argv[2] + "/.local/share/Trash/info"]' "${HOME}" <<< "${out}"
result "cleanable: the Trash item names exactly the folders clean empties (files, info)" $?

# --- clean: refuses without --confirm, as an unknown id, or through a symlink ---
storage clean user-cache > "${WORK}/o" 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/.cache/app/sub/blob" ]] && grep -q confirm "${WORK}/o"; }
result "clean: refuses without --confirm and deletes nothing" $?
storage clean documents --confirm > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]]; }; result "clean: an unknown id is refused" $?

new_home
rm -rf "${HOME}/.cache"; ln -s "${HOME}/Documents" "${HOME}/.cache"
storage clean user-cache --confirm > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]]; }
result "clean: refuses a ~/.cache that is a symlink to Documents (nothing deleted)" $?
storage clean thumbnails --confirm > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]]; }
result "clean: refuses thumbnails reached through that symlink" $?

new_home
rm -rf "${HOME}/.cache/thumbnails"; ln -s "${HOME}/Documents" "${HOME}/.cache/thumbnails"
storage clean thumbnails --confirm > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]]; }
result "clean: refuses a thumbnails folder that is a symlink out" $?

new_home
rm -rf "${HOME}/.local/share/Trash/files"; ln -s "${HOME}/Documents" "${HOME}/.local/share/Trash/files"
storage clean trash --confirm > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]]; }
result "clean: refuses a Trash whose files folder is a symlink out" $?

new_home
ln -s "${HOME}/Documents" "${HOME}/.cache/docs-link"
out="$(storage clean user-cache --confirm)"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ ! -e "${HOME}/.cache/app" ]] && [[ ! -L "${HOME}/.cache/docs-link" ]] \
    && [[ -s "${HOME}/Documents/thesis.txt" ]] && [[ -s "${HOME}/.cache/thumbnails/normal/t.png" ]] \
    && jq_py 'd["freed_bytes"] >= 20000' <<< "${out}"; }
result "clean user-cache: empties ~/.cache, removes a link inside without following it, keeps thumbnails" $?

new_home
out="$(storage clean thumbnails --confirm)"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ ! -e "${HOME}/.cache/thumbnails/normal" ]] && [[ -d "${HOME}/.cache/thumbnails" ]] \
    && [[ -s "${HOME}/.cache/app/sub/blob" ]]; }
result "clean thumbnails: empties only the thumbnails folder" $?

new_home
mkdir -p "${HOME}/.local/share/Trash/expunged/x"
: > "${LOG}"
# gio is present here: emptying with it would also empty .Trash-UID folders on other drives.
out="$(AEVORA_STORAGE_GIO="${WORK}/bin/gio" storage clean trash --confirm)"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ -z "$(ls -A "${HOME}/.local/share/Trash/files")" ]] \
    && [[ -z "$(ls -A "${HOME}/.local/share/Trash/info")" ]] && [[ -d "${HOME}/.local/share/Trash/files" ]] \
    && [[ -d "${HOME}/.local/share/Trash/expunged/x" ]] && [[ ! -s "${LOG}" ]] \
    && [[ -s "${HOME}/Documents/thesis.txt" ]] && [[ -s "${HOME}/.cache/app/sub/blob" ]] \
    && jq_py 'd["freed_bytes"] >= 8000' <<< "${out}"; }
result "clean trash: empties only Trash/files and Trash/info itself, never runs gio" $?

# Flatpak: exactly the refs named (as the dialog lists them), each re-checked as still unused.
: > "${LOG}"
out="$(storage clean flatpak-unused --confirm --ref runtime/org.old.Platform/x86_64/1 --ref runtime/org.now.Used/x86_64/2)"; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -qx 'flatpak uninstall --user --noninteractive runtime/org.old.Platform/x86_64/1' "${LOG}" \
    && [[ $(grep -c '^flatpak' "${LOG}") -eq 1 ]] \
    && jq_py 'd["skipped"] == ["runtime/org.now.Used/x86_64/2"] and d["freed_bytes"] == 300' <<< "${out}"; }
result "clean flatpak-unused: uninstalls only the named refs still unused, skips the rest" $?
: > "${LOG}"
storage clean flatpak-unused --confirm > "${WORK}/o"; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q '^flatpak' "${LOG}" && jq_py '"error" in d' < "${WORK}/o"; }
result "clean flatpak-unused: without --ref it removes nothing (no --unused fallback)" $?
: > "${LOG}"
storage clean flatpak-unused --confirm --ref=--all > /dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q '^flatpak' "${LOG}"; }
result "clean flatpak-unused: a --ref that is not a Flatpak ref is refused" $?
: > "${LOG}"
storage clean podman-images --confirm > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -qx 'podman image prune -f' "${LOG}" && [[ $(wc -l < "${LOG}") -eq 1 ]]; }
result "clean podman-images: runs only podman image prune -f" $?
: > "${LOG}"
storage clean podman-images > /dev/null 2>&1
[[ ! -s "${LOG}" ]]; result "clean podman-images without --confirm runs nothing" $?

# --- clean: the risky paths ---
for h in "/" "" "//"; do
    HOME="${h}" storage clean user-cache --confirm > "${WORK}/o" 2>&1; rc=$?
    { [[ ${rc} -eq 2 ]] && jq_py '"error" in d' < "${WORK}/o"; }
    result "clean: HOME='${h}' is refused (exit 2, JSON error)" $?
done

new_home
chmod 000 "${HOME}/.cache"
storage clean user-cache --confirm > "${WORK}/o" 2>&1; rc=$?
chmod 755 "${HOME}/.cache"
{ [[ ${rc} -eq 2 ]] && jq_py '"error" in d' < "${WORK}/o" && [[ -s "${HOME}/.cache/app/sub/blob" ]]; }
result "clean: a folder it cannot open is a JSON error (exit 2), never a traceback" $?

new_home
if unshare -r true 2> /dev/null; then
    unshare -r python3 "${SCRIPT}" clean user-cache --confirm > "${WORK}/o" 2>&1; rc=$?
    { [[ ${rc} -eq 2 ]] && jq_py '"root" in d["error"]' < "${WORK}/o" && [[ -s "${HOME}/.cache/app/sub/blob" ]]; }
    result "clean: refused as root (uid 0 in a user namespace), nothing deleted" $?
else
    echo "skip clean as root: unshare -r is not allowed here"
fi

new_home
for d in "${HOME}/.local/share/Trash/files" "${HOME}/.cache/thumbnails"; do
    ln -s "${HOME}/Documents" "${d}/docs-link"
    ln -s "${HOME}/Documents/thesis.txt" "${d}/thesis-link"
done
storage clean trash --confirm > /dev/null && storage clean thumbnails --confirm > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ -s "${HOME}/Documents/thesis.txt" ]] \
    && [[ -z "$(ls -A "${HOME}/.local/share/Trash/files")" ]] && [[ -z "$(ls -A "${HOME}/.cache/thumbnails")" ]]; }
result "clean trash and thumbnails: symlinks inside are removed as links, their targets kept" $?

# A mount inside ~/.cache (a bind mount on the same filesystem, and a tmpfs: another device) is
# never entered or removed. Real mounts in a user+mount namespace when allowed, else simulated.
new_home
mkdir -p "${WORK}/bound" "${HOME}/.cache/bindmnt" "${HOME}/.cache/tmpmnt"
echo keep > "${WORK}/bound/precious.txt"
if unshare -rm unshare -U --map-user="$(id -u)" --map-group="$(id -g)" true 2> /dev/null; then
    cat > "${WORK}/in-ns.sh" <<'NS'
# in-ns.sh BOUND HOME UID GID SCRIPT OUT: mount, clean as UID (not root), check the tmpfs file
mount --bind "$1" "$2/.cache/bindmnt" && mount -t tmpfs tmpfs "$2/.cache/tmpmnt" || exit 3
echo keep > "$2/.cache/tmpmnt/on-tmpfs.txt"
unshare -U --map-user="$3" --map-group="$4" python3 "$5" clean user-cache --confirm > "$6" || exit 4
test -s "$2/.cache/tmpmnt/on-tmpfs.txt"
NS
    unshare -rm bash "${WORK}/in-ns.sh" "${WORK}/bound" "${HOME}" "$(id -u)" "$(id -g)" "${SCRIPT}" "${WORK}/o"; rc=$?
    { [[ ${rc} -eq 0 ]] && [[ -s "${WORK}/bound/precious.txt" ]] && [[ ! -e "${HOME}/.cache/app" ]] \
        && jq_py 'sorted(d["skipped"]) == sorted(sys.argv[2] + n for n in ("/.cache/bindmnt", "/.cache/tmpmnt"))' "${HOME}" < "${WORK}/o"; }
    result "clean user-cache: a bind mount and a tmpfs mounted inside are skipped and kept (real mounts)" $?
else
    echo "note: user+mount namespaces are not allowed here; simulating the mount by st_dev"
    echo keep > "${HOME}/.cache/bindmnt/precious.txt"
    python3 - "${SCRIPT}" "${HOME}" <<'PY'
import importlib.machinery, importlib.util, os, sys
loader = importlib.machinery.SourceFileLoader("aevora_storage", sys.argv[1])
mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(mod)
real_stat = os.stat
def fake_stat(path, *a, **k):  # bindmnt looks like another device's root
    st = real_stat(path, *a, **k)
    if path == "bindmnt" and k.get("dir_fd") is not None:
        st = os.stat_result(st[:2] + (st.st_dev + 1,) + st[3:])
    return st
mod.os.stat = fake_stat
freed, errors, skipped = mod.empty_dir(sys.argv[2], ".cache", ("thumbnails",))
ok = skipped == [os.path.join(os.path.realpath(sys.argv[2]), ".cache", "bindmnt")]
sys.exit(0 if ok else 1)
PY
    rc=$?
    { [[ ${rc} -eq 0 ]] && [[ -s "${HOME}/.cache/bindmnt/precious.txt" ]] && [[ ! -e "${HOME}/.cache/app" ]]; }
    result "clean user-cache: an entry on another device is skipped and kept (simulated)" $?
fi

# --- health: UDisks2 over busctl ---
cat > "${F}/objects.json" <<'EOF'
{"type":"a{oa{sa{sv}}}","data":[{
 "/org/freedesktop/UDisks2/drives/NV1":{"org.freedesktop.UDisks2.Drive":{"Model":{"type":"s","data":"Fast NVMe"},"Id":{"type":"s","data":"Fast-NVMe-1"},"Size":{"type":"t","data":1000}},
  "org.freedesktop.UDisks2.NVMe.Controller":{"SmartUpdated":{"type":"t","data":1},"SmartCriticalWarning":{"type":"as","data":["spare"]},"SmartPowerOnHours":{"type":"t","data":10},"SmartTemperature":{"type":"q","data":310}}},
 "/org/freedesktop/UDisks2/drives/HD1":{"org.freedesktop.UDisks2.Drive":{"Model":{"type":"s","data":"Spinning"},"Id":{"type":"s","data":"Spinning-1"},"RotationRate":{"type":"i","data":7200}},
  "org.freedesktop.UDisks2.Drive.Ata":{"SmartSupported":{"type":"b","data":true},"SmartEnabled":{"type":"b","data":true},"SmartUpdated":{"type":"t","data":1},"SmartFailing":{"type":"b","data":false},"SmartTemperature":{"type":"d","data":313.15},"SmartPowerOnSeconds":{"type":"t","data":7200},"SmartNumBadSectors":{"type":"x","data":0},"SmartNumAttributesFailing":{"type":"i","data":0}}},
 "/org/freedesktop/UDisks2/drives/USB1":{"org.freedesktop.UDisks2.Drive":{"Model":{"type":"s","data":"Stick"},"Id":{"type":"s","data":"Stick-1"},"Removable":{"type":"b","data":true}}},
 "/org/freedesktop/UDisks2/block_devices/sda":{"org.freedesktop.UDisks2.Block":{"Drive":{"type":"o","data":"/org/freedesktop/UDisks2/drives/HD1"},"PreferredDevice":{"type":"ay","data":[47,100,101,118,47,115,100,97,0]}}}
}]}
EOF
echo '{"type":"a{sv}","data":[{"avail_spare":{"type":"y","data":5},"spare_thresh":{"type":"y","data":10},"percent_used":{"type":"y","data":40}}]}' > "${F}/attrs.json"
out="$(storage health)"
jq_py '{x["id"]: x["status"] for x in d["drives"]} == {"Fast-NVMe-1": "failing", "Spinning-1": "good", "Stick-1": "unavailable"}' <<< "${out}"
result "health: NVMe critical warning is failing, healthy ATA is good, no SMART is unavailable" $?
jq_py '[x for x in d["drives"] if x["id"] == "Spinning-1"][0]["device"] == "/dev/sda" and [x for x in d["drives"] if x["id"] == "Spinning-1"][0]["temperature_c"] == 40.0 and [x for x in d["drives"] if x["id"] == "Fast-NVMe-1"][0]["available_spare"] == 5' <<< "${out}"
result "health: device, temperature in Celsius and NVMe attributes are read" $?
jq_py 'd["available"] is False and d["drives"] == []' <<< "$(AEVORA_STORAGE_BUSCTL="" storage health)"
result "health: without busctl it reports unavailable" $?

# --- static: no disk-destroying or privilege code paths exist in the tool ---
! grep -nwE 'mkfs|mkfs\.[a-z0-9]+|wipefs|parted|sgdisk|fdisk|sfdisk|blkdiscard|sudo|pkexec|su|doas' "${SCRIPT}"
result "static: no mkfs, wipefs, parted, sgdisk, fdisk, sudo or pkexec" $?
! grep -nE '"dd"|rm -rf|shell=True|os\.system|os\.popen|"rm"' "${SCRIPT}"
result "static: no dd, rm -rf, shell or os.system" $?
! grep -n 'rmtree' "${SCRIPT}"
result "static: no rmtree (it descends into mount points); deleting goes through directory fds" $?
awk '/^(def|class) /{fn=$2} /os\.(unlink|rmdir|remove)\b|\.attempt\(/{ if (fn !~ /^Emptier/) bad=1 } END{exit bad}' "${SCRIPT}"
result "static: unlink and rmdir only inside Emptier" $?
awk '/^def /{fn=$2} /empty_dir\(/ && !/^def /{ if (fn !~ /^(clean_folder|clean_trash)\(/) bad=1 } END{exit bad}' "${SCRIPT}"
result "static: empty_dir is only called by the cache and trash cleaners" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
