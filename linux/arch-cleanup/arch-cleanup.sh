#!/bin/bash
# arch-cleanup.sh – frees disk space on an Arch Linux desktop by clearing caches and leftovers
# that rebuild on their own: pacman/AUR caches, journal, old core dumps, user caches, unused
# mise tool versions, stopped Docker containers and unused Flatpak runtimes
# usage: ./arch-cleanup.sh            report what each step would free (changes nothing)
#        ./arch-cleanup.sh --apply    run the cleanup (asks for sudo for the system steps)
# Run it as your normal user, not with sudo: the user caches live in your $HOME.
set -u

APPLY=0
case "${1:-}" in
  --apply) APPLY=1 ;;
  "") ;;
  *) echo "Usage: $0 [--apply]"; exit 1 ;;
esac

if [[ "$EUID" -eq 0 ]]; then
  echo "❌ Run as your normal user, not root: sudo is asked only for the system steps."
  exit 1
fi

JOURNAL_MAX="${JOURNAL_MAX:-200M}"
COREDUMP_DAYS="${COREDUMP_DAYS:-7}"

have() { command -v "$1" >/dev/null 2>&1; }

size_of() {
  local s
  s=$(sudo -n du -sh "$1" 2>/dev/null || du -sh "$1" 2>/dev/null)
  echo "${s%%[[:space:]]*}"
}

step() { printf '\n== %s\n' "$1"; }

run() {
  if [[ $APPLY -eq 1 ]]; then
    echo "   \$ $*"
    "$@" || echo "   ⚠️  failed, continuing"
  else
    echo "   would run: $*"
  fi
}

clear_dir() {
  local d="$1"
  [[ -d $d ]] || return 0
  if [[ $APPLY -eq 1 ]]; then
    echo "   emptying $d"
    find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null ||
      sudo find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  else
    echo "   would empty: $d ($(size_of "$d"))"
  fi
}

echo "📊 Free space before:"
df -h / | tail -1

if [[ $APPLY -eq 1 ]]; then
  sudo -v || { echo "❌ sudo needed for the system steps."; exit 1; }
fi

step "pacman cache (/var/cache/pacman/pkg, $(size_of /var/cache/pacman/pkg))"
if have paccache; then
  # -k1 keeps one version per installed package, enough to downgrade from the cache
  if [[ $APPLY -eq 1 ]]; then
    run sudo paccache -rk1
    run sudo paccache -ruk0
  else
    paccache -dk1 | tail -1
    paccache -duk0 | tail -1
  fi
else
  echo "   paccache missing: sudo pacman -S pacman-contrib"
fi

step "AUR helper build cache"
for d in "$HOME/.cache/yay" "$HOME/.cache/paru"; do clear_dir "$d"; done

step "Orphan packages (listed only, review before removing)"
orphans=$(pacman -Qdtq 2>/dev/null)
if [[ -n $orphans ]]; then
  printf '%s\n' "$orphans" | sed 's/^/   /'
  echo "   remove with: sudo pacman -Rns \$(pacman -Qdtq)"
else
  echo "   none"
fi

step "systemd journal (keep $JOURNAL_MAX)"
journalctl --disk-usage 2>/dev/null | sed 's/^/   /'
run sudo journalctl --vacuum-size="$JOURNAL_MAX"

step "Core dumps older than $COREDUMP_DAYS days (/var/lib/systemd/coredump, $(size_of /var/lib/systemd/coredump))"
run sudo find /var/lib/systemd/coredump -type f -mtime +"$COREDUMP_DAYS" -delete

step "User caches"
for d in "$HOME/.cache/thumbnails" "$HOME/.cache/pip" "$HOME/.npm/_cacache" "$HOME/.npm/_npx"; do
  clear_dir "$d"
done
have mise && run mise cache clear

step "Unused mise tool versions"
if have mise; then
  # prune keeps the versions a running process was started from
  if [[ $APPLY -eq 1 ]]; then run mise prune --yes --tools; else mise ls --prunable 2>/dev/null | sed 's/^/   /'; fi
else
  echo "   mise not installed"
fi

step "Docker (dangling images and build cache; containers and volumes untouched)"
if have docker && docker info >/dev/null 2>&1; then
  docker system df | sed 's/^/   /'
  run docker image prune -f
  run docker builder prune -f
  # a stopped container may be a VM or service that is just switched off, so list them only
  stopped=$(docker ps -a --filter status=exited --format '{{.Names}}  {{.Image}}  {{.Status}}')
  if [[ -n $stopped ]]; then
    echo "   stopped containers (review, remove with docker rm <name>):"
    printf '%s\n' "$stopped" | sed 's/^/     /'
  fi
else
  echo "   docker not running or not accessible"
fi

step "Unused Flatpak runtimes"
if have flatpak; then
  run flatpak uninstall --unused -y
else
  echo "   flatpak not installed"
fi

step "Trash ($(size_of "$HOME/.local/share/Trash"))"
clear_dir "$HOME/.local/share/Trash"

echo
echo "📊 Free space after:"
df -h / | tail -1
[[ $APPLY -eq 1 ]] || echo "ℹ️  Dry run: nothing changed. Re-run with --apply."
