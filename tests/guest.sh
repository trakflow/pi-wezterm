#!/usr/bin/env bash
# Run with Git Bash on Windows. Every sandbox command is a test double.
set -euo pipefail
cd "$(dirname "$0")/.."
bash -n guest/session.sh
bash -n guest/mise.sh
bash -n guest/editor.sh
bash -n guest/packages.sh
bash -n guest/shell.bashrc
bash -n guest/install-shell.sh
fixture=$(mktemp -d)
export fixture
trap 'rm -rf -- "$fixture"' EXIT
(
    source guest/packages.sh
    apt-cache() { printf '%s\n' libicu-dev libicu72 libicu76 libicu76-dbg; }
    apt-get() {
        if [[ $* == *' install '* ]]; then echo "$*" >> "$fixture/apt"; return 0; fi
        [[ ${offline:-} != yes ]]
    }
    if offline=yes piw_install_packages libicu-runtime; then exit 36; fi
    [[ ! -f "$fixture/apt" ]]
    piw_install_packages libicu-runtime fd-find
    grep -q 'install -y --no-install-recommends libicu76 fd-find$' "$fixture/apt"
)
echo 'OK ICU runtime resolution and failed index refresh'
mkdir -p "$fixture"/{base/app-test,bin,root/piw-history,work,base/current/node_modules/.bin}
# Translate guest paths, root guard and TTY check for this disposable fixture.
sed -e 's|/opt/piw|"$fixture/base"|g' -e 's|/root/|"$fixture/root/"|g' \
    -e "s|/usr/lib/x86_64-linux-gnu/libicuuc|$fixture/libicuuc|g" \
    -e 's/-t 1/-n "${mock_tty:-}"/g' \
    -e 's|workspace=/work|workspace="$fixture/work"|' -e 's|HOME=/root |HOME="$fixture/root" |' \
    -e 's/$(id -u)/0/g' -e 's/$(uname -s)/Linux/g' guest/session.sh > "$fixture/base/app-test/session.sh"
entry="$fixture/base/app-test/session.sh"
cat > "$fixture/base/app-test/packages.sh" <<'EOF'
piw_install_packages() {
    [[ $* == libicu-runtime ]] || return 1
    echo "$*" >> "$fixture/installs"
    touch "$fixture/libicuuc.so.76"
}
EOF
sed -e 's|^base=/opt/piw|base="$fixture/base"|' -e 's|^link=/usr/local/bin/mise|link="$fixture/local/mise"|' \
    -e 's/$(uname -m)/x86_64/' guest/mise.sh > "$fixture/base/app-test/mise.sh"
cp guest/{shell.bashrc,starship.toml} "$fixture/base/app-test"
export PATH="$fixture/bin:/usr/bin:/bin" RADIUS_API_KEY=test-placeholder
unset VSTEST_ARTIFACTS_BASE_DIRECTORY
printf '#!/bin/sh\nexit 0\n' > "$fixture/bin/fd"
chmod +x "$fixture/bin/fd"
cp "$fixture/bin/fd" "$fixture/bin/python3"
cat > "$fixture/bin/tmux" <<'EOF'
#!/usr/bin/env bash
echo "mux $*" >> "$fixture/log"
case " $* " in
    *" list-sessions "*) compgen -G "$fixture/live-pi*" >/dev/null ;;
    *" has-session "*|*" attach-session "*) target=${!#}; test -e "$fixture/live-${target#=}" ;;
    *" new-session "*)
        while [[ $1 != -s ]]; do shift; done
        touch "$fixture/live-$2"
        while [[ $1 != bash ]]; do shift; done
        "$@" ;;
    *) exit 30 ;;
esac
EOF
cat > "$fixture/base/current/node_modules/.bin/pi" <<'EOF'
#!/usr/bin/env bash
echo "mock-agent $*" >> "$fixture/log"
if [[ $1 == --extension ]]; then
    printf '%s %s\n' "$PIW_SESSION" "$PWD" >> "$fixture/dirs"
    printf '%s %s\n' "$PIW_SESSION" "$VSTEST_ARTIFACTS_BASE_DIRECTORY" >> "$fixture/vstest"
