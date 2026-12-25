# Flint 2 maintenance

Build OpenWrt sysupgrade images for GL.iNet GL-MT6000 only. Keep repository text in English and `README.md` focused on downloading and building.

- Keep version selection, build logic and image validation in `build.sh`. Use `.github/workflows/build.yml` for runner setup, artifacts and releases.
- Edit `packages.txt` for package changes. List intentional additions and exclusions (`-name`); let ImageBuilder resolve dependencies.
- Keep `build/`, router settings, subscriptions and credentials out of Git. Do not automate flashing.

## Updating OpenWrt

1. For a one-off build, pass a branch, exact release or `latest` to the workflow. Patch updates within the default branch need no edits. `latest` can cross branches.
2. Before switching branches, confirm the official `mediatek/filogic` ImageBuilder supports `glinet_gl-mt6000` and the matching Nikki feed serves `aarch64_cortex-a53`. Never mix branches or bypass signature checks. Verify any key rotation against upstream before changing pins.
3. Run **Build firmware** with the candidate version and **Publish release** unchecked (enabled by default). Check the resolved release and device in `metadata.json`, compare `*.manifest` with the previous build and run `sha256sum -c SHA256SUMS` in the extracted artifact directory.
4. Change `OPENWRT_BRANCH` in `openwrt.sh` for both builds. Publish the matching APK repository before testing `full`. Leave the firmware workflow version blank to test the new default with publishing disabled.

After script changes, run `bash -n build.sh` and `./build.sh --self-test`. The self-test covers version selection only. Report full Linux builds and device tests separately.
