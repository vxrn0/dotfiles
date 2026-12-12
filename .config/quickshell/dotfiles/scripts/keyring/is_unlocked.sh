#!/usr/bin/env bash
if command -v dots-keyring-is-unlocked >/dev/null 2>&1; then
    exec dots-keyring-is-unlocked "$@"
fi
locked_state=$(busctl --user get-property org.freedesktop.secrets \
    /org/freedesktop/secrets/collection/login \
    org.freedesktop.Secret.Collection Locked)
if [[ "${locked_state}" == "b false" ]]; then
    echo 'Keyring is unlocked' >&2
    exit 0
else
    echo 'Keyring is locked' >&2
    exit 1
fi
