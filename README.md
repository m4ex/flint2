# OpenWrt for Flint 2

Custom OpenWrt firmware for GL.iNet Flint 2 (GL-MT6000) with LuCI, Nikki and Mihomo.

## Download

Get the latest sysupgrade image from [Releases](https://github.com/m4ex/flint2/releases).

## Build

Run [Build firmware](https://github.com/m4ex/flint2/actions/workflows/build.yml). Leave the version blank for the default branch (`25.12`), enter a branch or exact release, or use `latest` for the newest stable release across branches. Uncheck **Publish release** to test a new branch.

Local builds require Linux x86-64, unprivileged user namespaces and the dependencies listed in the workflow:

```sh
./build.sh
./build.sh 25.12.7
./build.sh latest
```

Edit `packages.txt` to customize the package list. Local builds are saved to `build/`.
