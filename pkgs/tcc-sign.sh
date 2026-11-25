set -euo pipefail

state=${TCC_SIGN_STATE:-/var/db/tcc-codesign}
out=${TCC_SIGN_OUT:-/usr/local/libexec/tcc-signed}
kc=$state/signing.keychain-db
cn=tcc-codesign-local

mkdir -p "$state" "$out"
chmod 700 "$state"

if [ ! -f "$kc" ]; then
  echo "tcc-sign: creating persistent self-signed code-signing identity in $state" >&2
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  /usr/bin/openssl rand -hex 24 > "$state/password"
  chmod 600 "$state/password"
  cat > "$work/req.cnf" <<EOF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$cn
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
EOF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 36500 \
    -config "$work/req.cnf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/id.p12" -passout pass:p12
  /usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 \
    | sed 's/.*=//; s/://g' > "$state/sha1"
  pw=$(cat "$state/password")
  /usr/bin/security create-keychain -p "$pw" "$kc"
  /usr/bin/security set-keychain-settings "$kc"
  /usr/bin/security unlock-keychain -p "$pw" "$kc"
  /usr/bin/security import "$work/id.p12" -k "$kc" -P p12 -T /usr/bin/codesign >/dev/null
  /usr/bin/security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$kc" >/dev/null
fi

/usr/bin/security unlock-keychain -p "$(cat "$state/password")" "$kc"
hash=$(cat "$state/sha1")

orig=()
while IFS= read -r line; do
  line=${line#*\"}; orig+=("${line%\"*}")
done < <(/usr/bin/security list-keychains -d user)
/usr/bin/security list-keychains -d user -s "${orig[@]}" "$kc"
restore() { /usr/bin/security list-keychains -d user -s "${orig[@]}"; }
trap 'restore; rm -rf "${work:-}"' EXIT

while [ $# -ge 2 ]; do
  id=$1 src=$2; shift 2
  dst=$out/$id
  if [ -x "$dst" ] && [ "$(cat "$dst.source" 2>/dev/null)" = "$src" ]; then
    continue
  fi
  tmp=$(mktemp "$out/.$id.XXXXXX")
  cp "$src" "$tmp"
  chmod 755 "$tmp"
  /usr/bin/codesign --force --sign "$hash" --identifier "$id" "$tmp"
  mv -f "$tmp" "$dst"
  printf '%s\n' "$src" > "$dst.source"
  echo "tcc-sign: $dst <- $src" >&2
done
