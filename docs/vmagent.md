# Flint 2 APK feed

Select **Settings → Pages → GitHub Actions**. Generate the signing key once outside the checkout. Back it up securely. Run in a new directory:

```sh
umask 077
openssl genrsa -out private.pem 3072
openssl pkey -in private.pem -pubout -out public.pem
gh secret set APK_SIGNING_KEY -R m4ex/flint2 < private.pem
gh variable set APK_KEY_SHA256 -R m4ex/flint2 --body "$(shasum -a 256 public.pem | awk '{print $1}')"
```

Run **Build APK repository** with publishing off (temporary key), then publish from the default branch. Run **Build firmware** without publishing first. Check both manifests and `sha256sum -c SHA256SUMS` before release.

For upstream updates change `PKG_VERSION`, `PKG_HASH` in `packages/vmagent/Makefile` and the `vmagent-prod` checksum in `build-apk.sh` using the matching official `vmutils-linux-arm64-vVERSION_checksums.txt`. Reset `PKG_RELEASE` to 1. For packaging changes increment `PKG_RELEASE`. Publish the feed independently of firmware.

## Existing OpenWrt 25.12 router (aarch64_cortex-a53)

See [nlbwmon](nlbwmon.md) for per-device traffic on the `openwrt` job.

The `full` image already includes the feed and packages. Otherwise copy the trusted `public.pem` from your workstation to `/etc/apk/keys/flint2.pem` on the router. With the Lua exporter installed:

```sh
echo https://m4ex.github.io/flint2/openwrt-25.12/aarch64_cortex-a53/flint2/packages.adb > /etc/apk/repositories.d/flint2.list
apk update
apk add vmagent mihomo-exporter
```

Restrict the write endpoint to the router on the VPS. Replace the placeholder with its VPN address. No credentials are used. Disk buffering is disabled; outages can cause gaps.

```sh
uci set vmagent.main.remote_write_url='http://<VPN-IP>:8428/api/v1/write'
uci set vmagent.main.enabled=1
uci commit vmagent
/etc/init.d/vmagent enable
/etc/init.d/vmagent restart
wget -qO- http://127.0.0.1:8429/targets
sysupgrade -l | grep vmagent
```

Edit `/etc/vmagent/scrape.yaml` for intervals and targets. Restart after edits. To update, run `apk update` then `apk add --upgrade vmagent`. Check `/etc/config/vmagent` and the scrape file after upgrades. Keep settings during sysupgrade; `base` requires reinstalling monitoring packages.

## Mihomo Exporter

The exporter starts by default, reads `nikki.mixin.api_secret` at startup and connects to `127.0.0.1:9090`. Check that both streams report `1`:

```sh
/etc/init.d/mihomo-exporter restart
curl -fsS http://127.0.0.1:9091/metrics | grep '^mihomo_exporter_stream_connected'
```

vmagent forwards total and per-proxy bytes (including `DIRECT`), active connections and stream status every 30 seconds. Per-proxy counters can miss short connections. If an upgrade preserved an older scrape file, merge the `mihomo` job from [scrape.yaml](../packages/vmagent/files/scrape.yaml) and restart vmagent.

For exporter updates, pin the upstream Linux ARM64 archive version and SHA256 in `packages/mihomo-exporter/Makefile` and the extracted binary SHA256 in `build-apk.sh`.
