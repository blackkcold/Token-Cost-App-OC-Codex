#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -x /opt/homebrew/bin/openssl ]]; then
  openssl_bin=/opt/homebrew/bin/openssl
elif [[ -x /usr/local/opt/openssl/bin/openssl ]]; then
  openssl_bin=/usr/local/opt/openssl/bin/openssl
else
  openssl_bin="$(command -v openssl)"
fi
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
"$openssl_bin" genpkey -algorithm ED25519 -out "$work/key.pem"
"$openssl_bin" genpkey -algorithm ED25519 -out "$work/wrong.pem"
"$openssl_bin" pkey -in "$work/key.pem" -pubout -out "$work/pub.pem"
"$openssl_bin" pkey -in "$work/key.pem" -pubout -outform DER | tail -c 32 | "$openssl_bin" base64 -A > "$work/pin"
"$openssl_bin" pkey -in "$work/wrong.pem" -pubout -outform DER | tail -c 32 | "$openssl_bin" base64 -A > "$work/wrong-pin"
export UPDATE_MANIFEST_PRIVATE_KEY_PEM="$(cat "$work/key.pem")"
export UPDATE_MANIFEST_PUBLIC_KEY_B64="$(cat "$work/pin")"
fields=(v1.4.3 com.yanghaoran.CodexTokenCost arm64 release.zip 12345 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
# Independent canonical construction matching UpdateChecker.swift.
printf '%s\n%s\n%s\n%s\n%s\n%s\n' "${fields[@]}" > "$work/canonical"
bash "$root/script/sign_update_manifest.sh" "${fields[@]}" | "$openssl_bin" base64 -d -A > "$work/sig"
[[ "$(wc -c < "$work/sig" | tr -d ' ')" == 64 ]]
"$openssl_bin" pkeyutl -verify -rawin -pubin -inkey "$work/pub.pem" -in "$work/canonical" -sigfile "$work/sig"
printf x >> "$work/canonical"
if "$openssl_bin" pkeyutl -verify -rawin -pubin -inkey "$work/pub.pem" -in "$work/canonical" -sigfile "$work/sig" >/dev/null 2>&1; then
  echo "Tampered canonical payload unexpectedly verified" >&2; exit 1
fi
if UPDATE_MANIFEST_PUBLIC_KEY_B64="$(cat "$work/wrong-pin")" bash "$root/script/sign_update_manifest.sh" "${fields[@]}" >/dev/null 2>&1; then
  echo "Wrong public pin unexpectedly succeeded" >&2; exit 1
fi
if UPDATE_MANIFEST_PRIVATE_KEY_PEM= bash "$root/script/sign_update_manifest.sh" "${fields[@]}" >/dev/null 2>&1; then
  echo "Missing key unexpectedly succeeded" >&2; exit 1
fi
echo 'Manifest signing regression: canonical bytes, tamper rejection, wrong pin and missing key passed'
