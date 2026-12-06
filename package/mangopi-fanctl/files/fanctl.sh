#!/bin/sh
# Temperature driven PWM fan control for MangoPi M28C (RK3528).
#
# Hardware: the fan header is a 1.25 mm 3-pin connector, PIN1 5V, PIN2 GND,
# PIN3 PWM, wired to pwm3 (pwmchip2 channel 0, GPIO4_A6). The board DTS enables
# &pwm3 but nothing claims it, so userspace owns it.
#
# Why not the kernel pwm-fan driver: the RK3528 thermal zone only has trips at
# 95/110/120 C (CPU throttling), far above where a fan should start, and adding
# a fan curve in DT would mean carrying a board patch. A UCI configurable
# userspace curve is easier to tune on a 44 C idle / 70 C loaded CPE.

. /lib/functions.sh

CONFIG=fanctl
STATE_DIR=/var/run/fanctl

log() { logger -t fanctl "$*"; }

load_cfg()
{
    config_load "$CONFIG"
    config_get_bool enabled main enabled 1
    config_get pwm_chip main pwm_chip "pwmchip2"
    config_get pwm_channel main pwm_channel "0"
    config_get period main period "40000"
    config_get polarity main polarity "normal"
    config_get temp_file main temp_file "/sys/class/thermal/thermal_zone0/temp"
    config_get temp_low main temp_low "45"
    config_get temp_high main temp_high "70"
    config_get duty_min main duty_min "40"
    config_get duty_max main duty_max "100"
    config_get kick_duty main kick_duty "100"
    config_get kick_time main kick_time "2"
    config_get interval main interval "5"
}

pwm_path() { echo "/sys/class/pwm/${pwm_chip}/pwm${pwm_channel}"; }

pwm_init()
{
    local base="/sys/class/pwm/${pwm_chip}"
    local p; p=$(pwm_path)
    [ -d "$base" ] || { log "no pwm chip $base"; return 1; }
    if [ ! -d "$p" ]; then
        echo "$pwm_channel" > "$base/export" 2>/dev/null || true
        sleep 1
    fi
    [ -d "$p" ] || { log "export failed for $p"; return 1; }
    echo "$period" > "$p/period" 2>/dev/null
    # polarity must be set while the channel is disabled
    echo 0 > "$p/enable" 2>/dev/null
    echo "$polarity" > "$p/polarity" 2>/dev/null
    echo 1 > "$p/enable" 2>/dev/null
}

# duty in percent
pwm_set()
{
    local pct="$1" p duty
    p=$(pwm_path)
    [ "$pct" -lt 0 ] && pct=0
    [ "$pct" -gt 100 ] && pct=100
    duty=$(( period * pct / 100 ))
    echo "$duty" > "$p/duty_cycle" 2>/dev/null
}

read_temp()
{
    local raw
    raw=$(cat "$temp_file" 2>/dev/null) || return 1
    case "$raw" in ''|*[!0-9-]*) return 1;; esac
    # millidegrees -> degrees, rounded
    echo $(( (raw + 500) / 1000 ))
}

target_duty()
{
    local t="$1"
    if [ "$t" -le "$temp_low" ]; then
        echo "$duty_min"
    elif [ "$t" -ge "$temp_high" ]; then
        echo "$duty_max"
    else
        echo $(( duty_min + (duty_max - duty_min) * (t - temp_low) / (temp_high - temp_low) ))
    fi
}

main()
{
    load_cfg
    if [ "$enabled" != "1" ]; then
        log "disabled"
        return 0
    fi
    mkdir -p "$STATE_DIR"
    pwm_init || exit 1

    # Fans often stall below ~30-40% duty after being stopped, so start at full
    # speed and only then drop to the curve.
    pwm_set "$kick_duty"
    sleep "$kick_time"

    last=-1
    while :; do
        if t=$(read_temp); then
            d=$(target_duty "$t")
        else
            t="?"
            d="$duty_max"     # fail safe: spin up if the sensor is unreadable
        fi
        if [ "$d" != "$last" ]; then
            pwm_set "$d"
            log "temp=${t}C duty=${d}%"
            last="$d"
        fi
        echo "$t $d" > "$STATE_DIR/state"
        sleep "$interval"
    done
}

main "$@"
