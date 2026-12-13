#!/bin/bash
set -euo pipefail

account="$(/usr/bin/id -un)"
[[ "$account" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]]
has_scoped_rule() {
    LC_ALL=C /usr/bin/sudo -n -k -ll 2>/dev/null | /usr/bin/awk '
        /^Sudoers entry: / { active = ($0 == "Sudoers entry: /private/etc/sudoers.d/keep-mac-awake") }
        active && /^[[:space:]]+RunAsUsers: root$/ { root = 1 }
        active && /^[[:space:]]+Options: !authenticate$/ { nopasswd = 1 }
        active && /^[[:space:]]+\/usr\/bin\/pmset -a disablesleep 0$/ { off = 1 }
        active && /^[[:space:]]+\/usr\/bin\/pmset -a disablesleep 1$/ { on = 1 }
        END { exit !(root && nopasswd && off && on) }
    '
}

if has_scoped_rule; then
    exit 0
fi

root_script="$(cat <<'ROOT_SCRIPT'
set -eu
rule_dir=/private/etc/sudoers.d
rule="$rule_dir/keep-mac-awake"
staging_dir="$(/usr/bin/mktemp -d "$rule_dir/.awake.XXXXXX")"
staged="$staging_dir/rule"
cleanup() {
    /bin/rm -f "$staged"
    /bin/rmdir "$staging_dir"
}
trap cleanup EXIT

/usr/bin/printf '%s ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n' "$1" > "$staged"
/usr/sbin/chown root:wheel "$staged"
/bin/chmod 0440 "$staged"
/usr/sbin/visudo -c -q -f "$staged"

if [ -e "$rule" ]; then
    /usr/bin/cmp -s "$staged" "$rule" || exit 2
else
    /bin/ln "$staged" "$rule"
    if ! /usr/sbin/visudo -c -q; then
        /bin/rm -f "$rule"
        exit 3
    fi
fi
ROOT_SCRIPT
)"

/usr/bin/osascript - "$account" "$root_script" <<'APPLESCRIPT'
on run arguments
    set loginName to item 1 of arguments
    set scriptBody to item 2 of arguments
    set installCommand to "/bin/sh -c " & quoted form of scriptBody & " keep-mac-awake " & quoted form of loginName
    do shell script installCommand with prompt "Keep Mac Awake needs one-time approval to switch the macOS sleep setting with the lid closed." with administrator privileges
end run
APPLESCRIPT

has_scoped_rule
