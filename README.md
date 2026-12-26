# OpenWrt for Flint 2

Custom OpenWrt firmware for GL.iNet Flint 2 (GL-MT6000) with LuCI, Nikki and Mihomo.

## Download

Get the latest sysupgrade image from [Releases](https://github.com/m4ex/flint2/releases). The `base` image uses `packages.txt`. The `full` image adds `packages-full.txt` (vmagent, Mihomo Exporter, Node Exporter and collectors).

## Build

Run [Build firmware](https://github.com/m4ex/flint2/actions/workflows/build.yml). By default, firmware and APK builds each select the newest stable patch of `OPENWRT_BRANCH` in `openwrt.sh`. For a one-off firmware build, enter a branch, an exact release or `latest` for the newest stable release across branches. Uncheck **Publish release** to test a new branch.

Local builds require Linux x86-64, unprivileged user namespaces and the dependencies listed in the workflow:

```sh
./build.sh
./build.sh 25.12.7
./build.sh latest
```

Local builds default to `base` and are saved to `build/`. For `full`, export `APK_KEY_SHA256` and run `VARIANT=full ./build.sh 25.12.7`. Actions builds both images for the same release. Publish the [signed APK feed](docs/vmagent.md) first; `full` requires a matching feed (currently 25.12).
