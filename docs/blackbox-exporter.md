# Blackbox Exporter on Flint 2

`full` includes the disabled service. On older images configure the [signed Flint 2 feed](vmagent.md) first, then run `apk update` and `apk add prometheus-blackbox-exporter`. Keep the listener private: clients can select arbitrary probe targets.

```sh
uci set prometheus_blackbox_exporter.main.enabled='1'
uci commit prometheus_blackbox_exporter
svc=/etc/init.d/prometheus-blackbox-exporter
$svc enable
$svc start
$svc status
logread -e prometheus-blackbox-exporter
wget -qO- http://127.0.0.1:9115/metrics
id blackboxexp
cat /proc/sys/net/ipv4/ping_group_range
```

`enable`/`disable` control boot; `start`/`stop` control the current process. Set `enabled=0` as well to keep it off across upgrades. Restart after changing `listen_address`, `log_level` or `config_file` in `/etc/config/prometheus_blackbox_exporter`. procd respawns the unprivileged process after crashes.

For ICMP, opt in to unprivileged ping sockets (off by default):

```sh
uci set prometheus_blackbox_exporter.main.allow_icmp='1'
uci commit prometheus_blackbox_exporter
/etc/init.d/prometheus-blackbox-exporter restart
```

At startup, only if `net.ipv4.ping_group_range` is `1 0`, the service sets both endpoints to the current primary GID of `blackboxexp`. Other ranges are preserved and must already include that GID for ICMP to work. Stopping the service or clearing the option does not revert the runtime sysctl; it lasts until reboot or manual adjustment.

Edit [blackbox.yml](../packages/prometheus-blackbox-exporter/files/blackbox.yml) on the router. Ensure replacements remain readable by the service (`root:blackboxexp`, `0640`). Validate before reloading via SIGHUP; check logs for errors, as a failed reload retains the previous configuration.

```sh
cfg=/etc/prometheus-blackbox-exporter/blackbox.yml
prometheus-blackbox-exporter --config.file="$cfg" --config.check && /etc/init.d/prometheus-blackbox-exporter reload
sysupgrade -l | grep prometheus.blackbox.exporter
```

Both default files are APK conffiles and listed in `keep.d`. Keep settings during sysupgrade. Add custom paths to `/etc/sysupgrade.conf` and set their permissions manually. After `apk update` and `apk add --upgrade prometheus-blackbox-exporter`, merge any `.apk-new` changes and recheck both files.

## Probe from the router

`example.com`, `192.0.2.1` and `2001:db8::1` are placeholders. Replace them only on the router, including the DNS answer patterns in `blackbox.yml` and the targets and hostname labels in vmagent. Public DNS will not return these documentation addresses.

```sh
p=http://127.0.0.1:9115/probe
wget -qO- "$p?module=icmp_v4&target=127.0.0.1"
wget -qO- "$p?module=icmp_v6&target=::1"
wget -qO- "$p?module=tcp_v6&target=%5B2001:db8::1%5D:443"
wget -qO- "$p?module=https_v6&target=https://example.com/"
wget -qO- "$p?module=https_v4&target=https://192.0.2.1/&hostname=example.com"
wget -qO- "$p?module=dns_udp_v4_aaaa&target=1.1.1.1:53"
wget -qO- "$p?module=dns_tcp_v6_a&target=%5B2001:4860:4860::8888%5D:53"
wget -qO- "$p?module=dns_home&target=127.0.0.1:53"
wget -qO- "$p?module=https_proxy&target=https://example.com/"
```

Look for `probe_success 1`. Append `&debug=true` for a local trace. Keep logs and URLs free of secrets.

* `icmp_v4/v6`, `tcp_v4/v6` and `https_v4/v6` select one family without fallback. TCP checks connection only. HTTPS expects a trusted certificate and 2xx without redirects; choose a small working path. On a fixed IP, `hostname` sets Host and TLS SNI. For a dedicated module use `http.headers.Host` and `http.tls_config.server_name` together.
* `dns_{udp,tcp}_{v4,v6}_{a,aaaa}` selects transport, resolver family and record type independently. `target` is the resolver; `query_name` lives in YAML. The VPS checks require NOERROR and at least one matching address. Change the name and expected expressions together if records change. Replace `router.home.arpa` with an existing local A record in `dns_home`.
* `https_proxy` uses an example HTTP CONNECT endpoint (`127.0.0.1:7890`). Set the actual HTTP/mixed port. The proxy resolves the destination and chooses its family. A proxy may select a direct route.
* [Upstream](https://github.com/prometheus/blackbox_exporter/blob/v0.30.0/CONFIGURATION.md) supports `source_ip_address` under `icmp`, `tcp` and `dns`, not `http`. Use an assigned local address of the matching family. Binding it does not select a routing table. Nikki/TUN can intercept even fixed IPs; DNS Hijack can redirect explicit resolvers, including TCP. A matching answer does not prove which resolver replied. Fake-IP may explain an unexpected address. `mode` describes the request, not a verified WAN/VPN path.

## vmagent

Copy only the desired job entries from [blackbox-vmagent.yaml](blackbox-vmagent.yaml) under the existing `scrape_configs` in `/etc/vmagent/scrape.yaml`, then restart vmagent. Start at 60s; use 30s for priority checks. The 10s scrape timeout exceeds module limits (3–8s). Only `/probe` triggers a check; `/metrics` reports exporter health. `up=0` means scrape failure; `up=1` with `probe_success=0` means probe failure.

| Probe metrics | Meaning |
|---|---|
| `probe_success`, `probe_duration_seconds` | Overall result and elapsed time, including TCP connect checks |
| `probe_ip_protocol`, `probe_dns_lookup_time_seconds` | Selected IP family and target resolution time |
| `probe_icmp_duration_seconds`, `probe_icmp_reply_hop_limit` | ICMP phase times and reply TTL/hop limit |
| `probe_dns_query_succeeded`, `probe_dns_duration_seconds` | Query execution and phases; check `probe_success` for answer validation |
| `probe_dns_answer_rrs`, `probe_dns_authority_rrs`, `probe_dns_additional_rrs` | DNS section counts |
| `probe_http_status_code`, `probe_http_duration_seconds`, `probe_http_redirects` | HTTP result, phase times and redirects |
| `probe_http_ssl`, `probe_ssl_earliest_cert_expiry` | TLS use and earliest certificate expiry (Unix seconds) |

Inspect `# HELP` in each probe response for the full list. The example keeps selected series only. For lower storage use just `probe_(success|duration_seconds)`; add DNS phases or TLS details when diagnosing issues. Avoid certificate metadata labels and per-request URLs.
