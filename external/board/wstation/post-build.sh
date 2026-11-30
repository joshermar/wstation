#!/bin/sh

set -eu

# Refuse to build an image that would boot without WiFi credentials or with a
# root account we cannot log in to.
missing=
for var in BR_ROOT_PWD BR_WLAN_NET BR_WLAN_PSK; do
    eval "value=\${$var-}"
    if [ -z "$value" ]; then
        missing="${missing} ${var}"
    fi
done

if [ -n "$missing" ]; then
    echo "ERROR: required variable(s) not set:${missing}" >&2
    echo "ERROR: define them in .env before building (see README)." >&2
    exit 1
fi

# Escape characters that are special in a sed replacement (backslash, '&') and
# the delimiters used below ('/' and '|'), so a value lands in the file verbatim.
sed_escape() {
    printf '%s' "$1" | sed -e 's/[\\\/&|]/\\&/g'
}

# Generate a SHA-512 crypt hash using openssl
hash=$(openssl passwd -6 "$BR_ROOT_PWD")
escaped_hash=$(sed_escape "$hash")

# Inject the hash into the target's /etc/shadow
sed -i "s/^root:[^:]*:/root:${escaped_hash}:/" "${TARGET_DIR}/etc/shadow"

# Generate a PSK config fragment and append to target's wpa_supplicant.conf
wpa_passphrase "$BR_WLAN_NET" "$BR_WLAN_PSK" >> "${TARGET_DIR}"/etc/wpa_supplicant.conf
