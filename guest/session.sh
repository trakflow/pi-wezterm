#!/usr/bin/env bash
# Executed by sbx exec --user root inside the local guest only.
set -euo pipefail
umask 077
base=/opt/piw
app=$(dirname -- "$(readlink -f -- "$0")")
export HOME=/root NODE_USE_SYSTEM_CA=1
export PATH="$base/mise/bin:$base/shell/bin:$base/runtime/bin:$base/node/node_modules/.bin:$base/current/node_modules/.bin:$PATH"
# Use mise exec for individual project commands. Never activate a repository
# around Pi itself or silently trust a checkout merely because it was opened.
export MISE_PARANOID=config,env_files
# The shell kit has no /run/user/0. Let the .NET SDK create a private
# directory per test run, including parallel Tintin runs with attachments.
export VSTEST_ARTIFACTS_BASE_DIRECTORY="${VSTEST_ARTIFACTS_BASE_DIRECTORY:-/tmp}"
export PI_CODING_AGENT_DIR=/root/.pi/agent
sessions=/root/piw-history
workspace=/work
mux=(tmux -L piw -f "$app/tmux.conf")
die() { printf '%s\n' "$*" >&2; exit 1; }

[[ $(id -u) == 0 && $(uname -s) == Linux && $app == /opt/piw/app-* ]] || die 'Expected a managed local sandbox running as root.'
number=${2:-1}
[[ $number =~ ^[1-9][0-9]{0,7}$ ]] || die 'Invalid Pi session number.'
target=pi
if [[ $number != 1 ]]; then
    target="pi-$number"
    sessions="/root/piw-history-$number"
