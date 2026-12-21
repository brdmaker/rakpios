#!/bin/bash
#
# fetch_deps_macos.sh -- download everything the newvmi gateway image build needs
# from the internet, so the image can be built on a machine that cannot reach
# Docker Hub, the Debian and Raspberry Pi mirrors, or RAK's release downloads.
#
# Run on a Mac with Docker Desktop (Apple silicon runs the arm64 images natively;
# Intel Macs emulate them). Works with macOS's own bash 3.2; needs no Homebrew.
#
#   ./fetch_deps_macos.sh [--commit] [--update] [--rakpios-image FILE|URL]
#                         [--build PATH | --build-ref REF] [--gw PATH | --gw-ref REF]
#                         [--skip-docker] [--skip-debs] [--skip-rakpios]
#
#   --build / --build-ref  brdmaker/newvmi_gw_image_build: package list, locks, stack
#                    script (default: cloned at main)
#   --gw / --gw-ref  brdmaker/newvmi_gw: the ChirpStack compose file (default: config/
#                    of production). Both cloned with your own GitHub login. Nothing
#                    from them is written here: the compose file holds secrets and
#                    this repository is PUBLIC.
#   --rakpios-image  RAK PiOS release image (.img.xz or .zip), a file or a URL;
#                    default: the newest release asset of RAKWireless/rakpios
#   --update         resolve the newest versions instead of the locked ones, and write
#                    new lock files to deps/locks/ (commit them into newvmi_gw_image_build)
#   --commit         commit each group (debs, docker, rakpios) separately, ready to
#                    push one commit at a time (GitHub refuses a push over 2 GB)
#
# Writes deps/ next to this script:
#   deps/debs/           local apt repository (arm64 .debs + Packages) for
#                        image/chroot/packages.txt, Debian trixie + Raspberry Pi
#   deps/docker/         docker-images.tar.gz (every stack image, linux/arm64,
#                        chirpstack-certificates built) and images.lock
#   deps/rakpios/        the RAK PiOS base image
#   deps/SHA256SUMS      checksums of the whole files (also per group); files over
#                        95 MB are split into .part-aa, .part-ab, ...
#   deps/MANIFEST        what was fetched, when, from which commits
#   deps/locks/          the versions this fetch used, as lock files
#
# Versions come from newvmi_gw_image_build's lock files: stack/images.lock
# (Docker images by digest), chroot/packages.lock (every .deb version, Debian from
# snapshot.debian.org at a fixed time) and base.lock (RAK PiOS image URL + sha256).
# A fetch with the same locks gets the same files, or fails and says which one moved.
# Without a lock file (or with --update) that part resolves the newest versions.
#
# Rebuild the whole files on the build machine with ./assemble.sh.
#
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NEWVMI=""; NEWVMI_REF="production"; BUILD_REF="main"; GWDIR=""; RAKIMG=""; DO_DOCKER=1; DO_DEBS=1; DO_RAK=1; COMMIT=0; UPDATE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --build|--newvmi) NEWVMI="$2"; shift ;;
        --build-ref) BUILD_REF="$2"; shift ;;
        --gw) GWDIR="$2"; shift ;;
        --gw-ref|--newvmi-ref) NEWVMI_REF="$2"; shift ;;
        --rakpios-image) RAKIMG="$2"; shift ;;
        --skip-docker) DO_DOCKER=0 ;;
        --skip-debs) DO_DEBS=0 ;;
        --skip-rakpios) DO_RAK=0 ;;
        --commit) COMMIT=1 ;;
        --update) UPDATE=1 ;;
        -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done
