#!/usr/bin/env bash
# One SSH connection on sbx's standard streams. Never start a listening service.
set -euo pipefail
umask 077
dir=/opt/piw/editor
[[ $(id -u) == 0 && $(uname -s) == Linux && -d /work ]] || exit 1
install -d -m 0755 /run/sshd
if [[ ${1:-} == connect ]]; then
    exec /usr/sbin/sshd -i -e -f "$dir/sshd_config"
fi
[[ ${1:-} == setup && ${2:-} =~ ^AAAA[A-Za-z0-9+/]{64}$ ]] || exit 2
mkdir -p "$dir"
exec 9>"$dir/setup.lock"
flock -w 300 9
if [[ ! -x /usr/sbin/sshd ]]; then
    source "$(dirname -- "$0")/packages.sh"
    (
        policy=/usr/sbin/policy-rc.d
        guard=$(mktemp /usr/sbin/piw-no-start.XXXXXXXX)
        cleanup() {
            if [[ $policy -ef $guard ]]; then rm -f -- "$policy"; fi
            rm -f -- "$guard"
        }
        trap cleanup EXIT
        # Do not start sshd via Debian's post-install hook. Keep existing policy intact.
        if [[ ! -e $policy ]]; then
            printf '#!/bin/sh\nexit 101\n' > "$guard"
            chmod 755 "$guard"
            ln "$guard" "$policy"
        elif "$policy" ssh start; then
            echo 'Existing policy allows service startup. Install openssh-server without starting it first.' >&2
            exit 1
        fi
        piw_install_packages openssh-server
        if command -v systemctl >/dev/null; then systemctl disable ssh.service >&2; fi
    )
fi
if [[ ! -f $dir/host ]]; then ssh-keygen -q -t ed25519 -N '' -f "$dir/host"; fi
printf 'ssh-ed25519 %s\n' "$2" > "$dir/client.tmp"
ssh-keygen -l -f "$dir/client.tmp" >/dev/null
cat > "$dir/sshd_config.tmp" <<'CONFIG'
HostKey /opt/piw/editor/host
LogLevel ERROR
AuthorizedKeysFile /opt/piw/editor/client
AllowUsers root
PermitRootLogin prohibit-password
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM yes
AllowTcpForwarding local
PermitOpen 127.0.0.1:* localhost:* [::1]:*
AllowStreamLocalForwarding local
AllowAgentForwarding no
X11Forwarding no
PrintMotd no
PrintLastLog no
Subsystem sftp internal-sftp
CONFIG
/usr/sbin/sshd -t -f "$dir/sshd_config.tmp"
mv "$dir/client.tmp" "$dir/client"
mv "$dir/sshd_config.tmp" "$dir/sshd_config"
install -m 0700 "$0" "$dir/connect.tmp"
mv "$dir/connect.tmp" "$dir/connect.sh"
ssh-keygen -y -f "$dir/host" | cut -d' ' -f1,2
