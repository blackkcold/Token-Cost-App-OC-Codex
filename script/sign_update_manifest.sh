#!/usr/bin/env bash
# Sign the exact updater canonical bytes using an Ed25519 key and verify the
# result against the installed application's pinned raw public key.
set -euo pipefail
set +x
umask 077
if [[ $# -ne 6 ]]; then
  echo "Expected six canonical manifest fields" >&2
  exit 2
fi
: "${UPDATE_MANIFEST_PRIVATE_KEY_PEM:?Missing update manifest signing key}"
: "${UPDATE_MANIFEST_PUBLIC_KEY_B64:?Missing update manifest public key}"
# Apple LibreSSL does not support modern Ed25519 pkeyutl sign/verify.
if [[ -x /opt/homebrew/bin/openssl ]]; then
  openssl_bin=/opt/homebrew/bin/openssl
elif [[ -x /usr/local/opt/openssl/bin/openssl ]]; then
  openssl_bin=/usr/local/opt/openssl/bin/openssl
else
  openssl_bin="$(command -v openssl)"
fi
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
# One-shot Ed25519 in OpenSSL 4 requires a regular mmap-able input file.
# Only public manifest data, public key, and signature are placed on disk.
printf '%s\n' "$@" > "$work/payload"
env -u UPDATE_MANIFEST_PRIVATE_KEY_PEM python3 - "$work/public.der" <<'PY'
import base64
import os
import sys
key = base64.b64decode(os.environ["UPDATE_MANIFEST_PUBLIC_KEY_B64"], validate=True)
if len(key) != 32:
    raise ValueError("Ed25519 public key must be 32 bytes")
# RFC 8410 SubjectPublicKeyInfo for raw Ed25519 key.
with open(sys.argv[1], "wb") as f:
    f.write(bytes.fromhex("302a300506032b6570032100") + key)
PY
"$openssl_bin" pkeyutl -sign -rawin \
  -inkey <(printf '%s' "$UPDATE_MANIFEST_PRIVATE_KEY_PEM") \
  -in "$work/payload" -out "$work/signature"
"$openssl_bin" pkeyutl -verify -rawin -pubin -keyform DER \
  -inkey "$work/public.der" -in "$work/payload" -sigfile "$work/signature" >/dev/null
"$openssl_bin" base64 -A -in "$work/signature"