fi
if [[ $1 == --version ]]; then echo 1.0.0; fi
if [[ $1 == install && $2 == npm:@tintinweb/pi-subagents ]]; then touch "$fixture/tintin"; fi
EOF
printf '#!/bin/sh\nexit 0\n' > "$fixture/bin/flock"
printf '#!/bin/sh\necho "npm $*" >> "$fixture/log"\nexit 1\n' > "$fixture/bin/npm"
printf '#!/bin/sh\nshift\nexec "$@"\n' > "$fixture/bin/timeout"
chmod +x "$fixture/bin/"* "$fixture/base/current/node_modules/.bin/pi"
# Exercise the same guest bootstrap without network, a provider key or a host Node.
mkdir -p "$fixture/bundle/node-v24.1.0-linux-x64/bin"
printf '#!/bin/sh\ncase "$1" in --version) echo v24.1.0 ;; -e) exit 0 ;; */skills.mjs) echo "$2" >> "$fixture/skill-calls" ;; */instructions.mjs) echo sync >> "$fixture/guidance" ;; */tintin.mjs) test -e "$fixture/tintin" || exit 3; echo "tintin-$2" >> "$fixture/log" ;; *) exit 5 ;; esac\n' > "$fixture/bundle/node-v24.1.0-linux-x64/bin/node"
printf '#!/bin/sh\ntest "$1" = --version && echo 11.0.0\n' > "$fixture/bundle/node-v24.1.0-linux-x64/bin/npm"
chmod +x "$fixture/bundle/node-v24.1.0-linux-x64/bin/"*
tar -czf "$fixture/node.tar.gz" -C "$fixture/bundle" node-v24.1.0-linux-x64
cat > "$fixture/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -eu
echo "fetch ${!#}" >> "$fixture/downloads"
case "${!#}" in
    mise-checksums)
        [[ ${offline:-} != yes ]] || exit 28
        hash=$(sha256sum "$fixture/mise.tar.gz" | cut -d' ' -f1)
        printf '%s  ./mise-v%s-linux-x64.tar.gz\n' "$hash" "${release:-2026.1.0}" > mise-checksums ;;
    mise.tar.gz)
        if [[ ${corrupt:-} == yes ]]; then echo corrupt > mise.tar.gz
        else cp "$fixture/mise.tar.gz" mise.tar.gz; fi ;;
    checksums)
        hash=$(sha256sum "$fixture/node.tar.gz" | cut -d' ' -f1)
        printf '%s  node-v24.1.0-linux-x64.tar.gz\n' "$hash" > checksums ;;
    node.tar.gz)
        [[ " $* " == *" --progress-bar "* ]] || exit 9
        if [[ ${corrupt:-} == yes ]]; then echo corrupt > node.tar.gz
        else cp "$fixture/node.tar.gz" node.tar.gz; fi ;;
    *) exit 7 ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$fixture/bin/rg"
