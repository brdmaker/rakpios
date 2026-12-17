# newvmi-deps

Downloads for building the newvmi gateway image on a machine without full internet
access. This branch has no history in common with the RAK PiOS sources (`arm64`).

| | |
|---|---|
| `update_deps.sh` | run on the Mac: pull, fetch, commit and push in one go |
| `fetch_deps_macos.sh` | the fetch itself (Docker Desktop): everything into `deps/` |
| `assemble.sh` | run on the build machine: joins the split files and verifies them |
| `deps/debs/` | apt repository: the packages in newvmi's `image/chroot/packages.txt`, Debian trixie + Raspberry Pi, arm64 |
| `deps/docker/` | `docker-images.tar.gz`: every image of the gateway's Docker stack for arm64, and `images.lock` |
| `deps/rakpios/` | the RAK PiOS release image the gateway image starts from |
| `deps/SHA256SUMS`, `deps/MANIFEST` | checksums of the whole files; what was fetched, when, from which newvmi commit |

**This repository is public.** Only public artifacts go here: Debian packages, public
container images, RAK's release image. The gateway's `docker-compose.yml` holds the
ChirpStack API secret and the Postgres password, so the script reads it from your
newvmi checkout and never writes it into this branch.

## On the Mac

```bash
git clone --single-branch --depth 1 -b newvmi-deps https://github.com/brdmaker/rakpios rakpios-deps
cd rakpios-deps
./update_deps.sh
```

`update_deps.sh` does the whole round: pulls this branch, runs
`fetch_deps_macos.sh --commit` and pushes the new commits one at a time (GitHub refuses
a single push over 2 GB). It stops at the first failure, and a rerun continues where
the push stopped. Options go to `fetch_deps_macos.sh`:

```bash
./update_deps.sh --skip-rakpios                         # refresh only debs and docker
./update_deps.sh --rakpios-image ~/Downloads/<image>    # if RAK's release has no image asset
./update_deps.sh --newvmi ~/src/newvmi                  # use a local newvmi checkout
./update_deps.sh --push-only                            # only push what an earlier run committed
```

No Docker login is needed. Anonymous Docker Hub pulls are limited per hour; the
script waits and retries when it hits the limit, so a run may pause for a while.

Without `--newvmi`, the script fetches only `newvmi_gw/image` and `newvmi_gw/config`
from `brdmaker/newvmi` (branch `claude/keen-ptolemy-fh78ll` until it is merged), using
your git credentials, into a temporary directory it deletes afterwards. Files over 95 MB are split into `.part-aa`, `.part-ab`, ... because
GitHub refuses files over 100 MB. Expect roughly 2 GB in total.

## Versions

The fetch is pinned by lock files in newvmi (`newvmi_gw/image/`):

| lock | pins |
|---|---|
| `stack/images.lock` | every Docker image by registry digest (and the certificates image's base) |
| `chroot/packages.lock` | every `.deb` by exact version; Debian from snapshot.debian.org at a fixed time; the container that resolves them by digest |
| `base.lock` | the RAK PiOS image: URL and sha256 |

With the same locks a fetch gets the same files, or stops and names what moved. Two
limits: the Raspberry Pi archive keeps no old versions (Debian's snapshot does), and the
certificates image installs Alpine packages from a live repository. For those, the
files committed on this branch are the reproducible copy: a build from a given commit
here is always the same.

To move to newer versions, fetch with `--update`, then commit the files in
`deps/locks/` into newvmi:

```bash
./update_deps.sh --update                              # everything
./update_deps.sh --update --skip-docker --skip-rakpios # only the Debian packages
```

## On the build machine

```bash
./assemble.sh /tmp/deps
sudo /path/to/newvmi/newvmi_gw/image/build_image.sh \
    --base /tmp/deps/rakpios/<image> \
    --debs /tmp/deps/debs \
    --stack-images /tmp/deps/docker/docker-images.tar.gz
```

The build then needs no Docker Hub, no Debian or Raspberry Pi mirror and no RAK
download. The Python packages of the gateway services still come from PyPI.
