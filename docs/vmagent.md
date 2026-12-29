# Flint 2 APK feed

Select **Settings → Pages → GitHub Actions**. Generate the signing key once outside the checkout. Back it up securely. Run in a new directory:

```sh
umask 077
openssl genrsa -out private.pem 3072
openssl pkey -in private.pem -pubout -out public.pem
gh secret set APK_SIGNING_KEY -R m4ex/flint2 < private.pem
gh variable set APK_KEY_SHA256 -R m4ex/flint2 --body "$(shasum -a 256 public.pem | awk '{print $1}')"
```

Allow `apk-*` tags in the `github-pages` environment deployment rules. Restrict creation, updates and deletion of release tags to trusted maintainers. **Build APK repository** validates copies with a temporary key and keeps the unsigned APKs for 30 days. After reviewing a successful `master` build, push a new `apk-YYYY.MM.DD.N` tag on that commit. [Publish tagged build](../.github/workflows/release.yml) verifies the archive, obtains signing tools from the signed SDK and publishes the signed feed to Pages. See [CI and releases](../AGENTS.md#ci-and-releases).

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

vmagent scrapes all exporter metrics every 30 seconds. Labels include client IPs and group and proxy names. Keep the listener on loopback and restrict access to remote storage. Temporary IPv6 addresses can create multiple series per device. Per-proxy counters can miss short connections.

### Upgrading to mihomo-exporter 0.3.0 and vmagent 1.112.0-r6

Run `apk update` and `apk add --upgrade mihomo-exporter vmagent`. If APK preserved a customized `/etc/vmagent/scrape.yaml`, remove the old `metric_relabel_configs` **keep** filter from the `mihomo` job only. Compare with [scrape.yaml](../packages/vmagent/files/scrape.yaml); preserve local jobs, targets and intervals. Keep existing `vps_host` entries in `/etc/config/mihomo_exporter`.

The `main` section uses these defaults even when an older config lacks the options:

```uci
option collect_proxies '1'
option proxy_poll_interval '15s'
option enable_clients '1'
option enable_client_proxy '1'
```

`collect_proxies` reads `/proxies` and existing health checks without initiating tests. `enable_clients` controls per-IP traffic; disabling it also disables client/proxy pairs. Set only `enable_client_proxy` to `0` to keep per-IP totals without the pairs.

After editing, restart the exporter and reload the scrape configuration. Check after one poll and one scrape:

```sh
/etc/init.d/mihomo-exporter restart
curl -fsS -X POST http://127.0.0.1:8429/-/reload
curl -fsS http://127.0.0.1:9091/metrics | grep -E '^mihomo_proxy_(collector_up|group_selected|group_member_alive)'
```

Expect `mihomo_proxy_collector_up 1` locally and in VictoriaMetrics. Query `mihomo_proxy_group_selected{job="mihomo"} == 1` for the member selected for new connections. Check `mihomo_proxy_group_member_alive` separately: fallback can select its first member even if all checks failed. Short switches between scrapes may be missed.

### Mihomo log metrics

For initial setup, replace the example hosts with all known server names and addresses (no ports or brackets). The list is local to the router.

```sh
uci set mihomo_exporter.main.collect_logs='1'
uci -q delete mihomo_exporter.main.vps_host || true
uci add_list mihomo_exporter.main.vps_host='vpn.example.org'
uci add_list mihomo_exporter.main.vps_host='192.0.2.2'
uci add_list mihomo_exporter.main.vps_host='2001:db8::1'
uci commit mihomo_exporter
/etc/init.d/mihomo-exporter restart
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

For [exporter releases](https://github.com/m4ex/mihomo-exporter/releases), pin the version and Linux ARM64 archive SHA256 from `checksums.txt` in `packages/mihomo-exporter/Makefile`. Reset `PKG_RELEASE` to 1 and update the extracted binary SHA256 in `build-apk.sh`. Review **Build APK repository** before tagging.
