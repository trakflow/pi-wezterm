#!/usr/bin/env bash
# Keep the sandbox image's repositories and signing keys. Docker's proxy can
# reject the Debian mirrors over plain HTTP, even when HTTPS works.
piw_install_packages() (
    set -e
    local sources f
    sources=$(mktemp -d)
    trap 'rm -rf -- "$sources"' EXIT
    for f in /etc/apt/sources.list.d/*.{sources,list}; do
        [[ -f $f ]] || continue
        sed 's|http://deb.debian.org/|https://deb.debian.org/|g' "$f" > "$sources/${f##*/}"
    done
    local apt=(apt-get -o Acquire::Retries=3 -o "Dir::Etc::sourceparts=$sources")
    export DEBIAN_FRONTEND=noninteractive
    "${apt[@]}" update >&2 || exit 1
    # The runtime package is versioned by Debian release (e.g. libicu76).
    # Resolve it from the kit's signed indexes, without installing headers.
    if [[ ${1:-} == libicu-runtime ]]; then
        local icu
        icu=$(apt-cache -o "Dir::Etc::sourceparts=$sources" pkgnames |
            awk '/^libicu[0-9]+$/' | sort -V | tail -1)
        [[ -n $icu ]] || { echo 'No ICU runtime found in the sandbox repositories.' >&2; exit 1; }
        shift
        set -- "$icu" "$@"
    fi
    "${apt[@]}" install -y --no-install-recommends "$@" >&2
)