log() { printf '\n== %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
# Both repositories are private: use whatever GitHub login this Mac already has, never
# an interactive prompt. In order: the gh CLI's login, an SSH key, git's HTTPS
# credential helper (macOS Keychain).
fetch_repo() {   # fetch_repo NAME REF DEST [sparse dirs...]
    local name="$1" ref="$2" dest="$3"; shift 3
    clone_try() {   # clone_try URL [git -c options...]
        local url="$1"; shift
        rm -rf "$dest"
        GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new" \
            git "$@" clone -q --depth 1 --filter=blob:none --sparse --branch "$ref" "$url" "$dest" 2>"$WORK/clone.err"
    }
    local how=""
    if command -v gh >/dev/null && gh auth status >/dev/null 2>&1 \
       && clone_try "https://github.com/brdmaker/$name" -c credential.helper= -c 'credential.helper=!gh auth git-credential'; then
        how="gh login"
    elif clone_try "git@github.com:brdmaker/$name.git"; then
        how="SSH key"
    elif clone_try "https://github.com/brdmaker/$name"; then
        how="git credential helper"
    else
        cat "$WORK/clone.err" >&2
        die "cannot clone brdmaker/$name with this Mac's GitHub credentials. Log in once with
       'gh auth login' (or add an SSH key to GitHub), or pass a checkout (--build / --gw)."
    fi
    if [ $# -gt 0 ]; then git -C "$dest" sparse-checkout set "$@"; else git -C "$dest" sparse-checkout disable; fi
    echo "    $name ($ref) cloned with: $how"
}
if [ -z "$NEWVMI" ]; then
    log "image build: brdmaker/newvmi_gw_image_build ($BUILD_REF)"
    NEWVMI="$WORK/build"; fetch_repo newvmi_gw_image_build "$BUILD_REF" "$NEWVMI"
fi
if [ -z "$GWDIR" ]; then
    log "gateway code: brdmaker/newvmi_gw ($NEWVMI_REF), config/ only"
    GWDIR="$WORK/gw"; fetch_repo newvmi_gw "$NEWVMI_REF" "$GWDIR" config
fi
NEWVMI="$(cd "$NEWVMI" && pwd)"; GWDIR="$(cd "$GWDIR" && pwd)"
IMGDIR="$NEWVMI"
[ -f "$IMGDIR/stack/prepare_stack.sh" ] && [ -f "$IMGDIR/chroot/packages.txt" ] \
    || die "$NEWVMI is not a brdmaker/newvmi_gw_image_build checkout"
[ -f "$GWDIR/config/docker-compose.chirpstack.yml" ] || die "$GWDIR is not a brdmaker/newvmi_gw checkout"
command -v docker >/dev/null && docker info >/dev/null 2>&1 || die "Docker Desktop is not running"
command -v shasum >/dev/null || die "shasum missing"
[ "$(git -C "$HERE" rev-parse --abbrev-ref HEAD 2>/dev/null)" = newvmi-deps ] \
    || echo "WARNING: $HERE is not on branch newvmi-deps." >&2

DEPS="$HERE/deps"
mkdir -p "$DEPS"
NEWVMI_REV="build $(git -C "$NEWVMI" rev-parse --short HEAD 2>/dev/null || echo unknown), gw $(git -C "$GWDIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"

# --- 1. Debian packages ---------------------------------------------------------------
if [ "$DO_DEBS" -eq 1 ]; then
    log "Debian packages (trixie arm64 + Raspberry Pi archive)"
    rm -rf "$DEPS/debs"; mkdir -p "$DEPS/debs" "$WORK/keys"
    # The Raspberry Pi archive key as RAK PiOS ships it (stage0 of the arm64 branch):
    # re-signed in 2025 with SHA-512. The raspberrypi.gpg.key download still carries the
    # SHA-1 binding that trixie's apt has rejected since 2026-02-01.
    cp "$HERE/keys/raspberrypi-archive-keyring.pgp" "$WORK/keys/"
    PKGS="$(grep -vE '^[[:space:]]*(#|$)' "$IMGDIR/chroot/packages.txt" | tr '\n' ' ')"
    PLOCK="$IMGDIR/chroot/packages.lock"
    if [ "$UPDATE" -eq 0 ] && [ -f "$PLOCK" ]; then
        MODE=use
        SNAP="$(awk '/^# debian-snapshot:/ {print $3}' "$PLOCK")"
        CONTAINER="$(awk '/^# container:/ {print $3}' "$PLOCK")"
        [ -n "$SNAP" ] && [ -n "$CONTAINER" ] || die "$PLOCK lacks its debian-snapshot or container line"
        grep -vE '^[[:space:]]*(#|$)' "$PLOCK" > "$WORK/keys/want"
        echo "locked: $(wc -l < "$WORK/keys/want" | tr -d ' ') packages, Debian as of $SNAP"
    else
        MODE=update
        SNAP="$(date -u +%Y%m%dT%H%M%SZ)"
        CONTAINER=debian:trixie
        echo "$PKGS" | tr ' ' '\n' | grep . > "$WORK/keys/want"
        echo "resolving the newest versions (Debian as of $SNAP): $PKGS"
    fi
    # The container is pinned too: what is already installed in it decides which
    # dependencies get downloaded.
    for n in 1 2 3 4 5 6 7 8; do        # anonymous Docker Hub pulls are rate limited
        docker pull -q --platform linux/arm64 "$CONTAINER" >/dev/null 2>&1 && break
        [ "$n" -eq 8 ] && die "cannot pull $CONTAINER from Docker Hub"
        echo "    Docker Hub refused $CONTAINER (rate limit?); retrying in 10 minutes ($n/7)"; sleep 600
    done
    if [ "$MODE" = update ]; then
        CONTAINER="$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' debian:trixie | grep -m1 'debian@')"
    fi
    # Debian comes from snapshot.debian.org at $SNAP, so the same lock always finds the
    # same versions. The Raspberry Pi archive has no snapshots and drops old versions:
    # if a locked one is gone, the error names it (the deps branch still has the file).
    docker run --rm --platform linux/arm64 -e SNAP="$SNAP" -e MODE="$MODE" \
        -v "$DEPS/debs:/out" -v "$WORK/keys:/keys:ro" "$CONTAINER" bash -euc '
        rm -f /etc/apt/sources.list.d/*.sources /etc/apt/sources.list
        S=http://snapshot.debian.org/archive
        {
            echo "deb [check-valid-until=no] $S/debian/$SNAP trixie main"
            echo "deb [check-valid-until=no] $S/debian/$SNAP trixie-updates main"
            echo "deb [check-valid-until=no] $S/debian-security/$SNAP trixie-security main"
            echo "deb [signed-by=/keys/raspberrypi-archive-keyring.pgp] http://archive.raspberrypi.com/debian trixie main"
        } > /etc/apt/sources.list
        export DEBIAN_FRONTEND=noninteractive
        apt-get -o Acquire::Retries=5 update -q
        # shellcheck disable=SC2046
        apt-get -o Acquire::Retries=5 install -y -q --download-only --no-install-recommends $(cat /keys/want)
        cp /var/cache/apt/archives/*.deb /out/
        cd /out
        for d in *.deb; do dpkg-deb -f "$d" Package Version | paste -sd= | sed "s/^Package: //; s/=Version: /=/"; done \
            | sort > /tmp/got
        if [ "$MODE" = use ] && ! diff -u /keys/want /tmp/got > /tmp/diff; then
            echo "ERROR: the download differs from packages.lock:" >&2; cat /tmp/diff >&2; exit 1
        fi
        cp /tmp/got /out/.lock-body
        apt-get install -y -q --no-install-recommends dpkg-dev >/dev/null
        dpkg-scanpackages -m . /dev/null > Packages 2>/dev/null && gzip -kf Packages
        echo "$(ls /out/*.deb | wc -l) packages"'
    mkdir -p "$DEPS/locks"
    {
        echo "# Debian packages for image/chroot/packages.txt, arm64: every .deb, exact version."
        echo "# Written by fetch_deps_macos.sh --update $(date -u +%Y-%m-%dT%H:%M:%SZ)."
        echo "# debian-snapshot: $SNAP"
        echo "# container: $CONTAINER"
        cat "$DEPS/debs/.lock-body"
    } > "$DEPS/locks/packages.lock"
    rm -f "$DEPS/debs/.lock-body"
fi

# --- 2. Docker images -----------------------------------------------------------------
if [ "$DO_DOCKER" -eq 1 ]; then
    log "Docker images (linux/arm64)"
    rm -rf "$DEPS/docker"; mkdir -p "$DEPS/docker"
    STACK_LOCK="$( [ "$UPDATE" -eq 1 ] && echo update || true )" \
        STACK_COMPOSE="$GWDIR/config/docker-compose.chirpstack.yml" "$IMGDIR/stack/prepare_stack.sh" "$WORK/stack"
    mkdir -p "$DEPS/locks"; cp "$WORK/stack/images.lock" "$DEPS/locks/images.lock"
    gzip -n -c "$WORK/stack/chirpstack-images.tar" > "$DEPS/docker/docker-images.tar.gz"
    cp "$WORK/stack/images.lock" "$DEPS/docker/images.lock"
    rm -rf "$WORK/stack"
fi

# --- 3. RAK PiOS base image ---------------------------------------------------------
if [ "$DO_RAK" -eq 1 ]; then
    log "RAK PiOS base image"
    BLOCK="$IMGDIR/base.lock"
    WANT_SHA=""
    if [ "$UPDATE" -eq 0 ] && [ -f "$BLOCK" ]; then
        WANT_SHA="$(awk '$1=="sha256" {print $2}' "$BLOCK")"
        [ -n "$RAKIMG" ] || RAKIMG="$(awk '$1=="url" {print $2}' "$BLOCK")"
        echo "locked: $RAKIMG"
    fi
    if [ -z "$RAKIMG" ]; then
        RAKIMG="$(curl -fsSL https://api.github.com/repos/RAKWireless/rakpios/releases/latest \
            | grep -oE '"browser_download_url": *"[^"]+\.(img\.xz|zip)"' | head -1 | sed -E 's/.*"(https[^"]+)"/\1/')" || true
        [ -n "$RAKIMG" ] || die "no image found in RAK's latest GitHub release; download it from RAK and pass --rakpios-image FILE"
    fi
    rm -rf "$DEPS/rakpios"; mkdir -p "$DEPS/rakpios"
    case "$RAKIMG" in
        http://*|https://*) echo "downloading $RAKIMG"; curl -fL --progress-bar -o "$DEPS/rakpios/$(basename "$RAKIMG")" "$RAKIMG" ;;
        *) [ -f "$RAKIMG" ] || die "$RAKIMG not found"; cp "$RAKIMG" "$DEPS/rakpios/" ;;
    esac
    GOT_SHA="$(shasum -a 256 "$DEPS/rakpios/$(basename "$RAKIMG")" | awk '{print $1}')"
    if [ -n "$WANT_SHA" ] && [ "$GOT_SHA" != "$WANT_SHA" ]; then
        die "$(basename "$RAKIMG") has sha256 $GOT_SHA, base.lock says $WANT_SHA"
    fi
    mkdir -p "$DEPS/locks"
    {
        echo "# RAK PiOS base image of the newvmi gateway image."
        echo "url $( case "$RAKIMG" in http*) echo "$RAKIMG" ;; *) echo "(local file) $(basename "$RAKIMG")" ;; esac )"
        echo "sha256 $GOT_SHA"
    } > "$DEPS/locks/base.lock"
fi

# --- checksums, split, manifest -----------------------------------------------------
log "checksums and splitting"
cd "$DEPS"
# Per group, so a group skipped on this run keeps its parts and its checksums.
for g in debs docker rakpios; do
    [ -d "$g" ] || continue
    if [ -n "$(find "$g" -name '*.part-*' -print -quit)" ]; then
        echo "$g: unchanged (already split)"; continue
    fi
    find "$g" -type f ! -name SHA256SUMS | sort > "$WORK/files"
    : > "$g/SHA256SUMS"
    while read -r f; do shasum -a 256 "$f" >> "$g/SHA256SUMS"; done < "$WORK/files"
    while read -r f; do
        if [ "$(wc -c < "$f" | tr -d ' ')" -gt 99614720 ]; then   # 95 MB; GitHub refuses files over 100 MB
            split -b 95m "$f" "$f.part-"
            rm "$f"
            echo "split $f into $(ls "$f".part-* | wc -l | tr -d ' ') parts"
        fi
    done < "$WORK/files"
done
: > SHA256SUMS
for g in debs docker rakpios; do
    if [ -f "$g/SHA256SUMS" ]; then cat "$g/SHA256SUMS" >> SHA256SUMS; fi
done
{
    echo "fetched:   $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(uname -sm)"
    echo "sources:   $NEWVMI_REV"
    if [ -d debs ]; then
        echo "debs:      $(grep -c '\.deb$' debs/SHA256SUMS) packages for: $(grep -vE '^[[:space:]]*(#|$)' "$IMGDIR/chroot/packages.txt" | tr '\n' ' ')"
    fi
    if [ -f docker/images.lock ]; then echo "docker:"; sed 's/^/  /' docker/images.lock; fi
    if [ -d rakpios ]; then echo "rakpios:   $(grep -v SHA256SUMS rakpios/SHA256SUMS | awk '{print $2}' | xargs -n1 basename | tr '\n' ' ')"; fi
    echo "versions:  $( [ "$UPDATE" -eq 1 ] && echo "newest (--update): new lock files in deps/locks/" || echo "from newvmi's lock files where present (copies in deps/locks/)" )"
} > MANIFEST
cat MANIFEST
du -sh "$DEPS"

# --- commit, one group per commit ------------------------------------------------------
if [ "$COMMIT" -eq 1 ]; then
    log "committing"
    cd "$HERE"
    for g in debs docker rakpios; do
        [ -d "deps/$g" ] || continue
        git add -A "deps/$g"
        git diff --cached --quiet || git commit -q -m "deps: $g ($(date -u +%Y-%m-%d), $NEWVMI_REV)"
    done
    git add deps/SHA256SUMS deps/MANIFEST deps/locks
    git diff --cached --quiet || git commit -q -m "deps: checksums and manifest"
    git log --oneline -6
    cat <<'EOF'

Push with ./update_deps.sh --push-only (one commit at a time: GitHub refuses a single
push over 2 GB).
EOF
else
    echo
    echo "Next: commit deps/ (or rerun with --commit), then ./update_deps.sh --push-only."
fi
