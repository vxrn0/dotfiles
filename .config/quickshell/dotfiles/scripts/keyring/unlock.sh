#!/usr/bin/env bash
if command -v dots-keyring-unlock >/dev/null 2>&1; then
    exec dots-keyring-unlock "$@"
fi
# Based on https://unix.stackexchange.com/a/602935

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Skip if already unlocked
if "${SCRIPT_DIR}/is_unlocked.sh"; then
    exit 1
fi

# Prompt for password if not provided
if [[ -z "${UNLOCK_PASSWORD}" ]]; then
    echo -n 'Login password: ' >&2
    # `return` at top level only prints an error and continues, which used to restart
    # the keyring with an empty password and report success.
    read -rs UNLOCK_PASSWORD || { echo 'No password given' >&2; exit 1; }
fi
if [[ -z "${UNLOCK_PASSWORD}" ]]; then
    echo 'Empty password' >&2
    exit 1
fi

# Unlock
killall -q -u "$(whoami)" gnome-keyring-daemon
eval $(echo -n "${UNLOCK_PASSWORD}" \
           | gnome-keyring-daemon --daemonize --login \
           | sed -e 's/^/export /')
unset UNLOCK_PASSWORD
echo '' >&2
