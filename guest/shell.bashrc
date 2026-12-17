# Used only by the interactive sandbox shell, never by Pi's non-interactive tools.
[[ $- == *i* ]] || return
if [[ -r $HOME/.bashrc ]]; then source "$HOME/.bashrc"; fi
if [[ ${PIW_PROMPT:-starship} != off ]]; then
    if [[ ! ${STARSHIP_CONFIG+x} && ! -e ${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml ]]; then
        export STARSHIP_CONFIG="$(dirname -- "${BASH_SOURCE[0]}")/starship.toml"
    fi
    eval "$(starship init bash)"
fi
if ! type -t z >/dev/null && ! type -t zi >/dev/null; then
    eval "$(zoxide init bash)"
fi
printf '\nPi sandbox | root | z to jump, zi to choose a directory\n\n'

# Append to Starship's hooks. Bash prints PS0 only when accepting a command.
if [[ ${PIW_SHELL_MARKS:-} == 1 ]]; then
    unset PIW_SHELL_MARKS
    # Capture a simple command name once per prompt. Leave personal DEBUG hooks alone.
    __piw_program() {
        local exe=${1%%[[:space:]]*}
        exe=${exe##*/}
        [[ $exe =~ ^[a-zA-Z0-9_+.-]{1,36}$ ]] || exe=''
        printf '\e]1337;SetUserVar=PIW_APP=%s\a' "$(printf %s "$exe" | base64 -w0)"
    }
    if [[ -z $(trap -p DEBUG) ]]; then
        trap 'if [[ ${__piw_ready:-} == 1 ]]; then __piw_ready=0; __piw_program "$BASH_COMMAND"; fi' DEBUG
    fi
    __piw_prompt() {
        local status=${STARSHIP_CMD_STATUS:-$?} state=idle
        if [[ ${__piw_started:-} == 1 ]]; then
            printf '\e]133;D;%s\a' "$status"
            if (( status )); then state=failed; else state=ok; fi
        fi
        __piw_started=1
        local branch
        branch=$(git branch --show-current 2>/dev/null || true)
        printf '\e]1337;SetUserVar=PIW_BRANCH=%s\a' "$(printf %s "$branch" | head -c 96 | base64 -w0)"
        printf '\e]1337;SetUserVar=PIW_DIR=%s\a' "$(printf %s "$PWD" | base64 -w0)"
        printf '\e]1337;SetUserVar=PIW_STATE=%s\a' "$(printf %s "$state" | base64 -w0)"
        if [[ $PS1 != *'133;A'* ]]; then
            PS1='\[\e]133;A\a\]'"$PS1"'\[\e]133;B\a\]'
        fi
        __piw_ready=1
        return "$status"
    }
    PS0+=$'\e]133;C\a\e]1337;SetUserVar=PIW_STATE=YnVzeQ==\a'
    PROMPT_COMMAND+=(__piw_prompt)
fi
