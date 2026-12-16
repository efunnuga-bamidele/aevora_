# shellcheck shell=bash
# novrin-server restore: bring an app's folder back from the nightly backups (the work is in
# commands.d/backup.sh). A dry run unless --yes; the current folder is moved aside, never deleted.
#:   novrin-server restore <id> [--snapshot <ID>] [--yes]
#:                                           what a restore of <id> brings back; --yes does it
# shellcheck source=/dev/null
source "${SHARE}/commands.d/backup.sh"
cmd_main() { bk_restore "$@"; }