printf '#!/bin/sh\nexit 0\n' > "$fixture/bin/git"
printf '#!/bin/sh\nexit 1\n' > "$fixture/bin/node"
chmod +x "$fixture/bin/"{curl,rg,git,node}
if corrupt=yes RADIUS_API_KEY='' bash "$entry" prepare > "$fixture/rejected" 2>&1; then exit 6; fi
grep -q 'FAILED' "$fixture/rejected" || { cat "$fixture/rejected" >&2; exit 7; }
[[ ! -e "$fixture/base/runtime" ]]
RADIUS_API_KEY='' bash "$entry" prepare
RADIUS_API_KEY='' bash "$entry" prepare
[[ $("$fixture/base/runtime/bin/node" --version) == v24.1.0 ]]
[[ $(wc -l < "$fixture/downloads") == 4 ]]
echo 'OK Node bundle checksum rejection, verified bootstrap and reuse without credentials'
[[ $(cat "$fixture/installs") == libicu-runtime ]]
echo 'OK guest requests ICU once without installing a project SDK'
mkdir -p "$fixture/bundle/mise/bin" "$fixture/local"
mise_fixture() {
    printf '#!/bin/sh\necho "%s linux-x64 (test)"\n' "$1" > "$fixture/bundle/mise/bin/mise"
    tar -czf "$fixture/mise.tar.gz" -C "$fixture/bundle" mise/bin/mise
}
mise_fixture 2026.1.0
installer="$fixture/base/app-test/mise.sh"
tool="$fixture/base/mise/bin/mise"
if corrupt=yes bash "$installer" ensure >/dev/null 2>&1; then exit 31; fi
[[ ! -e $tool ]]
bash "$installer" ensure
[[ $("$tool" --version) == "2026.1.0 "* && -x "$fixture/local/mise" ]]
offline=yes bash "$installer" ensure
if offline=yes bash "$installer" update; then exit 32; fi
if release=2026.2.0 bash "$installer" update; then exit 33; fi
[[ $("$tool" --version) == "2026.1.0 "* ]]
mise_fixture 2026.2.0
if release=2026.2.0 corrupt=yes bash "$installer" update >/dev/null 2>&1; then exit 34; fi
[[ $("$tool" --version) == "2026.1.0 "* ]]
release=2026.2.0 bash "$installer" update
[[ $("$tool" --version) == "2026.2.0 "* ]]
export release=2026.2.0
echo 'OK mise checksum, version, offline reuse and atomic update'
date +%s > "$fixture/base/updated"
bash "$entry" attach
grep -q 'mock-agent --extension .*router.js --model jev/auto --tools +codemode --session-dir' "$fixture/log"
! grep -q -- '--continue' "$fixture/log" || exit 1
printf 'jev:vendor/model-42' > "$fixture/base/pi-model"
echo 2 > "$fixture/base/pi-agents"
mock_tty=yes bash "$entry" attach > "$fixture/attach"
grep -Fq "PIW_MODEL=$(printf 'jev:vendor/model-42' | base64 -w0)" "$fixture/attach"
grep -Fq 'PIW_GUEST=cm9vdA==' "$fixture/attach"
grep -Fq 'PIW_AGENTS=Mg==' "$fixture/attach"
bash "$entry" agents
[[ $(grep -c 'mock-agent install npm:@tintinweb/pi-subagents --no-approve' "$fixture/log") == 1 ]]
[[ $(grep -c '^tintin-configure' "$fixture/log") -ge 3 ]]
[[ $(wc -l < "$fixture/guidance") == 5 ]]
[[ $(grep -c "^auto$" "$fixture/skill-calls") == 2 ]]
bash "$entry" skills-status
grep -q "^status$" "$fixture/skill-calls"
bash "$entry" skills
grep -q "^manual$" "$fixture/skill-calls"
echo "OK Daily Skills on attach, reconnect and manual refresh"
echo 'OK global instructions on both prepares, first launch, reattach and agent repair'
echo 'OK Tintin install once, reattach, restore count and repair'
[[ $(grep -c 'new-session' "$fixture/log") == 1 ]]
[[ $(grep -c 'attach-session' "$fixture/log") == 2 ]]
grep -q 'attach-session -d -t =pi$' "$fixture/log"
if bash "$entry" update 2>/dev/null; then exit 2; fi
[[ -e "$fixture/base/update-pending" ]]
if grep -q 'npm ' "$fixture/log"; then exit 3; fi
# Simulate lost processes while keeping the sandbox disk. A failed update must leave the working CLI available.
rm "$fixture/live-pi"
touch "$fixture/root/piw-history/one.jsonl"
echo 0 > "$fixture/base/updated"
bash "$entry" attach 2>"$fixture/err"
[[ $(cat "$fixture/base/pi-model") == auto ]]
grep -q 'Keeping the last working version' "$fixture/err"
grep -q 'mock-agent update --extensions' "$fixture/log"
grep -q 'mock-agent update --models' "$fixture/log"
grep -q 'mock-agent --extension .* --continue' "$fixture/log"
[[ $(grep -c 'new-session' "$fixture/log") == 2 ]]
if RADIUS_API_KEY='' bash "$entry" attach 2>/dev/null; then exit 4; fi
echo 'OK simulated first start, live model reconnect, cold reset, update exclusion, offline recovery and missing key'
mkdir -p "$fixture/work/Project & two"
second=$(printf '%s' "$fixture/work/Project & two" | base64 -w0)
echo 0 > "$fixture/base/updated"
before=$(grep -c 'mock-agent update' "$fixture/log")
VSTEST_ARTIFACTS_BASE_DIRECTORY=/custom PIW_WORK_MODE=review PIW_DIR_B64=$second bash "$entry" attach 2
grep -Fxq "1 /tmp" "$fixture/vstest"
grep -Fxq "2 /custom" "$fixture/vstest"
echo 'OK private VSTest sessions use the container default or the supplied base'
grep -q -- '--model jev/auto --no-mcp --tools read,grep,find,ls,piw_diff --session-dir .*piw-history-2$' "$fixture/log"
grep -Fq "2 $fixture/work/Project & two" "$fixture/dirs"
grep -q 'mock-agent --extension .*piw-history-2$' "$fixture/log"
[[ $before -eq $(grep -c 'mock-agent update' "$fixture/log") ]]
printf 'manual:vendor/second' > "$fixture/base/pi-2-model"
mock_tty=yes bash "$entry" attach 2 > "$fixture/second"
grep -Fq "PIW_MODEL=$(printf 'manual:vendor/second' | base64 -w0)" "$fixture/second"
[[ $(cat "$fixture/base/pi-model") == auto ]]
[[ $(grep -c 'new-session -d -s pi-2 ' "$fixture/log") == 1 ]]
rm "$fixture/live-pi"
if bash "$entry" update 2>/dev/null; then exit 12; fi
touch "$fixture/root/piw-history-2/second.jsonl"
rm "$fixture/live-pi-2"
date +%s > "$fixture/base/updated"
PIW_DIR_B64=$second bash "$entry" attach 2
grep -q 'mock-agent --extension .*piw-history-2 --continue' "$fixture/log"
[[ $(cat "$fixture/base/pi-2-model") == auto ]]
if bash "$entry" attach '../bad' 2>/dev/null; then exit 13; fi
if PIW_DIR_B64=$(printf '/missing-project-xyz' | base64) bash "$entry" attach 3 2>/dev/null; then exit 14; fi
echo 'OK independent sessions, literal project folders, per-tab reconnect, isolated history and shared update lock'
mkdir -p "$fixture/base/shell/bin"
cat > "$fixture/base/shell/bin/starship" <<'EOF'
#!/bin/sh
test "$*" = "init bash" || exit 1
echo 'export MOCK_STARSHIP=initialized'
EOF
cat > "$fixture/base/shell/bin/zoxide" <<'EOF'
#!/bin/sh
test "$*" = "init bash" || exit 1
echo 'z() { echo jump; }; zi() { fzf; }'
EOF
printf '#!/bin/sh\necho pick\n' > "$fixture/base/shell/bin/fzf"
chmod +x "$fixture/base/shell/bin/"*
unset STARSHIP_CONFIG PIW_PROMPT MOCK_STARSHIP
printf '%s\n' 'echo "prompt=$MOCK_STARSHIP config=$STARSHIP_CONFIG"; z; zi; exit 0' |
    bash "$entry" shell > "$fixture/shell.log" 2>"$fixture/shell.err"
