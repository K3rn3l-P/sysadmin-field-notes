# VPS CPU check: what a VPS really runs on

## Purpose

VPS providers rarely say which CPU you get, and the guest often sees a masked model name (OVH shows
`Intel Core Processor (Haswell, no TSX)`, a QEMU CPU model kept for live migration, whatever the
host really is). For a game server or anything that runs on one main thread, the speed of a single
core is what matters, and it can differ a lot between providers at the same price.

`vps-cpu-check.sh` writes into one text file everything needed to compare VPSs: CPU as seen by the
guest, CPU flags that reveal newer hardware, cores, RAM, CPU time stolen by neighbours and a
single-core speed test. Run it on each VPS (or ask a friend who has one) and compare the files.

It is read-only: no root, installs nothing, sends nothing anywhere. It takes about 25 seconds.

## Prerequisites

- Any Linux with `util-linux` (`lscpu`), `procps` (`free`, `vmstat`) and `python3`: all present by
  default on Ubuntu and Debian
- Run it when the VPS is quiet: a busy service on the same VPS slows the speed test down

Download it straight on the VPS (`wget` and `curl` both ship with Ubuntu Server), read it, then run it:

```bash
wget https://raw.githubusercontent.com/K3rn3l-P/sysadmin-field-notes/main/linux/vps-cpu-check/vps-cpu-check.sh
# or: curl -fLO https://raw.githubusercontent.com/K3rn3l-P/sysadmin-field-notes/main/linux/vps-cpu-check/vps-cpu-check.sh
less vps-cpu-check.sh
chmod +x vps-cpu-check.sh
./vps-cpu-check.sh                  # writes ~/vps-check.txt
./vps-cpu-check.sh /tmp/ovh-vps2.txt
```

Without the script, the same check as a single paste. It spans three lines on purpose: the Python loop needs
its line breaks. Send it as a file or a code block, since a chat that joins the lines breaks it with a
`SyntaxError`. It runs the speed test once instead of best of 3 (about 10 seconds), so compare its result
only with the same command run elsewhere:

```bash
{ date; lscpu | grep -E "Model name|^CPU\(s\)|MHz|Hypervisor"; grep -o -w -E "avx512f|avx2|amx_tile|sha_ni" /proc/cpuinfo | sort -u | tr '\n' ' '; echo; nproc; free -h | head -2; vmstat 1 5; python3 -c "import time;t=time.perf_counter();s=0
for i in range(30_000_000): s+=i*i
print('python', round(time.perf_counter()-t,2),'s')"; } > ~/vps-check.txt 2>&1; echo "done: ~/vps-check.txt"
```

## Reading the file

| Section | What to look at |
|---|---|
| CPU as the guest sees it | Model name (may be masked), cores, `Hypervisor vendor` (KVM on most VPSs) |
| CPU flags | `avx512f`: Intel Skylake-SP or newer, AMD Zen 4 or newer. `amx_tile`: Intel Sapphire Rapids or newer. `sha_ni`: AMD Zen, Intel Ice Lake or newer. Only `avx2`: Haswell to Cascade Lake class, or flags hidden by the masked model. None: Ivy Bridge or older |
| Cores and memory | What the plan promises |
| CPU use over 5 s | `st` column: percent of time other guests take from you. Steadily above a few percent means an oversold host |
| Single-core speed | Seconds for a fixed Python loop, best of 3. Lower is faster; compare it only with the same script run on other machines |

The loop says which core is faster, not by how much a real workload changes: measure the real
service before choosing. A masked model name hides some flags too, so the flags only prove newer
hardware when they appear, never older hardware when they don't.

## Checklist

- [ ] Same script on every VPS compared, each on a quiet moment
- [ ] `st` near 0
- [ ] Speed test compared with the references, then the real workload measured on the winner

## Sources

- [QEMU CPU models](https://www.qemu.org/docs/master/system/i386/cpu.html): named models such as `Haswell-noTSX` mask the host CPU
- [vmstat(8)](https://man7.org/linux/man-pages/man8/vmstat.8.html): `st`, time stolen from a virtual machine
