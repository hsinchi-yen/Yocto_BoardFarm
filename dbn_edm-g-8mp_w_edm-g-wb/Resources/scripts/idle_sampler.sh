#!/bin/bash
# Sample the board at rest.  Pushed to the DUT and run by TS12 Idle Behaviour Test.
#
# It runs on the DUT, detached, because the alternative - the harness polling
# over the serial console - would perturb the very thing being measured: every
# command is CPU time, a wakeup and console I/O.  The console stays silent for
# the whole window and the numbers are read back afterwards.
#
# Only raw counters are written.  Every subtraction, rate and slope is done on
# the host, so a parsing mistake can be fixed without repeating a run that costs
# minutes of wall clock.  Output goes to tmpfs so that sampling does not itself
# write to the eMMC, which is one of the things being measured.
#
# Usage: idle_sampler.sh <samples> <period_seconds>
N=${1:-36}
P=${2:-5}
O=/tmp/idle.csv
D=/tmp/idle_dmesg

EMMC=$(lsblk -dno NAME 2>/dev/null | grep -m1 mmcblk || echo mmcblk2)
echo "$EMMC" > /tmp/idle_emmc

cp /proc/interrupts /tmp/idle_irq_t0 2>/dev/null
dmesg --level=emerg,alert,crit,err,warn > ${D}_t0 2>/dev/null
# Named slab caches, so a leak can be attributed rather than merely detected.
awk 'NR>2{print $1, $3*$4}' /proc/slabinfo > /tmp/idle_slab_t0 2>/dev/null
: > "$O"

while [ "$N" -gt 0 ]; do
    T=$(cut -d' ' -f1 /proc/uptime)
    CPU=$(head -1 /proc/stat | tr -s ' ' | cut -d' ' -f2-9 | tr ' ' ':')
    # Fixed order from /proc/meminfo: MemAvailable Slab SUnreclaim KernelStack
    # PageTables Committed_AS VmallocUsed.  SUnreclaim is the sharpest leak
    # signal of these - reclaimable slab is just cache.
    MEM=$(awk '/^MemAvailable:|^Slab:|^SUnreclaim:|^KernelStack:|^PageTables:|^Committed_AS:|^VmallocUsed:/{printf "%s:", $2}' /proc/meminfo)
    TMP=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)
    IRQ=$(awk '/^intr/{print $2}' /proc/stat)
    CTX=$(awk '/^ctxt/{print $2}' /proc/stat)
    FRQ=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo 0)
    WR=$(awk -v d="$EMMC" '$3==d{print $10}' /proc/diskstats)
    RX=$(cat /sys/class/net/eth0/statistics/rx_packets 2>/dev/null || echo 0)
    # Process and descriptor counts catch the leaks that are not memory at all:
    # a fork loop, or a daemon that never closes what it opens.
    PRC=$(cut -d' ' -f4 /proc/loadavg | cut -d/ -f2)
    FDS=$(awk '{print $1}' /proc/sys/fs/file-nr)
    echo "$T,$CPU,$MEM,$TMP,$IRQ,$CTX,$FRQ,${WR:-0},$RX,${PRC:-0},${FDS:-0}" >> "$O"
    N=$((N - 1))
    sleep "$P"
done

cp /proc/interrupts /tmp/idle_irq_t1 2>/dev/null
dmesg --level=emerg,alert,crit,err,warn > ${D}_t1 2>/dev/null
awk 'NR>2{print $1, $3*$4}' /proc/slabinfo > /tmp/idle_slab_t1 2>/dev/null
# Kernel log is append only, so anything the diff reports as added arrived
# during the window - with the board doing nothing to provoke it.
diff ${D}_t0 ${D}_t1 2>/dev/null | sed -n 's/^> //p' > ${D}_new
echo "IDLE_SAMPLER_DONE" >> "$O"
