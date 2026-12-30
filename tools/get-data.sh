#!/bin/zsh
# Fetch only assets listed in Git. Stage beside the destination so rename is atomic.
set -eu
cd "${0:A:h}/.."
repo=${1:-${PANAME_REPO:-}}
if [[ -z $repo ]]; then
    remote=$(git remote get-url origin 2>/dev/null || true)
    case $remote in
        https://github.com/*|ssh://git@github.com/*|git://github.com/*) repo=${remote#*github.com/} ;;
        git@github.com:*) repo=${remote#*:} ;;
    esac
fi
repo=${repo%/}
repo=${repo%.git}
if [[ ! $repo =~ '^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$' || $repo == -* ]]; then
    print -u2 'Cannot find the GitHub project. Run zsh tools/get-data.sh OWNER/REPO.'
    exit 1
fi

verified() {
    [[ -f $1 && $(stat -f %z "$1") == "$bytes" ]] || return 1
    local digest
    digest=$(shasum -a 256 "$1") || return 1
    [[ ${digest%% *} == "$hash" ]]
}

download() {
    local url="https://github.com/$repo/releases/download/$tag/$asset"
    if [[ ${PANAME_GH:-0} != 1 ]]; then
        curl --fail --location --show-error --retry 2 --output "$part" "$url" && return 0
    fi
    if (( $+commands[gh] )); then
        gh release download "$tag" --repo "$repo" --pattern "$asset" --output - > "$part" && return 0
    fi
    print -u2 "Cannot download $asset from $repo release $tag. For a private project, sign in with gh auth login."
    return 1
}

part=''
trap 'if [[ -n $part ]]; then rm -f "$part"; fi' EXIT
trap 'exit 1' INT TERM HUP
failed=0
typeset -A seen
while read -r file tag asset bytes hash licence; do
    [[ -z $file || $file == \#* ]] && continue
    case $file in
        scans/scans.pack|scans/CREDITS.txt|plans/sixth-1.plan) seen[$file]=1 ;;
        # the game also runs without the recordings, so they need not be listed
        sounds/sounds.pack|sounds/SOUND-CREDITS.txt) ;;
        *) print -u2 "Unexpected file in tools/data.txt: $file"; exit 1 ;;
    esac
    if [[ ! $bytes =~ '^[1-9][0-9]*$' || ! $hash =~ '^[0-9a-f]{64}$' || -z $licence ]]; then
        print -u2 "Cannot verify $file. The owner must fill in bytes, SHA-256 and licence for $asset in tools/data.txt."
        failed=1
        continue
    fi
    if verified "$file"; then
        print "Verified $file"
        continue
    fi
    print "Missing or damaged $file. Fetching $tag/$asset from the start."
    mkdir -p "${file:h}"
    part=$(mktemp "$file.part.XXXXXXXX")
    if download </dev/null && verified "$part" && [[ ! -d $file ]]; then
        mv -f "$part" "$file"
        print "Installed $file"
    else
        print -u2 "Could not install $file. Expected $bytes bytes and SHA-256 $hash. Check the release and run this command again."
        rm -f "$part"
        failed=1
    fi
    part=''
done < tools/data.txt
for file in scans/scans.pack scans/CREDITS.txt plans/sixth-1.plan; do
    if [[ -z ${seen[$file]:-} ]]; then
        print -u2 "Missing entry for $file in tools/data.txt"
        failed=1
    fi
done
exit $failed
