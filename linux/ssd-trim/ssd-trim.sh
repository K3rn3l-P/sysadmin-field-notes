#!/bin/bash
# ssd-trim.sh – check that every mounted SSD really gets TRIM, and fix what blocks it: encrypted
# volumes opened without allow-discards and the weekly fstrim.timer left off
# usage: ./ssd-trim.sh            report only, changes nothing
#        ./ssd-trim.sh --apply    fix, then trim every mounted SSD once
# Works on any systemd distro with util-linux and cryptsetup (Arch, Debian, Ubuntu, Fedora).
set -u
# lsblk and findmnt print sizes like "0B" only in the C locale
export LC_ALL=C

APPLY=0
case "${1:-}" in
  "") ;;
  --apply) APPLY=1 ;;
  -h | --help) sed -n '2,6s/^# //p' "$0"; exit 0 ;;
  *) echo "❌ Unknown option: $1 (use --apply or nothing)"; exit 1 ;;
esac

have() { command -v "$1" >/dev/null 2>&1; }
step() { printf '\n== %s\n' "$1"; }
for c in lsblk findmnt fstrim; do
  have "$c" || { echo "❌ $c missing: install util-linux"; exit 1; }
done
if [[ $EUID -eq 0 ]]; then SUDO=(); else SUDO=(sudo); fi

FS_TYPES="ext2,ext3,ext4,xfs,btrfs,f2fs,vfat,exfat,ntfs3,jfs,nilfs2"

declare -a TRIM_TARGETS=()     # mount points whose whole device chain passes TRIM
declare -A BLOCKED=()          # crypt mapping name -> device it sits on
declare -A SEEN=()

step "Mounted filesystems"
while read -r src tgt fstype; do
  [[ $src == /dev/* ]] || continue
  [[ -n ${SEEN[$src]:-} ]] && continue   # btrfs subvolumes mount the same device many times
  SEEN[$src]=1
  printf -v tgt '%b' "$tgt"             # findmnt -r escapes spaces as \x20

  # -s walks from the filesystem down to the disk: fs device first, physical disk last
  mapfile -t chain < <(lsblk -snro NAME,TYPE,DISC-MAX,PATH "$src" 2>/dev/null)
  disk_trim=0; blocked_here=""
  for i in "${!chain[@]}"; do
    read -r name type disc _ <<<"${chain[i]}"
    [[ $type == disk && $disc != 0B ]] && disk_trim=1
    if [[ $type == crypt && $disc == 0B && -n ${chain[i + 1]:-} ]]; then
      read -r _ _ below_disc below_path <<<"${chain[i + 1]}"
      if [[ $below_disc != 0B ]]; then
        BLOCKED[$name]=$below_path
        blocked_here=$name
      fi
    fi
  done
  read -r _ _ top_disc _ <<<"${chain[0]:-x x 0B}"

  if [[ $disk_trim -eq 0 ]]; then
    state="disk takes no TRIM (HDD or virtual disk), skipped"
  elif [[ -n $blocked_here ]]; then
    state="⚠️  TRIM blocked by encrypted volume $blocked_here"
    TRIM_TARGETS+=("$tgt")
  elif [[ $top_disc == 0B ]]; then
    state="⚠️  TRIM blocked by a layer this script can't fix (check with lsblk -D)"
  else
    state="✅ TRIM reaches the disk"
    TRIM_TARGETS+=("$tgt")
  fi
  printf '   %-20s %-24s %-7s %s\n' "$tgt" "$src" "$fstype" "$state"
done < <(findmnt -rvno SOURCE,TARGET,FSTYPE -t "$FS_TYPES")

step "Weekly TRIM (fstrim.timer)"
TIMER=""
have systemctl && TIMER=$(systemctl is-enabled fstrim.timer 2>/dev/null)
[[ -z $TIMER || $TIMER == not-found ]] && TIMER=missing
case $TIMER in
  enabled) echo "   ✅ enabled, next run: $(systemctl list-timers --no-legend fstrim.timer | awk '{print $1, $2, $3}')" ;;
  missing) echo "   ⚠️  no fstrim.timer on this system: see the README for a cron job" ;;
  *) echo "   ⚠️  $TIMER: free space is never trimmed on a schedule" ;;
esac

if [[ $APPLY -eq 0 ]]; then
  echo
  if [[ ${#BLOCKED[@]} -gt 0 || ($TIMER != enabled && $TIMER != missing) ]]; then
    echo "ℹ️  To fix: ./ssd-trim.sh --apply (asks for sudo and the disk passphrase)"
  else
    echo "ℹ️  Nothing to fix."
  fi
  exit 0
fi

for name in "${!BLOCKED[@]}"; do
  below=${BLOCKED[$name]}
  step "Allow TRIM on encrypted volume $name ($below)"
  have cryptsetup || { echo "   ❌ cryptsetup missing"; continue; }

  # refresh resets every flag it isn't given, so carry the current ones over
  opts=(--allow-discards)
  flags=$("${SUDO[@]}" cryptsetup status "$name" | sed -n 's/^ *flags: *//p')
  for f in $flags; do
    case $f in
      same_cpu_crypt | submit_from_crypt_cpus | no_read_workqueue | no_write_workqueue)
        opts+=("--perf-$f") ;;
    esac
  done

  if [[ $(lsblk -dnro FSVER "$below") == 2 ]]; then
    opts+=(--persistent)
    echo "   LUKS2: the setting is saved in the LUKS header and survives reboots."
  else
    echo "   ⚠️  not LUKS2: TRIM is allowed until the next reboot only."
    echo "   To keep it, add 'discard' to the volume's options in /etc/crypttab (see the README)."
  fi
  echo "   Running: cryptsetup refresh ${opts[*]} $name"
  if "${SUDO[@]}" cryptsetup refresh "${opts[@]}" "$name"; then
    echo "   ✅ TRIM now passes through $name"
  else
    echo "   ❌ refresh failed (wrong passphrase, or LUKS2 with integrity, which can't take TRIM)"
  fi
done

if [[ $TIMER != enabled && $TIMER != missing ]]; then
  step "Turn on weekly TRIM"
  "${SUDO[@]}" systemctl enable --now fstrim.timer && echo "   ✅ fstrim.timer enabled"
fi

if [[ ${#TRIM_TARGETS[@]} -gt 0 ]]; then
  step "Trim free space once now (the disk may be slow for a minute)"
  for t in "${TRIM_TARGETS[@]}"; do
    if out=$("${SUDO[@]}" fstrim -v "$t"); then echo "   $out"; else echo "   ⚠️  fstrim failed on $t"; fi
  done
fi

echo
echo "ℹ️  Run ./ssd-trim.sh again to check: every SSD should read '✅ TRIM reaches the disk'."
