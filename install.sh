#!/bin/sh
# Installs Bayerz for your user, without root. Read it before you run it:
#
#   curl -fsSLO https://raw.githubusercontent.com/pankaspe/bayerz/main/install.sh
#   less install.sh
#   sh install.sh
#
# What it does, and nothing else:
#   1. picks the archive for this computer: linux-x86_64-v3 (AVX2), else -v2;
#   2. downloads SHA256SUMS, its signature and that archive from GitHub, over HTTPS only;
#   3. checks the signature with minisign (it stops when minisign is missing, unless you
#      give --no-signature), then the archive's SHA-256;
#   4. unpacks the three files into ~/.local/share/bayerz/versions/X.Y.Z, runs
#      `bayerz version` from there, then points ~/.local/share/bayerz/current at it (the
#      version it replaces becomes `previous`, for `bayerz update --rollback`);
#   5. links ~/.local/bin/bayerz to ~/.local/share/bayerz/current/bayerz;
#   6. runs `bayerz launcher`: Bayerz in the applications menu, with its icon (two files in
#      ~/.local/share/applications and ~/.local/share/icons).
#
# Newer versions later: `bayerz update`. To remove Bayerz (the first folder also holds the
# Library's galleries; your photos and their edits are elsewhere, and stay):
#   bayerz launcher --remove
#   rm -r ~/.local/share/bayerz ~/.local/bin/bayerz
#
# Options: --version X.Y.Z   a given release instead of the latest (also an older one)
#          --from DIR        files already downloaded (SHA256SUMS, SHA256SUMS.minisig, archive)
#          --no-signature    install without minisign, on the SHA-256 alone (see step 3)
# $XDG_DATA_HOME, when set, replaces ~/.local/share. NO_COLOR turns colours off.

set -eu

REPO=https://github.com/pankaspe/bayerz
# The release key: the same as src/dist/bayerz.pub.
PUBKEY='RWTnk4uApDJ/cyMnsKAUPtes+l3DawyVhuXJX6G+QoQWeVdbPnmZnXHJ'

# --- Output -----------------------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR-}" ] && [ "${TERM-}" != dumb ]; then
    bold=$(printf '\033[1m') dim=$(printf '\033[2m') red=$(printf '\033[31m')
    green=$(printf '\033[32m') yellow=$(printf '\033[33m') cyan=$(printf '\033[36m')
    off=$(printf '\033[0m')
else
    bold='' dim='' red='' green='' yellow='' cyan='' off=''
fi
case "${LC_ALL:-${LC_CTYPE:-${LANG-}}}" in
*UTF-8* | *utf-8* | *UTF8* | *utf8*) s_ok='✓' s_step='›' s_warn='!' s_bad='✗' s_to='→' ;;
*) s_ok='+' s_step='>' s_warn='!' s_bad='x' s_to='->' ;;
esac

# A path as the user would type it: ~ for the home folder.
tilde() {
    # shellcheck disable=SC2088 # a ~ to show, not to expand
    case $1 in
    "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
    *) printf '%s' "$1" ;;
    esac
}
step() { printf '  %s%s%s %s%-10s%s %s\n' "$cyan" "$s_step" "$off" "$bold" "$1" "$off" "$2"; }
ok() { printf '  %s%s%s %s%-10s%s %s\n' "$green" "$s_ok" "$off" "$bold" "$1" "$off" "$2"; }
# A warning: its first line, then the explanation, indented.
spaced=''
warn() {
    spaced=1
    printf '\n  %s%s %s%s\n' "$yellow$bold" "$s_warn" "$1" "$off"
    shift
    for line in "$@"; do printf '    %s\n' "$line"; done
    printf '\n'
}
# Stops with exit code $1 (1: anything, 3: a signature or checksum that does not hold).
die() {
    code=$1
    shift
    printf '\n  %s%s %s%s\n' "$red$bold" "$s_bad" "$1" "$off" >&2
    shift
    for line in "$@"; do printf '    %s\n' "$line" >&2; done
    printf '\n' >&2
    exit "$code"
}

usage() {
    cat <<EOF
Usage: sh install.sh [--version X.Y.Z] [--from DIR] [--no-signature]

Installs Bayerz into ${XDG_DATA_HOME:-~/.local/share}/bayerz and links ~/.local/bin/bayerz.
Read the script first: every step is explained at its top.
EOF
}

