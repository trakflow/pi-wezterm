#!/usr/bin/env bash
# Each archive is staged by the Windows launcher. Validate again inside the guest.
set -euo pipefail
umask 077
cd -- "$1"
shift
[[ $(id -u) == 0 && $PWD == /opt/piw/shell-* && $# == 3 ]] || exit 1
tools=(starship zoxide fzf)
for tool in "${tools[@]}"; do
    [[ $1 =~ ^[0-9a-f]{64}$ ]] || exit 1
    printf '%s  %s.tar.gz\n' "$1" "$tool" | sha256sum --check --strict
    shift
done
mkdir -p bin
for tool in "${tools[@]}"; do
    tar -xzf "$tool.tar.gz" -C bin "$tool"
    chmod 755 "bin/$tool"
    "bin/$tool" --version
done
ln -s "$PWD" "/opt/piw/next-shell-$$"
mv -Tf "/opt/piw/next-shell-$$" /opt/piw/shell
