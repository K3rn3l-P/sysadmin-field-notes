# Disk analysis and cleanup on Arch Linux

## Purpose

Find out what fills the disk on an Arch Linux desktop (Omarchy included), then free the part that
rebuilds on its own: package caches, the journal, old core dumps, user caches, unused mise tool
versions, dangling Docker images and unused Flatpak runtimes. Personal data, installed packages,
containers and volumes are never touched.

| Script | What it does |
|---|---|
| `disk-report.sh` | Read-only report: free space, biggest folders and files, VM disks, usual space hogs |
| `arch-cleanup.sh` | Cleans the caches; dry run by default, `--apply` to do it |

## Prerequisites

- Arch Linux or a derivative, `sudo` rights
- `pacman-contrib` for `paccache`: `sudo pacman -S pacman-contrib`
- Optional, each step is skipped when missing: `yay`/`paru`, `mise`, `docker`, `flatpak`

```bash
chmod +x disk-report.sh arch-cleanup.sh
```

## 1. Find what fills the disk

```bash
./disk-report.sh                 # your home folder
./disk-report.sh ~/Projects      # any other folder
sudo -v && ./disk-report.sh      # also measures root-owned folders (pacman cache, core dumps)
```

It changes nothing and never stops at a password prompt. It shows, in order:

| Section | What it shows |
|---|---|
| Free space | `df` per filesystem; on btrfs, a reminder that `du` shows uncompressed sizes |
| Biggest folders | first level of the target, then one level down for the biggest ones |
| Big files | files above 500M, largest first |
| Sparse files | files whose real size is much smaller than their apparent size, such as VM disks |
| Usual space hogs | pacman cache and what `paccache -rk1` would free, journal, core dumps, `~/.cache`, `~/.npm`, Trash, Downloads, orphan packages |
| mise, Docker, Flatpak | old mise tool versions, `docker system df`, Flatpak size |

Tunable through environment variables:

```bash
TOP=25 DEEP=8 MIN_FILE=1G ./disk-report.sh
```

Big folders that are yours (games, VM disks, backups) are for you to move or delete: the cleanup
below only clears caches. For browsing interactively, use [ncdu](../ncdu-disk-usage/README.md).

## 2. Preview the cleanup

```bash
./arch-cleanup.sh
```

Without arguments it only reports: sizes, package counts, the mise versions it would remove and the
stopped Docker containers. Nothing changes.

## 3. Run the cleanup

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

Run `./disk-report.sh` again afterwards to compare.

## Troubleshooting

- **`paccache missing`**: install `pacman-contrib`.
- **Freed less than `du` showed on btrfs**: with `compress=zstd` the sizes `du` reports are
  uncompressed; snapshots (`snapper list`) can also keep deleted files on disk.
- **pacman cache or core dumps show no size in the report**: unlock sudo first with `sudo -v`.
- **`docker not running or not accessible`**: start the service or add your user to the `docker`
  group.
- **`git push` fails with `could not read Username` after `mise prune`**: the git credential
  helper written by `gh auth setup-git` points at a versioned gh folder that was pruned. Point it
  at the mise shim instead:
  `git config --global --replace-all credential.https://github.com.helper '!'"$HOME/.local/share/mise/shims/gh auth git-credential" 'mise/installs/gh/'`

## Checklist

- [ ] `disk-report.sh` reviewed, own big folders handled
- [ ] Cleanup dry run reviewed
- [ ] `--apply` completed without `⚠️ failed` lines
- [ ] Free space before/after compared

## Sources

- [ArchWiki – pacman: Cleaning the package cache](https://wiki.archlinux.org/title/Pacman#Cleaning_the_package_cache)
- [ArchWiki – systemd/Journal: Journal size limit](https://wiki.archlinux.org/title/Systemd/Journal#Journal_size_limit)
- [mise prune](https://mise.jdx.dev/cli/prune.html)
- [docker system prune and friends](https://docs.docker.com/engine/manage-resources/pruning/)
