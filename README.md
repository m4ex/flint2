# OpenWrt for Flint 2

Custom OpenWrt firmware for GL.iNet Flint 2 (GL-MT6000) with LuCI, Nikki and Mihomo.

## Download

Get the latest sysupgrade image from [Releases](https://github.com/m4ex/flint2/releases). The `base` image uses `packages.txt`. The `full` image adds `packages-full.txt` (vmagent, Mihomo Exporter, Node Exporter and collectors).

`full` also includes `snmp-utils-ssl` and SNMP Exporter (disabled, `127.0.0.1:9116`). Set SNMPv3 credentials in `/etc/prometheus-snmp-exporter/auth.yml` (`root:snmpexp`, `0640`) and enable `prometheus_snmp_exporter.main.enabled` in UCI. Modules live alongside credentials in `snmp.yml`. Uncomment the [vmagent jobs](packages/vmagent/files/scrape.yaml) in `/etc/vmagent/scrape.yaml` for Synology system and storage (60s each) or SMART (1h). Upgrades preserve local edits; merge new examples manually.

`full` includes [Blackbox Exporter](docs/blackbox-exporter.md) (disabled, `127.0.0.1:9115`). Publish the updated APK feed before building `full`.

## Build

Pushes to any branch in this repository build firmware and APKs independently when their inputs change. Only successful `master` builds qualify for publication. Run [Build firmware](https://github.com/m4ex/flint2/actions/workflows/build.yml) manually for a new OpenWrt patch. By default, both builds select the newest stable patch of `OPENWRT_BRANCH` in `openwrt.sh`. For a one-off firmware build, enter a branch, an exact release or `latest` for the newest stable release across branches.

Actions keeps build artifacts for 30 days. Only [release tags](AGENTS.md#ci-and-releases) publish reviewed builds: `fw-25.12.7-1` for firmware or `apk-2026.12.30.1` for the package feed. Publishing packages does not trigger a firmware build.

Local builds require Linux x86-64, unprivileged user namespaces and the dependencies listed in the workflow:

```sh
./build.sh
./build.sh 25.12.7
./build.sh latest
```

Local builds default to `base` and are saved to `build/`. For `full`, export `APK_KEY_SHA256` and run `VARIANT=full ./build.sh 25.12.7`. Actions builds both images for the same release. Publish the [signed APK feed](docs/vmagent.md) first; `full` requires a matching feed (currently 25.12).
