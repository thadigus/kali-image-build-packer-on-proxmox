#!/usr/bin/env sh
# Renovate runs this after bumping kali_version, to pin the new ISO's checksum from Kali's SHA256SUMS.
set -eu
template=${1:-kali-base-install.pkr.hcl}
version=$(sed -n 's/^ *kali_version *= *"\([^"]*\)".*/\1/p' "$template")
[ -n "$version" ] || { echo "no kali_version in $template" >&2; exit 1; }
iso="kali-linux-$version-installer-amd64.iso"
sum=$(curl -fsS "https://kali.download/base-images/kali-$version/SHA256SUMS" | awk -v iso="$iso" '$2 == iso { print $1 }')
case $sum in *[!0-9a-f]*) sum= ;; esac
[ ${#sum} -eq 64 ] || { echo "no checksum for $iso" >&2; exit 1; }
sed -i.bak "s|^\( *kali_iso_checksum *= *\"\)sha256:[0-9a-f]*\"|\1sha256:$sum\"|" "$template"
rm -f "$template.bak"
grep -q "^ *kali_iso_checksum *= *\"sha256:$sum\"" "$template" || { echo "kali_iso_checksum not updated in $template" >&2; exit 1; }
echo "$iso -> sha256:$sum"