# --- Options ----------------------------------------------------------------------------

want=''
from=''
nosig=''
while [ $# -gt 0 ]; do
    case $1 in
    --version) [ $# -ge 2 ] || die 1 "--version needs a version, like 0.6.3"; want=$2; shift 2 ;;
    --version=*) want=${1#*=}; shift ;;
    --from) [ $# -ge 2 ] || die 1 "--from needs a folder"; from=$2; shift 2 ;;
    --from=*) from=${1#*=}; shift ;;
    --no-signature) nosig=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) die 1 "unknown option: $1" "sh install.sh --help lists them." ;;
    esac
done
is_version() {
    printf '%s\n' "$1" | grep -Eqx '[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}'
}
want=${want#v}
if [ -n "$want" ] && ! is_version "$want"; then
    die 1 "not a version: $want" "A version looks like 0.6.3."
fi

printf '\n  %sBayerz installer%s\n\n' "$bold" "$off"

# --- This computer ----------------------------------------------------------------------

[ "$(id -u)" -ne 0 ] || die 1 "run this as your own user, not as root" \
    "Bayerz installs into your home folder and needs no root."
[ -n "${HOME-}" ] && [ -d "$HOME" ] || die 1 "HOME is not set to a folder"

os=$(uname -s) arch=$(uname -m)
[ "$os" = Linux ] && [ "$arch" = x86_64 ] || die 1 "no release for $os $arch yet" \
    "Bayerz can be built from source: see the README."

if grep -qw avx2 /proc/cpuinfo 2>/dev/null; then
    platform=linux-x86_64-v3
    step Computer "$platform ${dim}(a processor with AVX2)$off"
else
    platform=linux-x86_64-v2
    step Computer "$platform ${dim}(no AVX2: the same pictures, slower on the processor)$off"
fi

for tool in tar gzip sha256sum mktemp; do
    command -v "$tool" >/dev/null 2>&1 || die 1 "$tool is needed and was not found"
done
if [ -z "$from" ]; then
    if command -v curl >/dev/null 2>&1; then
        fetch() { curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL --max-filesize "$3" -o "$2" "$1"; }
    elif command -v wget >/dev/null 2>&1; then
        # wget cannot refuse a redirect away from HTTPS, nor stop at a size: the signature
        # covers the first, a file size limit the second.
        [ -z "$nosig" ] || die 1 "--no-signature needs curl" \
            "wget cannot refuse a redirect away from HTTPS; without the signature nothing else would notice."
        fetch() { (ulimit -f $(($3 / 512 + 1)) && wget --https-only --max-redirect=5 -q -O "$2" "$1"); }
    else
        die 1 "curl or wget is needed to download Bayerz"
    fi
fi

case ${XDG_DATA_HOME-} in
/*) root=$XDG_DATA_HOME/bayerz ;;
*) root=$HOME/.local/share/bayerz ;;
esac
bindir=$HOME/.local/bin

tmp=$(mktemp -d)
staging=''
aside=''
cleanup() {
    rm -rf "$tmp"
    if [ -n "$staging" ]; then rm -rf "$staging"; fi
    # The folder set aside (previous may point to it) comes back.
    if [ -n "$aside" ] && [ -d "$aside" ]; then mv "$aside" "$root/versions/$version"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# --- Download ---------------------------------------------------------------------------

# get NAME MAXBYTES: one release file into $tmp, from GitHub or from --from.
get() {
    if [ -n "$from" ]; then
        [ -f "$from/$1" ] || die 1 "$from/$1 is missing"
        cp "$from/$1" "$tmp/$1"
    else
        fetch "$base/$1" "$tmp/$1" "$2" || die 1 "could not download $1" \
            "From: $base/$1" "Check the connection; every release is listed at $REPO/releases."
    fi
}

if [ -n "$from" ]; then
    base=$from
elif [ -n "$want" ]; then
    base=$REPO/releases/download/v$want
else
    base=$REPO/releases/latest/download
fi
get SHA256SUMS 65536
get SHA256SUMS.minisig 4096
if [ -n "$from" ]; then
    ok Files "SHA256SUMS and its signature ${dim}(from $(tilde "$from"))$off"
else
    ok Download "SHA256SUMS and its signature ${dim}($base)$off"
fi

# --- Signature --------------------------------------------------------------------------

unchecked='The SHA-256 alone proves the archive was not damaged on the way, not who made it:'
unchecked2='whoever could replace the archive could replace SHA256SUMS as well.'
# Without a signature check: stops, unless --no-signature says to go on.
unsigned() {
    first=$1
    shift
    if [ -n "$nosig" ]; then
        warn "$first" "$unchecked" "$unchecked2"
    else
        die 3 "$first Nothing was installed." "$@"
    fi
}
if [ -z "$PUBKEY" ]; then
    unsigned "This installer carries no release key: the signature cannot be checked." \
        "Use the install.sh of a release, or give --no-signature to rely on the SHA-256 alone."
elif command -v minisign >/dev/null 2>&1; then
    minisign -Vqm "$tmp/SHA256SUMS" -x "$tmp/SHA256SUMS.minisig" -P "$PUBKEY" >/dev/null 2>&1 ||
        die 3 "the signature of SHA256SUMS does not hold: nothing was installed" \
            "These files were not signed with the Bayerz release key. Do not use them."
    ok Signature "good ${dim}(minisign, key ${PUBKEY%"${PUBKEY#????????????}"}...)$off"
else
    unsigned "minisign is not installed: the signature cannot be checked." \
        "Install minisign (most distributions package it, as 'minisign') and run this again." \
        "Or give --no-signature to rely on the SHA-256 alone: $unchecked" "$unchecked2"
fi

# --- Archive ----------------------------------------------------------------------------

# The one line of SHA256SUMS for this platform: HASH, two spaces, bayerz-X.Y.Z-PLATFORM.tar.gz.
line=$(grep -E "^[0-9a-f]{64} [ *]bayerz-[0-9]+\.[0-9]+\.[0-9]+-$platform\.tar\.gz\$" "$tmp/SHA256SUMS" || true)
[ -n "$line" ] || die 1 "this release has no archive for $platform"
[ "$(printf '%s\n' "$line" | wc -l)" -eq 1 ] || die 1 "SHA256SUMS lists two archives for $platform"
sum=${line%% *}
archive=${line#* }
archive=${archive#[ *]}
version=${archive#bayerz-}
version=${version%-"$platform".tar.gz}
is_version "$version" || die 1 "SHA256SUMS names an odd archive: $archive"
if [ -n "$want" ] && [ "$version" != "$want" ]; then
    die 1 "asked for $want, the release holds $version"
fi
step Release "Bayerz $version"

get "$archive" 268435456
if [ -n "$from" ]; then
    again="The file was damaged or replaced since it was made. Download the release files again."
else
    again="The file was damaged or replaced on the way. Try again later."
fi
[ "$(sha256sum "$tmp/$archive" | cut -d' ' -f1)" = "$sum" ] ||
    die 3 "$archive does not match its SHA-256: nothing was installed" "$again"
ok Archive "$archive ${dim}(SHA-256 matches)$off"

# Exactly one folder and its three files: nothing else is unpacked.
folder=bayerz-$version-$platform
listing=$(tar -tzf "$tmp/$archive" | sed 's|/$||' | sort)
expected=$(printf '%s\n' "$folder" "$folder/LICENSE" "$folder/bayerz" "$folder/bayerz-decode" | sort)
[ "$listing" = "$expected" ] || die 1 "$archive holds other files than Bayerz's three"
mkdir "$tmp/unpack"
tar -xzf "$tmp/$archive" -C "$tmp/unpack"
for f in bayerz bayerz-decode LICENSE; do
    [ -f "$tmp/unpack/$folder/$f" ] && [ ! -L "$tmp/unpack/$folder/$f" ] ||
        die 1 "$archive: $f is not a plain file"
done

# --- Install ----------------------------------------------------------------------------

# Sets $found to the version folder link $1 points to (empty when there is no link); stops
# when the folder holds something this script did not make.
link_target() {
    found=''
    if [ -L "$root/$1" ]; then
        t=$(readlink "$root/$1")
        case $t in
        versions/*/* | versions/.* | versions/) die 1 "$root/$1 points somewhere else: $t" "Move $root away and run this again." ;;
        versions/*) found=${t#versions/} ;;
        *) die 1 "$root/$1 points somewhere else: $t" "Move $root away and run this again." ;;
        esac
    elif [ -e "$root/$1" ]; then
        die 1 "$root/$1 is not a link" "Move $root away and run this again."
    fi
}
# Points link $1 at versions/$2 in one rename where mv can (-T), else unlink and link.
point() {
    # A link left by a stopped run would be followed by ln, into the folder it points to.
    rm -f "$root/.$1.new"
    ln -s "versions/$2" "$root/.$1.new"
    mv -Tf "$root/.$1.new" "$root/$1" 2>/dev/null || {
        rm -f "$root/$1"
        mv "$root/.$1.new" "$root/$1"
    }
}

mkdir -p "$root/versions"
link_target previous
link_target current
current=$found

# True when version $1 comes before version $2 (both X.Y.Z).
older() {
    a=$1 b=$2
    for _ in 1 2 3; do
        x=${a%%.*} y=${b%%.*}
        [ "$x" -lt "$y" ] && return 0
        [ "$x" -gt "$y" ] && return 1
        a=${a#*.} b=${b#*.}
    done
    return 1
}
if [ -z "$want" ] && [ -n "$current" ] && is_version "$current" && older "$version" "$current"; then
    die 1 "this release ($version) is older than the installed one ($current): nothing was changed" \
        "To go back to it all the same: sh install.sh --version $version"
fi

if [ "$current" = "$version" ]; then
    ok Install "Bayerz $version is already the current version ${dim}($(tilde "$root"))$off"
else
    staging=$root/versions/.$version.partial
    rm -rf "$staging"
    mkdir "$staging"
    for f in bayerz bayerz-decode LICENSE; do mv "$tmp/unpack/$folder/$f" "$staging/$f"; done
    chmod 755 "$staging/bayerz" "$staging/bayerz-decode"
    chmod 644 "$staging/LICENSE"
    if [ -e "$root/versions/$version" ]; then
        aside=$root/versions/.$version.old
        rm -rf "$aside"
        mv "$root/versions/$version" "$aside"
    fi
    mv "$staging" "$root/versions/$version"
    staging=$root/versions/$version
    answer=$("$root/versions/$version/bayerz" version 2>/dev/null || true)
    [ "$answer" = "bayerz $version" ] || die 1 "the new bayerz does not run on this computer" \
        "It answered: ${answer:-nothing}. Bayerz needs glibc 2.28 or later. Nothing was changed."
    staging=''
    if [ -n "$aside" ]; then rm -rf "$aside"; aside=''; fi
    if [ -n "$current" ]; then point previous "$current"; fi
    point current "$version"
    if [ -n "$current" ]; then
        ok Install "$(tilde "$root/versions/$version") ${dim}(previous: $current)$off"
    else
        ok Install "$(tilde "$root/versions/$version")"
    fi
fi

# --- On the PATH ------------------------------------------------------------------------

target=$root/current/bayerz
mkdir -p "$bindir"
if [ -L "$bindir/bayerz" ] && [ "$(readlink "$bindir/bayerz")" = "$target" ]; then
    :
elif [ -e "$bindir/bayerz" ] || [ -L "$bindir/bayerz" ]; then
    die 1 "$bindir/bayerz exists and is not this install's" \
        "Bayerz $version is in $root, but $bindir/bayerz was left as it is." \
        "Move it away and run this again."
else
    ln -s "$target" "$bindir/bayerz"
fi
ok Link "$(tilde "$bindir/bayerz") ${dim}$s_to $(tilde "$target")$off"

# --- In the applications menu -----------------------------------------------------------

# Versions before 0.16.2 have no such command; and Bayerz works without the entry.
if "$target" launcher >/dev/null 2>&1; then
    ok Menu "Bayerz is in the applications menu"
else
    step Menu "no entry in the applications menu ${dim}(start it with 'bayerz darkroom')$off"
fi

case ":${PATH-}:" in
*":$bindir:"*) ;;
*)
    warn "$(tilde "$bindir") is not on your PATH: the shell will not find bayerz yet." \
        "bash, zsh:  echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.profile  (then log in again)" \
        "fish:       fish_add_path ~/.local/bin"
    ;;
esac

[ -n "$spaced" ] || printf '\n'
printf '  %sBayerz %s is installed.%s Start with %sbayerz help%s.\n' "$green$bold" "$version" "$off" "$bold" "$off"
printf '  %sNewer versions: bayerz update. To remove: bayerz launcher --remove; rm -r %s %s/bayerz%s\n\n' "$dim" "$(tilde "$root")" "$(tilde "$bindir")" "$off"
