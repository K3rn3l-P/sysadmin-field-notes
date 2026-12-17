#!/bin/bash
# vps-cpu-check.sh – what CPU a VPS really gives you and how fast one core is, to compare providers
# usage: ./vps-cpu-check.sh [output file]    default: ~/vps-check.txt
# Read-only, no root, installs nothing, sends nothing anywhere. Needs util-linux, procps and python3.
set -u
export LC_ALL=C

case "${1:-}" in
  -h | --help) sed -n '2,4s/^# //p' "$0"; exit 0 ;;
esac
OUT="${1:-$HOME/vps-check.txt}"

have() { command -v "$1" >/dev/null 2>&1; }
step() { printf '\n== %s\n' "$1"; }

{
  echo "vps-cpu-check $(date '+%Y-%m-%d %H:%M:%S %Z')"

  step "CPU as the guest sees it"
  lscpu | grep -E '^(Model name|CPU\(s\)|Thread\(s\) per core|CPU max MHz|CPU MHz|Hypervisor vendor|Virtualization type)'
  have systemd-detect-virt && echo "virt: $(systemd-detect-virt)"

  step "CPU flags (newer hardware shows through a masked model name)"
  # avx512f: Intel Skylake-SP+ or AMD Zen 4+; amx_tile: Intel Sapphire Rapids+; sha_ni: AMD Zen or Intel Ice Lake+
  flags=$(grep -o -w -E 'avx2|avx512f|amx_tile|sha_ni' /proc/cpuinfo | sort -u | tr '\n' ' ')
  echo "${flags:-none of avx2 avx512f amx_tile sha_ni}"

  step "Cores and memory"
  echo "cores: $(nproc)"
  free -h | head -2

  step "CPU use over 5 s (st = time stolen by other guests on the same host)"
  vmstat 1 5

  step "Single-core speed (seconds, lower is faster; best of 3)"
  if have python3; then
    python3 - <<'PY'
import time
runs = []
for _ in range(3):
    t = time.perf_counter()
    s = 0
    for i in range(30_000_000):
        s += i * i
    runs.append(time.perf_counter() - t)
print("python loop:", " ".join(f"{r:.2f}" for r in runs), f"| best {min(runs):.2f} s")
PY
  else
    echo "python3 missing: single-core test skipped"
  fi
} > "$OUT" 2>&1

echo "✅ Written: $OUT"
