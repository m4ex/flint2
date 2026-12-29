# Flint 2 maintenance

Build OpenWrt sysupgrade images for GL.iNet GL-MT6000 only. Keep repository text in English and `README.md` focused on downloading and building.

- Keep version selection, build logic and image validation in `build.sh`. Use `.github/workflows/build.yml` for firmware CI, `apk.yml` for package CI and `release.yml` for tag-based publication.
- Edit `packages.txt` for package changes. List intentional additions and exclusions (`-name`); let ImageBuilder resolve dependencies.
- Keep `build/`, router settings, subscriptions and credentials out of Git. Do not automate flashing.

## CI and releases

- Pushes to any branch in this repository trigger independent builds by path. Opening a PR or pushing a tag does not trigger a build. Only successful `master` builds qualify for release. APK inputs include `packages/`, `build-apk.sh`, tests and the Blackbox scrape example. Firmware inputs include `packages*.txt` and `build.sh`. Each build watches its own workflow; `openwrt.sh` triggers both. Keep the APK freshness check in `.github/scripts/release-artifact.sh` aligned with `apk.yml`.
- Both workflows support manual builds. No scheduled version checks or firmware rebuilds after publishing a feed. Prefer lightweight local checks and full validation in Actions.
- Publish only on explicit approval. Push one new tag on the reviewed `master` commit. `apk-YYYY.MM.DD.N` publishes the signed Pages feed (daily counter starting at 1); `fw-MAJOR.MINOR.PATCH-N` publishes both images to GitHub Releases (revision starting at 1 per OpenWrt release). Never move a release tag.
- `release.yml` promotes the newest matching successful build by run number for that exact SHA and, for firmware, version. Artifacts expire after 30 days. If missing, run the corresponding build on `master`, review it and tag the built commit. Do not tag an unrelated docs-only commit. APK inputs must still match `master`. Wait for Pages deployment before tagging another feed.
- Keep the signing key out of CI builds. Protect `master` and both tag patterns with GitHub rulesets; allow `apk-*` tags in the `github-pages` deployment environment. See [feed setup](docs/vmagent.md).

## Updating OpenWrt

1. For a one-off build, pass a branch, exact release or `latest` to the workflow. Patch updates within the default branch need no edits. `latest` can cross branches.
2. Before switching branches, confirm the official `mediatek/filogic` ImageBuilder supports `glinet_gl-mt6000` and the matching Nikki feed serves `aarch64_cortex-a53`. Never mix branches or bypass signature checks. Verify any key rotation against upstream before changing pins.
3. Ensure the matching APK feed is published before testing `full`. Run **Build firmware** with the candidate version. Check the resolved release and device in `*-metadata.json`, compare `*.manifest` with the previous build and run `sha256sum -c SHA256SUMS` in the extracted artifact directory.
4. Changing `OPENWRT_BRANCH` in `openwrt.sh` triggers both builds independently. If the new feed is missing, publish it first and rerun firmware CI with the version blank.

After script changes, run `bash -n build.sh` and `./build.sh --self-test`. The self-test covers version selection only. Report full Linux builds and device tests separately.
