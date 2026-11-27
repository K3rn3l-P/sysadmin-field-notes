#!/bin/bash
# disk-report.sh – read-only report of what fills the disk: free space, biggest folders (two
# levels deep), biggest files, sparse files (VM disks) and the usual space hogs on Arch Linux
# usage: ./disk-report.sh [path]      path defaults to your home folder
#   TOP=15 DEEP=6 MIN_FILE=1G ./disk-report.sh ~/Projects
# Changes nothing. Root-owned folders are measured only if sudo is already unlocked (sudo -v).
set -u
# decimals with a dot: find %S and awk misread a comma decimal separator
export LC_ALL=C

TARGET="${1:-$HOME}"
TOP="${TOP:-15}"
DEEP="${DEEP:-5}"
MIN_FILE="${MIN_FILE:-500M}"

[[ -d $TARGET ]] || { echo "❌ Not a folder: $TARGET"; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }
step() { printf '\n== %s\n' "$1"; }
indent() { sed 's/^/   /'; }

# sudo only when already unlocked, so the report never stops at a password prompt
priv() { if sudo -n true 2>/dev/null; then sudo -n "$@"; else "$@"; fi; }

step "Free space"
df -h -x tmpfs -x devtmpfs -x efivarfs | indent
if [[ $(findmnt -no FSTYPE /) == btrfs ]]; then
  echo "   note: btrfs; du shows uncompressed sizes, df shows what is really used."
  echo "   Subvolumes (e.g. /var/log, /var/cache/pacman/pkg) are skipped by du -x on /."
fi

step "Biggest folders in $TARGET"
du -xh --max-depth=1 "$TARGET" 2>/dev/null | sort -rh | head -n "$((TOP + 1))" | indent

step "One level down, for the $DEEP biggest"
du -x --max-depth=1 "$TARGET" 2>/dev/null | sort -rn | cut -f2- | grep -vxF "$TARGET" | head -n "$DEEP" |
  while IFS= read -r d; do
    echo "   -- $d"
    du -xh --max-depth=1 "$d" 2>/dev/null | sort -rh | awk -F'\t' -v p="$d" '$2 != p' | head -n 5 |
      sed 's/^/      /'
  done

step "Files bigger than $MIN_FILE in $TARGET"
find "$TARGET" -xdev -type f -size +"$MIN_FILE" -printf '%s\t%p\n' 2>/dev/null |
  sort -rn | head -n "$TOP" | numfmt -d $'\t' --to=iec --field=1 | indent

step "Sparse files (apparent size much bigger than real, e.g. VM disks)"
find "$TARGET" -xdev -type f -size +1G -printf '%S\t%s\t%p\n' 2>/dev/null |
  awk -F'\t' '$1 < 0.8 { printf "%s\t%s\t%s\n", $2, int($2 * $1), $3 }' |
  numfmt -d $'\t' --to=iec --field=1,2 | awk -F'\t' '{ printf "   apparent %s  real %s  %s\n", $1, $2, $3 }'

step "Usual space hogs"
printf '   %-34s %s\n' "pacman cache" "$(priv du -sh /var/cache/pacman/pkg 2>/dev/null | cut -f1)"
have paccache && printf '   %-34s %s\n' "  freed by paccache -rk1" "$(paccache -dk1 2>/dev/null | tail -1 | sed -n 's/.*(disk space saved: \(.*\))/\1/p' | grep . || echo 0)"
printf '   %-34s %s\n' "journal" "$(journalctl --disk-usage 2>/dev/null | grep -o '[0-9.]*[KMGT]')"
printf '   %-34s %s\n' "core dumps" "$(priv du -sh /var/lib/systemd/coredump 2>/dev/null | cut -f1)"
for d in "$HOME/.cache" "$HOME/.npm" "$HOME/.local/share/Trash" "$HOME/Downloads"; do
  [[ -d $d ]] && printf '   %-34s %s\n' "${d/#$HOME/\~}" "$(du -sh "$d" 2>/dev/null | cut -f1)"
done
orphans=$(pacman -Qdtq 2>/dev/null | wc -l)
printf '   %-34s %s\n' "orphan packages" "$orphans"

if have mise; then
  step "mise: old tool versions (removable with mise prune --yes --tools)"
  mise ls --prunable 2>/dev/null | indent
fi

if have docker && docker info >/dev/null 2>&1; then
  step "Docker"
  docker system df | indent
fi

if have flatpak; then
  step "Flatpak"
  du -sh "$HOME/.local/share/flatpak" /var/lib/flatpak 2>/dev/null | indent
fi

echo
echo "ℹ️  To free the safe part: ./arch-cleanup.sh (dry run), then ./arch-cleanup.sh --apply"
