#!/bin/sh
# WAN regression baseline for a USB/PCIe cellular modem.
# Records the numbers that the field fixes in docs/field-notes are judged by:
# idle RTT, RTT under load (bufferbloat), single-stream and aggregate
# throughput, plus modem-local hop latency.
#
# Usage: wan_bench.sh [interface] [ping target]
#   interface defaults to usb0, target to 223.5.5.5
#
# Notes:
# - Run it with SQM at its production setting and again with
#   "uci set sqm.@queue[0].enabled=0; uci commit sqm; /etc/init.d/sqm restart"
#   to see what the shaper is buying.
# - Public mirrors rate-limit by IP. If "throughput" comes out far below the
#   shaper rate, the measurement is invalid: repeat with fresher sources.

IFACE="${1:-usb0}"
TARGET="${2:-223.5.5.5}"
GW=$(ip route | awk -v i="$IFACE" '/^default/ && $0 ~ i {print $3; exit}')
ISO=ubuntu-releases/24.04/ubuntu-24.04.5-live-server-amd64.iso
SOURCES="mirrors.ustc.edu.cn mirror.nju.edu.cn mirrors.bfsu.edu.cn mirrors.huaweicloud.com mirrors.aliyun.com"

rx() { cat "/sys/class/net/$IFACE/statistics/rx_bytes" 2>/dev/null || echo 0; }
summ() { grep -E 'min/avg/max' | sed 's/^.*= //'; }

echo "=== wan_bench $(date '+%F %T') iface=$IFACE ==="
echo "driver: $(basename "$(readlink -f "/sys/class/net/$IFACE/device/driver" 2>/dev/null)")  mtu: $(cat /sys/class/net/$IFACE/mtu 2>/dev/null)  sqm: $(uci -q get sqm.@queue[0].enabled)/$(uci -q get sqm.@queue[0].download)"

if [ -n "$GW" ]; then
    printf 'local hop : %s\n' "$(ping -c 20 -W 2 "$GW" 2>/dev/null | summ)"
fi
printf 'idle rtt  : %s\n' "$(ping -c 15 -W 2 "$TARGET" 2>/dev/null | summ)"

# single stream
a=$(rx); t0=$(date +%s)
curl -L -o /dev/null -sS --max-time 18 "https://mirrors.ustc.edu.cn/$ISO" >/dev/null 2>&1
t1=$(date +%s); b=$(rx)
echo "single    : $(( (b-a)*8/(t1-t0)/1000000 )) Mbps"

# aggregate + latency under load
c=$(rx); t2=$(date +%s)
for h in $SOURCES; do
    curl -L -o /dev/null -sS --max-time 40 "https://$h/$ISO" >/dev/null 2>&1 &
done
sleep 4
printf 'load rtt  : %s\n' "$(ping -c 20 -W 2 "$TARGET" 2>/dev/null | summ)"
sleep 10
d=$(rx); t3=$(date +%s)
kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
echo "aggregate : $(( (d-c)*8/(t3-t2)/1000000 )) Mbps"
echo "drops     : $(tc -s qdisc show dev "$IFACE" 2>/dev/null | grep -o 'dropped [0-9]*' | head -1)"
echo "rx errors : $(cat /sys/class/net/$IFACE/statistics/rx_errors 2>/dev/null)"
echo "=== end ==="