fi
# A restored path stays opaque to tmux's format expansion and shell parser.
if [[ $number != 1 && ${1:-} == run && -n ${3:-} ]]; then
    workspace=$(printf '%s' "$3" | base64 --decode) || die 'Invalid Pi directory.'
    [[ $workspace == /* ]] || die 'Expected an absolute Pi directory.'
fi
cd "$base"
refresh_skills() { node "$app/skills.mjs" "$1"; }
if [[ -t 1 && (${1:-} == shell || ${1:-} == attach) ]]; then
    printf '\e]1337;SetUserVar=PIW_GUEST=cm9vdA==\a'
fi

live() { command -v tmux >/dev/null && "${mux[@]}" has-session -t "=$target" 2>/dev/null; }
any_live() { command -v tmux >/dev/null && "${mux[@]}" list-sessions >/dev/null 2>&1; }
attach() {
    local state model agents branch
    branch=$(head -c 110 "$base/$target-branch" 2>/dev/null || true)
    if [[ -t 1 && $branch =~ ^[A-Za-z0-9_./\ -]+$ ]]; then
        printf '\e]1337;SetUserVar=PIW_BRANCH=%s\a' "$(printf %s "$branch" | base64 -w0)"
    fi
    agents=$(head -c 5 "$base/$target-agents" 2>/dev/null || echo 0)
    [[ $agents =~ ^[0-9]{1,4}$ ]] || agents=0
    if [[ -t 1 ]]; then printf '\e]1337;SetUserVar=PIW_AGENTS=%s\a' "$(printf %s "$agents" | base64 -w0)"; fi
    state=$(cat "$base/$target-state" 2>/dev/null || echo connected)
    case $state in idle|working|done|waiting|failed) ;; *) state=connected ;; esac
    model=$(head -c 168 "$base/$target-model" 2>/dev/null || echo unknown)
    if [[ ! $model =~ ^(auto|routing|failed|(jev|manual):[a-zA-Z0-9._/+:-]{1,160})$ ]]; then model=unknown; fi
    if [[ -t 1 ]]; then printf '\e]1337;SetUserVar=PIW_MODEL=%s\a' "$(printf %s "$model" | base64 -w0)"; fi
    if [[ -t 1 ]]; then printf '\e]1337;SetUserVar=PIW_STATE=%s\a' "$(printf %s "$state" | base64 -w0)"; fi
    # A lost Windows client can leave its sbx PTY behind. Take over only
    # this conversation, without affecting other Pi sessions on the server.
    exec "${mux[@]}" attach-session -d -t "=$target"
}
check_key() { [[ -n "${RADIUS_API_KEY:-}" ]] || die 'Missing Radius proxy credential. Run piw key in Windows and reopen this sandbox.'; }

# Some Docker shell images ship neither Node nor npm. Install the official
# Linux bundle inside the guest, without relying on a Windows Node install.
ensure_node() (
    if [[ ${1:-} != update ]] && command -v npm >/dev/null && node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 24 ? 0 : 1)' 2>/dev/null; then
        return 0
    fi
    [[ $(uname -m) == x86_64 ]] || die 'Pi WezTerm requires an x64 guest.'
    local stage archive digest version
    local -a fetch=(curl --fail --show-error --location --proto '=https' --connect-timeout 20 --retry 3 --max-time 300)
    stage=$(mktemp -d "$base/node-XXXXXXXX")
    touch "$stage/.piw-stage"
    trap 'if [[ -n "$stage" ]]; then rm -rf -- "$stage"; fi' EXIT
    cd "$stage"
    echo 'Checking the latest Node.js 24 release for the sandbox...'
    "${fetch[@]}" --silent https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt -o checksums
    read -r digest archive < <(awk '$2 ~ /^node-v24[.][0-9]+[.][0-9]+-linux-x64[.]tar[.]gz$/ { print $1, $2 }' checksums) ||
        die 'No Linux x64 Node.js 24 release in the checksum list.'
    [[ $digest =~ ^[0-9a-f]{64}$ ]] || die 'Invalid Node.js checksum.'
    version=${archive#node-}
    version=${version%-linux-x64.tar.gz}
    if [[ -x $base/runtime/bin/node && $("$base/runtime/bin/node" --version) == "$version" ]]; then return 0; fi
    echo "Downloading Node.js $version and npm inside the sandbox..."
    "${fetch[@]}" --progress-bar "https://nodejs.org/dist/$version/$archive" -o node.tar.gz
    echo 'Checking the SHA-256 digest and extracting Node.js...'
    printf '%s  node.tar.gz\n' "$digest" | sha256sum --check --strict
    tar -xzf node.tar.gz --strip-components=1
    [[ $(bin/node --version) == "$version" ]] || die 'Unexpected Node.js version.'
    PATH="$stage/bin:$PATH" bin/npm --version >/dev/null
    rm -f -- checksums node.tar.gz
    ln -s "$stage" "$base/next-node-$$"
    stage=''
    mv -Tf "$base/next-node-$$" "$base/runtime"
)

ensure_guest_libraries() {
    local packages=()
    # The minimal x64 shell image omits ICU. Keep full .NET globalization.
    if ! compgen -G '/usr/lib/x86_64-linux-gnu/libicuuc.so.[0-9]*' >/dev/null; then
        packages+=(libicu-runtime)
    fi
    if ! command -v fd >/dev/null && ! command -v fdfind >/dev/null; then
        packages+=(fd-find)
    fi
    if (( ${#packages[@]} )); then
        source "$app/packages.sh"
        piw_install_packages "${packages[@]}" || return 1
    fi
    if ! command -v fd >/dev/null; then
        ln -sfn "$(command -v fdfind)" /usr/local/bin/fd
    fi
}

bootstrap() {
    mkdir -p "$workspace" "$sessions" "$PI_CODING_AGENT_DIR" /root/piw-inbox
    if ! command -v tmux >/dev/null || ! command -v rg >/dev/null || ! command -v flock >/dev/null || ! command -v git >/dev/null ||
       ! command -v curl >/dev/null || ! command -v gzip >/dev/null || ! command -v tar >/dev/null ||
       ! command -v python3 >/dev/null; then
        source "$app/packages.sh"
        piw_install_packages tmux git ripgrep util-linux ca-certificates curl gzip tar python3
    fi
    ensure_guest_libraries
    ensure_node
    hash -r
    # A stable guest path for diagnostics. Application versions are immutable per launch.
    ln -sfn "$app/session.sh" "$base/check.sh"
}

sync_instructions() {
    node "$app/instructions.mjs" || echo 'Pi guidance was not refreshed. Check the global instructions with piw doctor.' >&2
}

switch_core() {
    local next=$1 old
    old=$(readlink "$base/current" || true)
    if [[ -n $old && -x "$old/node_modules/.bin/pi" ]]; then
        ln -s "$old" "$base/previous-$$" || return 1
        mv -Tf "$base/previous-$$" "$base/previous" || return 1
    fi
    ln -s "$next" "$base/next-$$" || return 1
    mv -Tf "$base/next-$$" "$base/current" || return 1
    hash -r
}

refresh_core() {
    local package=@earendil-works/pi-coding-agent latest stage version
    latest=$(timeout 30 npm view "$package@latest" version --fetch-retries=1) || return 1
    [[ $latest =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    if [[ -x "$base/current/node_modules/.bin/pi" ]] &&
        [[ $("$base/current/node_modules/.bin/pi" --version) == "$latest" ]]; then
        return 0
    fi
    echo "Installing Pi $latest inside the sandbox..."
    stage=$(mktemp -d "$base/core-XXXXXXXX") || return 1
    touch "$stage/.piw-stage" || return 1
    timeout 300 npm install --prefix "$stage" --ignore-scripts --no-audit --no-fund --omit=dev "$package@$latest" || return 1
    version=$("$stage/node_modules/.bin/pi" --version) || return 1
    [[ $version == "$latest" ]] || return 1
    switch_core "$stage"
}

refresh_brave() {
    local package=@brave/brave-search-mcp-server latest stage
    latest=$(timeout 30 npm view "$package@latest" version --fetch-retries=1) || return 1
    [[ $latest =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    if [[ -x "$base/brave/node_modules/.bin/brave-search-mcp-server" ]] &&
       [[ $(cat "$base/brave/version" 2>/dev/null) == "$latest" ]]; then return 0; fi
    echo "Installing Brave Search MCP $latest..."
    stage=$(mktemp -d "$base/brave-XXXXXXXX") || return 1
    touch "$stage/.piw-stage" || return 1
    timeout 180 npm install --prefix "$stage" --ignore-scripts --no-fund --no-audit --omit=dev "$package@$latest" || return 1
    [[ -x "$stage/node_modules/.bin/brave-search-mcp-server" ]] || return 1
    echo "$latest" > "$stage/version" || return 1
    ln -s "$stage" "$base/next-brave-$$" || return 1
    mv -Tf "$base/next-brave-$$" "$base/brave"
}

# Pi owns the unpinned package, so its regular extension refresh also
# updates Tintin. Run under launch.lock, outside any project checkout.
ensure_tintin() {
    local status
    if node "$app/tintin.mjs" check; then
        :
    else
        status=$?
        [[ $status -eq 3 ]] || return "$status"
        echo 'Installing Tintin subagents for all Pi sessions in this sandbox...'
        npm_config_ignore_scripts=true npm_config_fund=false npm_config_audit=false \
            timeout 180 pi install npm:@tintinweb/pi-subagents --no-approve </dev/null || return 1
    fi
    node "$app/tintin.mjs" configure
}

# Run only after a successful idle refresh. Restrict collection to old
# managed downloads and preserve every currently selected version.
collect_stages() {
    local d name link active
    for d in "$base"/{app,core,brave,node,skills}-*; do
        [[ -d $d && ! -L $d ]] || continue
        name=${d##*/}
        if [[ $name =~ ^app-([A-F0-9]{64}|([A-F0-9]{12}){14,20})$ ]]; then
            [[ -f $d/.complete && ! $d -ef $app && ! $d/session.sh -ef $base/check.sh ]] || continue
        else
            [[ $name =~ ^(core|brave|node|skills)-[a-zA-Z0-9]{8}$ && -f $d/.piw-stage ]] || continue
        fi
        active=0
        for link in "$base"/{current,previous,brave,runtime}; do
            if [[ $d -ef $link ]]; then active=1; break; fi
        done
        if (( active )) || [[ $d/skills -ef $PI_CODING_AGENT_DIR/skills/daily-skills ||
                             $d/skills -ef $PI_CODING_AGENT_DIR/skills/mattpocock ]]; then continue; fi
        if [[ -n $(find "$d" -maxdepth 0 -mtime +7 -print -quit) ]]; then
            rm -rf --one-file-system -- "$d" || echo "Could not remove old stage $name" >&2
        fi
    done
}