grep -Fq "prompt=initialized config=$fixture/base/app-test/starship.toml" "$fixture/shell.log"
grep -qx 'jump' "$fixture/shell.log"
grep -qx 'pick' "$fixture/shell.log"
printf '%s\n' 'echo "prompt=${MOCK_STARSHIP:-off}"; z; exit 0' |
    PIW_PROMPT=off bash "$entry" shell > "$fixture/off.log" 2>"$fixture/off.err"
grep -qx 'prompt=off' "$fixture/off.log"
grep -qx 'jump' "$fixture/off.log"
echo 'OK Bash respects PIW_PROMPT=off and keeps directory navigation'
echo 'z() { echo personal; }' > "$fixture/root/.bashrc"
printf '%s\n' 'echo "$STARSHIP_CONFIG"; z; exit 0' |
    STARSHIP_CONFIG=/personal.toml bash "$entry" shell > "$fixture/personal.log" 2>"$fixture/personal.err"
grep -qx '/personal.toml' "$fixture/personal.log"
grep -qx 'personal' "$fixture/personal.log"
echo 'OK guest Bash prompt, z, zi, fzf and personal settings (mock tools)'
target="$fixture/work/a & b/"'$(literal)'
mkdir -p "$target"
printf '%s\n' 'printf "guest-folder=%s\n" "$PWD"' 'false' 'exit 0' |
    PIW_SHELL_MARKS=1 PIW_DIR_B64=$(printf %s "$target" | base64 -w0) bash "$entry" shell > "$fixture/marks.log" 2>&1
grep -Fq "guest-folder=$target" "$fixture/marks.log"
grep -Fq 'SetUserVar=PIW_STATE=ZmFpbGVk' "$fixture/marks.log"
grep -Fq '133;C' "$fixture/marks.log"
grep -Fq 'PIW_APP=cHJpbnRm' "$fixture/marks.log"
printf '%s\n' 'pwd; exit 0' | PIW_DIR_B64=$(printf %s "$target/missing" | base64 -w0) bash "$entry" shell > "$fixture/fallback.log" 2>&1
grep -Fxq "$fixture/work" "$fixture/fallback.log"
echo 'OK literal guest path, missing directory fallback, shell markers and failure status'
