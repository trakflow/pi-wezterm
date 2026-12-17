#!/usr/bin/env bash
# Run from the guest, outside project folders. Only replace a verified binary.
set -euo pipefail
umask 077
base=/opt/piw
home="$base/mise"
bin="$home/bin/mise"
link=/usr/local/bin/mise
cd "$base"
case ${1:-} in
    ensure) if [[ -x $bin ]]; then exit 0; fi ;;
    update) ;;
    *) echo 'Expected mise.sh ensure or update.' >&2; exit 2 ;;
esac
[[ $(uname -m) == x86_64 ]] || { echo 'Mise requires the x64 shell kit.' >&2; exit 1; }
mkdir -p "$home/bin"
exec 8>"$home/install.lock"
flock -w 300 8
if [[ $1 == ensure && -x $bin ]]; then exit 0; fi
stage=$(mktemp -d "$home/stage-XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cd "$stage"
url=https://github.com/jdx/mise/releases
fetch=(curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https'
       --connect-timeout 15 --max-time 240 --retry 2 --retry-max-time 300)
"${fetch[@]}" "$url/latest/download/SHASUMS256.txt" -o mise-checksums
read -r digest archive < <(awk '$2 ~ /^([.][\/])?mise-v[0-9]+[.][0-9]+[.][0-9]+-linux-x64[.]tar[.]gz$/ { print $1, $2; exit }' mise-checksums) ||
    { echo 'Missing stable Linux x64 mise archive.' >&2; exit 1; }
archive=${archive#./}
version=${archive#mise-v}
version=${version%-linux-x64.tar.gz}
[[ $digest =~ ^[0-9a-f]{64}$ && $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    { echo 'Invalid mise release metadata.' >&2; exit 1; }
current=''
if [[ -x $bin ]]; then current=$("$bin" --version 2>/dev/null || true); fi
if [[ $current == "$version "* ]]; then echo "mise $version is current."; exit 0; fi
echo "Installing mise $version inside the sandbox..."
"${fetch[@]}" "$url/download/v$version/$archive" -o mise.tar.gz
printf '%s  mise.tar.gz\n' "$digest" | sha256sum --check --strict
tar -xOzf mise.tar.gz mise/bin/mise > mise
chmod 755 mise
[[ $(./mise --version) == "$version "* ]] || { echo 'Unexpected mise binary version.' >&2; exit 1; }
mv -Tf mise "$bin"
# Also expose the binary to VS Code terminals and direct sandbox shells.
# Leave a pre-existing user installation alone.
if [[ -d ${link%/*} && ! -e $link && ! -L $link ]]; then ln -s "$bin" "$link"; fi