refresh() {
    local failed=0
    if [[ ${1:-} != setup ]]; then
        ensure_guest_libraries || { echo 'Sandbox library refresh failed. Check Debian package access.' >&2; failed=1; }
        bash "$app/mise.sh" update || { echo 'Mise refresh failed. Keeping the installed version.' >&2; failed=1; }
    fi
    if [[ -L $base/runtime && ${1:-} != setup ]]; then
        # Run as a separate command so Bash's conditional errexit rules
        # cannot turn a failed checksum into a successful runtime upgrade.
        bash "$app/session.sh" node-update || { echo 'Node refresh failed. Keeping the installed runtime.' >&2; failed=1; }
        hash -r
    fi
    if ! refresh_core; then
        [[ -x "$base/current/node_modules/.bin/pi" ]] || die 'Pi installation failed. Check Docker network policy and retry piw setup.'
        echo 'Could not update Pi. Keeping the last working version.' >&2
        failed=1
    fi
    # Pi updates global packages and any already trusted project packages. Never auto-trust a repository.
    echo 'Checking Pi extensions and updating the model catalog...'
    (cd "$workspace" && timeout 180 pi update --extensions </dev/null) || { echo 'Pi package update failed.' >&2; failed=1; }
    timeout 60 pi update --models </dev/null || { echo 'Catalog refresh failed. Check the Radius key and network policy.' >&2; failed=1; }
    if [[ -L $base/brave ]] && ! refresh_brave; then
        echo 'Brave MCP update failed. Keeping the installed version.' >&2
        failed=1
    fi
    if (( failed == 0 )); then
        collect_stages
        date +%s > "$base/updated"
        rm -f -- "$base/update-pending"
    fi
    return "$failed"
}

