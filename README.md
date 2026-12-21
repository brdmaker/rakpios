# newvmi-deps

Storage for the downloads of the newvmi gateway image build: the Debian/Raspberry Pi
packages, the ChirpStack container images (arm64) and the RAK PiOS base image, under
`deps/`. Files over 95 MB are split for GitHub; `deps/SHA256SUMS` covers the whole files.

The scripts that fill and read it are in
[brdmaker/newvmi_gw_image_build](https://github.com/brdmaker/newvmi_gw_image_build),
`deps/`:

- `deps/update_deps.sh` fetches (on a machine with Docker), commits here, pushes, and pins
  the commit in that repository's `deps.lock`;
- `deps/assemble.sh OUT_DIR` checks out the commit in `deps.lock`, joins and verifies.

This branch has no history in common with the RAK PiOS sources (`arm64`). It is public:
only public artifacts belong here.
