#!/usr/bin/env bash
set -euo pipefail
(
  source "$(dirname "$0")/../packages/prometheus-blackbox-exporter/files/prometheus-blackbox-exporter.init"
  id() { echo 1234; }
  sysctl() { write="$*"; }
  write=''
  configure_icmp <<< '100 200'
  [[ -z $write ]]
  configure_icmp <<< $'1\t0'
  [[ $write == '-w net.ipv4.ping_group_range=1234 1234' ]]
)
config=$1
shift
"$@" --config.file="$config" --config.check

dnsmasq --no-daemon --conf-file=/dev/null --no-resolv --no-hosts --bind-interfaces \
  --listen-address=127.0.0.1 --listen-address=::1 --port=19553 \
  --host-record=example.com,192.0.2.1,2001:db8::1 \
  --host-record=router.home.arpa,192.0.2.1 &
dns=$!
addr=127.0.0.1:19115
"$@" --config.file="$config" --web.listen-address="$addr" --log.prober=warn --history.limit=5 &
pid=$!
trap 'kill "$pid" "$dns" 2>/dev/null || true' EXIT
curl -fsS --noproxy '*' --retry 5 --retry-connrefused --retry-delay 1 --max-time 10 "http://$addr/metrics" >/dev/null
kill -0 "$pid"
kill -0 "$dns"

probe() {
  echo "$1 $2"
  curl -fsSG --noproxy '*' --max-time 12 "http://$addr/probe" --data-urlencode "module=$1" --data-urlencode "target=$2" |
    grep -x "probe_success ${3:-1}"
}
probe tcp_v4 "$addr"
probe tcp_v6 '[::1]:19553'
probe https_v4 "http://$addr/metrics" 0
probe dns_home 127.0.0.1:19553
for transport in udp tcp; do
  for record in a aaaa; do
    probe "dns_${transport}_v4_$record" 127.0.0.1:19553
    probe "dns_${transport}_v6_$record" '[::1]:19553'
  done
done
