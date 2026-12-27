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

### Mihomo log metrics

After publishing the feed, upgrade both packages. Replace the example hosts with all known server names and addresses (no ports or brackets). The list is local to the router.

```sh
apk update
apk add --upgrade mihomo-exporter vmagent
uci set mihomo_exporter.main.collect_logs='1'
uci -q delete mihomo_exporter.main.vps_host || true
uci add_list mihomo_exporter.main.vps_host='vpn.example.org'
uci add_list mihomo_exporter.main.vps_host='192.0.2.2'
uci add_list mihomo_exporter.main.vps_host='2001:db8::1'
uci commit mihomo_exporter
/etc/init.d/mihomo-exporter restart
grep 'dial_errors_total' /etc/vmagent/scrape.yaml
```

If the last command prints nothing, merge the `mihomo` keep regex from [packages/vmagent/files/scrape.yaml](../packages/vmagent/files/scrape.yaml) into the active file, preserving local jobs. Then run:

```sh
/etc/init.d/vmagent restart
curl -fsS http://127.0.0.1:9091/metrics | grep -E '^mihomo_(exporter_stream_connected|log_|dial_errors_total.* [1-9])'
```

Expect `mihomo_log_stream_up 1` locally and in VictoriaMetrics after the next scrape. The init script defaults `collect_logs` to `1` even for older configs. Set it to `0`, commit and restart the exporter to disable the subscription and omit all five families.

The exporter uses the existing API credentials for `/logs?level=warning`. It keeps only aggregates (77 series maximum). `mihomo_log_messages_total{level}` counts warnings and errors. `mihomo_log_stream_last_message_timestamp_seconds` is local receipt time (zero initially); silence is normal. `mihomo_log_stream_reconnects_total` counts successful reconnects. Retries back off from 1 to 30 seconds. Message and dial counters appear after the first handshake and survive disconnects, but reset on exporter restart. Disconnects, upstream drops and malformed or oversized frames (>64 KiB) can leave gaps; check `up` and stream status alongside rates.

`mihomo_dial_errors_total` counts each recognized TCP/UDP dial message once. Only exact `DIRECT` and `PROXY` groups get named routes. A direct dial is `other` even when the destination is a VPS address. For other routes, `vps` requires an explicit matching adapter endpoint. Include both the server name and its IPs: ambiguous or unconfigured endpoints yield `unknown`. Cancellation may be intentional. Active connections are not an attempt count.

```promql
# VPS errors per minute, by reason
60 * sum by (reason) (rate(mihomo_dial_errors_total{job="mihomo",target="vps"}[5m]))

# Estimated count over the Grafana range; use e.g. [1h] outside Grafana
sum by (reason, route, target) (increase(mihomo_dial_errors_total{job="mihomo"}[$__range]))
```

For [exporter releases](https://github.com/m4ex/mihomo-exporter/releases), pin the version and Linux ARM64 archive SHA256 from `checksums.txt` in `packages/mihomo-exporter/Makefile`. Reset `PKG_RELEASE` to 1 and update the extracted binary SHA256 in `build-apk.sh`. Run **Build APK repository** without publishing first.
