# Disk cleanup on Arch Linux

## Purpose

Free space on an Arch Linux desktop (Omarchy included) by clearing what rebuilds on its own:
package caches, the journal, old core dumps, user caches, unused mise tool versions, dangling
Docker images and unused Flatpak runtimes. Personal data, installed packages, containers and
volumes are never touched.

## Prerequisites

- Arch Linux or a derivative, `sudo` rights
- `pacman-contrib` for `paccache`: `sudo pacman -S pacman-contrib`
- Optional, each step is skipped when missing: `yay`/`paru`, `mise`, `docker`, `flatpak`

## 1. See what would be freed

```bash
chmod +x arch-cleanup.sh
./arch-cleanup.sh
```

Without arguments the script only reports: sizes, package counts, the mise versions it would remove
and the stopped Docker containers. Nothing changes.

## 2. Run the cleanup

```bash
./arch-cleanup.sh --apply
```

Run it as your normal user. It asks for `sudo` once, for the system steps.

| Step | What it does |
|---|---|
| pacman cache | `paccache -rk1` keeps one version per installed package, `paccache -ruk0` drops uninstalled ones |
| AUR build cache | empties `~/.cache/yay` and `~/.cache/paru` |
| Orphans | lists `pacman -Qdtq`, does **not** remove them |
| Journal | `journalctl --vacuum-size=200M` |
| Core dumps | deletes files in `/var/lib/systemd/coredump` older than 7 days |
| User caches | empties `~/.cache/thumbnails`, `~/.cache/pip`, `~/.npm/_cacache`, `~/.npm/_npx`, runs `mise cache clear` |
| mise | `mise prune --yes --tools`: removes versions no config uses, keeps the ones a running process uses |
| Docker | `docker image prune -f` + `docker builder prune -f`; stopped containers are only listed |
| Flatpak | `flatpak uninstall --unused -y` |
| Trash | empties `~/.local/share/Trash` |

Limits are tunable through environment variables:

```bash
JOURNAL_MAX=500M COREDUMP_DAYS=30 ./arch-cleanup.sh --apply
```

> **Note:** stopped Docker containers are left alone on purpose: one may be a VM or a service
> that is simply switched off (for example a `dockurr/windows` VM). Remove them by name after
> checking: `docker rm <name>`.

## 3. Find what else is big

The script only clears caches. For your own large folders (games, VM disks, backups):

```bash
du -xh --max-depth=1 ~ 2>/dev/null | sort -rh | head -20
```

or use [ncdu](../ncdu-disk-usage/README.md) interactively.

## Troubleshooting

- **`paccache missing`**: install `pacman-contrib`.
- **Freed less than `du` showed on btrfs**: with `compress=zstd` the sizes `du` reports are
  uncompressed; snapshots (`snapper list`) can also keep deleted files on disk.
- **`docker not running or not accessible`**: start the service or add your user to the `docker`
  group.

## Checklist

- [ ] Dry run reviewed
- [ ] `--apply` completed without `⚠️ failed` lines
- [ ] Free space before/after compared

## Sources

- [ArchWiki – pacman: Cleaning the package cache](https://wiki.archlinux.org/title/Pacman#Cleaning_the_package_cache)
- [ArchWiki – systemd/Journal: Journal size limit](https://wiki.archlinux.org/title/Systemd/Journal#Journal_size_limit)
- [mise prune](https://mise.jdx.dev/cli/prune.html)
- [docker system prune and friends](https://docs.docker.com/engine/manage-resources/pruning/)