run_pi() {
    cd -- "$workspace"
    export PIW_SESSION="$number" PIW_WORK_MODE="${1:-shared}"
    case $PIW_WORK_MODE in task|review|shared|checkout) ;; *) die 'Invalid work mode.' ;; esac
    if [[ $PIW_WORK_MODE != review ]]; then
        export PIW_HISTORY_DIR="$sessions" PIW_RUN_ID="$BASHPID-$(date +%s)-$RANDOM"
        python3 -B "$app/coordination.py" install
        export PATH="$app/commands:$PATH"
    fi
    # --continue, /new and /resume must never select a sibling tab's history.
    local args=(--extension "$app/router.js" --model jev/auto)
    if [[ $PIW_WORK_MODE == review ]]; then
        # Inspection tabs cannot call MCP tools. Skip server startup and discovery.
        args+=(--no-mcp --tools read,grep,find,ls,piw_diff)
    else
        args+=(--tools +codemode)
    fi
    args+=(--session-dir "$sessions")
    if compgen -G "$sessions/*.jsonl" >/dev/null; then args+=(--continue); fi
    pi "${args[@]}" || { printf 'Pi stopped with an error. Press Enter to close.\n' >&2; read -r _; exit 1; }
}

case "${1:-}" in
    backup|restore)
        exec 9>"$base/launch.lock"
        flock -w 30 9 || die 'Another Pi launch is busy.'
        if any_live; then die 'Quit all Pi sessions before backup or restore.'; fi
        python3 "$app/backup.py" "$1" "$3"
        ;;
    rollback)
        exec 9>"$base/launch.lock"
        flock -w 30 9 || die 'Another Pi launch is busy.'
        if any_live; then die 'Quit all Pi sessions before rollback.'; fi
        previous=$(readlink "$base/previous" || true)
        [[ $previous == "$base"/core-* && -x $previous/node_modules/.bin/pi ]] || die 'No previous Pi core is available.'
        "$previous/node_modules/.bin/pi" --version
        switch_core "$previous"
        rm -f -- "$base/update-pending"
        date +%s > "$base/updated"
        echo 'Restored previous Pi core. Package checks resume in 24 hours.'
        ;;
    node-update) ensure_node update ;;
    editor) shift 2; exec node "$app/editor.mjs" "$@" ;;
    sessions)
        if any_live; then
            "${mux[@]}" list-sessions -F '#{session_name} #{session_attached}'
        fi
        ;;
    stop)
        exec 9>"$base/launch.lock"
        flock -w 30 9 || die 'Another Pi launch is busy.'
        if live; then "${mux[@]}" kill-session -t "=$target"; fi
        ;;
    agents)
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        sync_instructions
        ensure_tintin || die 'Could not install Tintin. Existing Pi sessions are unchanged.'
        ln -sfn "$app/session.sh" "$base/check.sh"
        echo 'Use /reload in open Pi sessions to load the new extension.'
        ;;
    skills-status)
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        refresh_skills status
        ;;
    skills)
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        sync_instructions
        refresh_skills manual || die 'Daily Skills refresh failed. Existing skills retained.'
        ln -sfn "$app/session.sh" "$base/check.sh"
        if node "$app/tintin.mjs" check; then node "$app/tintin.mjs" configure; fi
        ;;
    mcp-check|mcp-enable|mcp)
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        case $1 in
            mcp-check)
                node "$app/mcp.mjs" "$3" "$4" --check
                if [[ $4 == brave ]]; then refresh_brave || die 'Could not install Brave MCP.'; fi
                ;;
            mcp-enable) node "$app/mcp.mjs" "$3" "$4" ;;
            mcp)
                node "$app/mcp.mjs" "$3"
                flock -u 9
                timeout 90 pi mcp list
                ;;
        esac
        ;;
    prepare)
        # Install the guest runtime before credentials are available. No
        # provider requests, catalog refresh or agent launch during this step.
        bootstrap
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        sync_instructions
        if ! any_live && [[ ! -x $base/current/node_modules/.bin/pi ]]; then refresh_core; fi
        pi --version
        ;;
    doctor)
        check_key
        "$base/mise/bin/mise" --version 2>/dev/null | sed 's/^/mise /' || echo 'Mise unavailable. Run piw update NAME.'
        cd "$workspace"
        printf 'UID %s, %s, Node %s, Pi ' "$(id -u)" "$(tmux -V)" "$(node --version)"
        pi --version
        node "$app/instructions.mjs" check || echo 'Reopen the project to refresh Pi instructions.'
        refresh_skills check || echo 'Run piw skills NAME from Windows.'
        if node "$app/tintin.mjs" check; then
            node -p "'Tintin ' + require(process.env.PI_CODING_AGENT_DIR + '/npm/node_modules/@tintinweb/pi-subagents/package.json').version"
        else
            echo 'Tintin missing. Run piw agents NAME from Windows.'
        fi
        for tool in starship zoxide fzf; do "$tool" --version; done
        if any_live; then echo 'Pi is running.'; else echo 'No live Pi process. Reopen to restore history.'; fi
        if [[ -f $base/update-pending ]]; then echo 'Update queued. Quit all Pi sessions and reopen one.'; fi
        if [[ -s $base/updated ]]; then
            echo "Last successful package check: $(date -u -d "@$(cat "$base/updated")" '+%F %R UTC')"
        fi
        # Fetch catalog metadata only. No prompt or inference call.
        node --input-type=module -e '
          (async () => {
            const { loadTargets, radiusChoices } = await import(process.argv[1]);
            const targets = loadTargets();
            const r = await fetch("https://radius.pi.dev/v1/config", {
              headers: {Authorization: "Bearer " + process.env.RADIUS_API_KEY}, signal: AbortSignal.timeout(15000)
            });
            if (!r.ok) throw new Error("Radius catalog returned HTTP " + r.status + ". Check piw key and sandbox network policy.");
            const config = await r.json();
            if (!config.decision?.some(m => m.id === "jev" && m.enabled !== false)) throw new Error("Enable Jev for this key in Radius.");
            const available = (config.models ?? []).map(m => ({provider: "radius", ...m}));
            const enabled = radiusChoices(available, targets);
            const vision = radiusChoices(available, targets, true);
            console.log("Radius Jev " + (targets ? "(pinned)" : "(automatic)") + ": " + enabled.size +
              " eligible chat models, " + vision.size + " with image input.");
            if (enabled.size) console.log("Candidates: " + [...enabled.values()].map(m => m.id).sort().join(", "));
            if (enabled.size < 2) throw new Error("Enable two target models in Radius or edit /root/.pi/agent/piw-routes.json from piw shell.");
            if (vision.size < 2) console.warn("Image routing needs two models that accept images.");
          })().catch(e => {console.error(e.message); process.exitCode = 1;});' "$app/router.js"
        ;;
    run) run_pi "${4:-shared}" ;;
    shell)
        bash "$app/mise.sh" ensure || echo 'Mise unavailable. Run piw update NAME to retry.' >&2
        cd "$workspace"
        if [[ -n ${PIW_DIR_B64:-} ]]; then
            if ! dir=$(printf '%s' "$PIW_DIR_B64" | base64 --decode) ||
               [[ $dir != /* ]] || ! cd -- "$dir" 2>/dev/null; then
                echo 'The saved directory is unavailable. Opened /work.' >&2
            fi
            unset PIW_DIR_B64 dir
        fi
        exec bash --noprofile --rcfile "$app/shell.bashrc" -i
        ;;
    attach|setup|update)
        check_key
        if [[ $1 == setup ]]; then bootstrap; fi
        [[ -d /root/piw-history && -d $workspace ]] || die 'Incomplete sandbox. Rerun piw setup.'
        exec 9>"$base/launch.lock"
        flock -w 300 9 || die 'Another Pi launch or update is busy.'
        # Keep doctor on the same router release as the next session, even
        # when an existing profile picks up a new Windows installer on attach.
        ln -sfn "$app/session.sh" "$base/check.sh"
        sync_instructions
        if [[ $1 == setup ]]; then node "$app/mcp.mjs" "$3"; fi
        skills_failed=0
        if [[ $1 == update ]] && any_live; then
            touch "$base/update-pending"
            die 'Update queued for the first launch after all Pi sessions exit. Run piw sessions to check detached sessions.'
        fi
        if [[ $1 == setup ]]; then
            bash "$app/mise.sh" ensure || die 'Mise installation failed. Check GitHub access and retry piw setup.'
        elif [[ $1 == attach && ! -x $base/mise/bin/mise ]]; then
            bash "$app/mise.sh" ensure || echo 'Mise unavailable. Pi can still run. Retry with piw update NAME.' >&2
        fi
        if ! refresh_skills "$([[ $1 == update ]] && echo manual || echo auto)"; then
            skills_failed=1
            echo 'Could not refresh Trakflow Daily Skills. Retry with piw skills NAME in Windows.' >&2
        fi
        if [[ $1 == attach ]] && live; then
            if ! node "$app/tintin.mjs" check; then
                ensure_tintin && echo 'Use /reload to enable Tintin in this running tab.' ||
                    echo 'Could not install Tintin. Reconnecting to the existing session.' >&2
            else
                node "$app/tintin.mjs" configure >/dev/null || echo 'Check piw agents NAME in Windows.' >&2
            fi
            flock -u 9
            attach
        fi
        last=$(cat "$base/updated" 2>/dev/null || echo 0)
        if any_live; then
            [[ $1 == attach ]] || die 'Pi is running. Exit all Pi sessions before updating. Detaching keeps them running.'
        elif [[ $1 != attach || -f $base/update-pending || ! -x $base/current/node_modules/.bin/pi || ! $last =~ ^[0-9]+$ ]] || (( $(date +%s) - last >= 86400 )); then
            if ! refresh "$1" && [[ $1 == update ]]; then die 'Some updates failed. See warnings above.'; fi
            if [[ $1 == update && $skills_failed == 1 ]]; then die 'Skills refresh failed. Existing skills retained.'; fi
        fi
        if ! ensure_tintin; then
            if [[ $1 == update ]]; then die 'Tintin refresh failed. Run piw agents NAME to retry.'; fi
            echo 'Tintin is unavailable. Pi can still run. Retry with piw agents NAME in Windows.' >&2
        fi
        if [[ $1 == attach ]]; then
            # Start detached while holding the lock, then attach after releasing it.
            if [[ $number != 1 && -n ${PIW_DIR_B64:-} ]]; then
                dir=$(printf '%s' "$PIW_DIR_B64" | base64 --decode) || die 'Invalid Pi directory.'
                [[ $dir == /* && -d $dir ]] || die "Restore the saved folder or run piw relocate NAME -PiSession $number -Directory PATH with an available folder in Windows."
            fi
            mkdir -p "$sessions"
            echo starting > "$base/$target-state"
            echo auto > "$base/$target-model"
            echo 0 > "$base/$target-agents"
            : > "$base/$target-branch"
            "${mux[@]}" new-session -d -s "$target" -c "$workspace" bash "$app/session.sh" run "$number" "${PIW_DIR_B64:-}" "${PIW_WORK_MODE:-shared}" 9>&-
            flock -u 9
            attach
        fi
        pi --version
        ;;
    *) die 'Unknown sandbox operation.' ;;
esac
