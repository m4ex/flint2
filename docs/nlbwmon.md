# Per-device traffic

Included in `full`. On an existing router with the [signed feed](vmagent.md) configured, install or upgrade and reload the collector list:

```sh
apk update
apk add --upgrade prometheus-node-exporter-lua-nlbwmon
/etc/init.d/prometheus-node-exporter-lua restart
wget -qO- 'http://127.0.0.1:9100/metrics?collect=nlbwmon'
```

Expect `node_scrape_collector_success{collector="nlbwmon"} 1`. After 30 seconds check `nlbwmon_device_info{job="openwrt"}` in VictoriaMetrics. No vmagent changes are needed.

Each scrape sums `nlbw -c csv` across IPs, ports and protocols for each lowercase MAC and IP family (`4` or `6`):

- `nlbwmon_receive_bytes_total{mac,family}` — received bytes.
- `nlbwmon_transmit_bytes_total{mac,family}` — sent bytes.
- `nlbwmon_connections_total{mac,family}` — cumulative connections.
- `nlbwmon_device_info{mac,hostname}` — gauge `1` per MAC. Static DHCP names via ubus take precedence over `/tmp/dhcp.leases`, then the MAC. Empty names and `*` are ignored.

DHCP only supplies names. IP reuse, MAC translation or stale neighbor entries can make DHCP and nlbwmon disagree. Compare `nlbw -c csv`, `ip neigh` and DHCP leases. Current IP ownership cannot reliably split historical traffic under a shared MAC.

Counters can reset monthly or on reboot. Use `rate()` or `increase()` before summing families. Missing devices disappear; losing part of an aggregate can look like a reset and inflate estimates. Invalid output, a failed command or a four-second timeout yields collector success `0` and no device samples. The next scrape starts fresh.

Run `lua5.1 tests/nlbwmon.lua` from the checkout. Publish the APK feed before building `full`.
