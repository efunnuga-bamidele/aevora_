#!/usr/bin/env bash
# Print the bootc-image-builder config.toml for the Aevora installer (an Anaconda ISO).
#
#   bash tools/installer-config.sh > config.toml
#
# - Language and keyboard screens on; no account screen (plasma-setup creates the account).
# - A kickstart whose %pre runs desktop/installer/aevora-disk-guard on a text console before
#   Anaconda's screens: the person picks the disk and types ERASE (or ERASE WINDOWS); the guard
#   writes /tmp/aevora-storage.ks, which the kickstart then %includes (FIXES I1-I3).
#   bootc-image-builder adds the rest itself: the ostreecontainer line for the image on the
#   stick and its own %post. With user kickstart contents it adds no partitioning; without
#   them it would write "clearpart --all" + autopart and install unattended, so these
#   contents must stay.
# The guard is inlined: bootc-image-builder ships only the kickstart on the ISO.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
GUARD="${HERE}/../desktop/installer/aevora-disk-guard"

# The guard goes inside a TOML literal string (''' ... ''') and a kickstart %pre section
# (a line starting with % would end it) through a quoted heredoc.
if grep -qE "'''|^[[:space:]]*%|^AEVORA_GUARD_END$" "${GUARD}"; then
    echo "installer-config: ${GUARD} contains ''', a line starting with % or the heredoc end marker" >&2
    exit 1
fi

cat <<'EOF'
# Aevora installer: language and keyboard screens on; no account screen
# (plasma-setup creates the account on first start).
[customizations.installer.modules]
enable = ["org.fedoraproject.Anaconda.Modules.Localization"]
disable = ["org.fedoraproject.Anaconda.Modules.Users"]

# Disk choice in plain words before the installer starts (aevora-disk-guard, FIXES I1-I3).
[customizations.installer.kickstart]
contents = '''
%pre --interpreter=/usr/bin/bash --erroronfail
cat > /tmp/aevora-disk-guard <<'AEVORA_GUARD_END'
EOF
cat "${GUARD}"
cat <<'EOF'
AEVORA_GUARD_END
bash /tmp/aevora-disk-guard --console
%end
%include /tmp/aevora-storage.ks
'''
EOF
