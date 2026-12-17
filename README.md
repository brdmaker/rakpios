# newvmi-deps

Downloads for building the newvmi gateway image on a machine without full internet
access. This branch has no history in common with the RAK PiOS sources (`arm64`).

| | |
|---|---|
| `fetch_deps_macos.sh` | run on a Mac with Docker Desktop: fetches everything into `deps/` |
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
./fetch_deps_macos.sh --commit
#   --newvmi PATH              use a newvmi checkout instead of fetching its files
#   --rakpios-image FILE|URL   if RAK's latest GitHub release has no image asset
#   --skip-debs / --skip-docker / --skip-rakpios   to refresh one group only

# GitHub refuses one push over 2 GB, so push the commits one at a time:
git fetch origin newvmi-deps
for c in $(git rev-list --reverse origin/newvmi-deps..HEAD); do git push origin "$c:refs/heads/newvmi-deps"; done
```

No Docker login is needed. Anonymous Docker Hub pulls are limited per hour; the
script waits and retries when it hits the limit, so a run may pause for a while.

Without `--newvmi`, the script fetches only `newvmi_gw/image` and `newvmi_gw/config`
from `brdmaker/newvmi` (branch `claude/keen-ptolemy-fh78ll` until it is merged), using
your git credentials, into a temporary directory it deletes afterwards. Files over 95 MB are split into `.part-aa`, `.part-ab`, ... because
GitHub refuses files over 100 MB. Expect roughly 2 GB in total.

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
