# SSD TRIM check and fix (encrypted disks included)

## Purpose

Make sure every mounted SSD is really told which blocks are free (TRIM). Without TRIM a cheap SSD,
especially one without a DRAM cache, slows down as it fills: writes stall for seconds and apps
freeze or show a "not responding, wait or force quit" dialog while they open.

TRIM is often off without any error:

| Cause | Symptom |
|---|---|
| LUKS volume unlocked without `allow-discards` | `fstrim` reports success, but nothing reaches the SSD |
| `fstrim.timer` disabled (Arch default) and no `discard` mount option | free space is never trimmed |

`ssd-trim.sh` finds both and fixes them. It works on any systemd distribution: Arch, Debian,
Ubuntu, Fedora.

## Prerequisites

- `util-linux` (`lsblk`, `findmnt`, `fstrim`, `fstrim.timer`), installed everywhere by default
- `cryptsetup` for encrypted volumes, `sudo` rights
- The disk passphrase, if a LUKS volume needs fixing

```bash
chmod +x ssd-trim.sh
```

## 1. Check

```bash
./ssd-trim.sh
```

Changes nothing and needs no sudo. For each mounted filesystem it walks the device chain down to
the physical disk (filesystem, LVM, LUKS, partition, disk) and says one of:

| Status | Meaning |
|---|---|
| `✅ TRIM reaches the disk` | all good |
| `⚠️ TRIM blocked by encrypted volume <name>` | the disk takes TRIM, the LUKS layer drops it |
| `⚠️ TRIM blocked by a layer this script can't fix` | something else in the chain (RAID, odd device mapper target) |
| `disk takes no TRIM` | HDD or a virtual disk without discard: skipped |

Then it shows whether `fstrim.timer` is enabled and when it runs next.

Quick manual check: a `0B` in the `DISC-MAX` column means that layer drops TRIM.

```bash
lsblk -D
```

## 2. Fix

```bash
./ssd-trim.sh --apply
```

Run it as your normal user. It asks for `sudo` and, for each blocked LUKS volume, the disk
passphrase. Nothing reboots and nothing is unmounted.

| Step | What it runs |
|---|---|
| LUKS2 volume blocking TRIM | `cryptsetup refresh --allow-discards --persistent <name>`: active right away, saved in the LUKS header so it survives reboots. The volume's current performance flags are passed again, because `refresh` resets the ones it isn't given |
| LUKS1 or plain dm-crypt | same refresh without `--persistent`: lasts until the next reboot, see below to keep it |
| Timer off | `systemctl enable --now fstrim.timer`: weekly trim of every mounted filesystem that supports it |
| Every SSD filesystem found | `fstrim -v <mount point>` once, to catch up now |

The first `fstrim` on a disk that was never trimmed can take a minute and slow the system down
meanwhile. Run it when you are not working.

Run `./ssd-trim.sh` again afterwards: every SSD line should read `✅ TRIM reaches the disk`.

> **Security note:** with TRIM allowed through LUKS, someone holding the disk can see which areas
> are empty (and guess the filesystem type). They still can't read anything. For a desktop or a
> laptop this is the usual trade-off; skip `--apply` on a volume where hiding even that matters.

## LUKS1 or plain dm-crypt: keep TRIM after a reboot

Only LUKS2 can store the setting in its header. For the others, add it where the volume is
unlocked at boot:

```bash
sudo cryptsetup luksDump /dev/sdXN | head -3   # "Version: 1" or "Version: 2"
```

- **Volume listed in `/etc/crypttab`** (any distro): add `discard` to the fourth column, for example
  `root UUID=... none luks,discard`.
- **Debian / Ubuntu, root volume**: after editing `/etc/crypttab`, rebuild the initramfs:
  `sudo update-initramfs -u`.
- **Arch, `encrypt` hook** (`cryptdevice=` on the kernel command line): append `:allow-discards`,
  for example `cryptdevice=UUID=...:root:allow-discards`.
- **Arch / Fedora, `sd-encrypt` or dracut** (`rd.luks.*` on the kernel command line): add
  `rd.luks.options=discard`.

## No systemd: weekly trim from cron

```bash
echo '@weekly root /sbin/fstrim -av' | sudo tee /etc/cron.d/fstrim
```

## Troubleshooting

- **`refresh failed`**: wrong passphrase, or a LUKS2 volume with integrity protection, which does
  not support TRIM at all.
- **Freezes go on after the fix**: check the drive's health with `sudo smartctl -a /dev/sdX`
  (package `smartmontools`); see [Hardware and disk commands](../disk-info-hw/README.md).
- **`fstrim.timer` missing**: util-linux is too old or the system has no systemd; use the cron job
  above.
- **btrfs on a recent kernel**: it turns on `discard=async` by itself when the device supports
  discard at mount time. On a LUKS volume that dropped TRIM it doesn't, so the weekly timer is
  what keeps trimming until the next reboot.

## Checklist

- [ ] `./ssd-trim.sh` shows no `⚠️` line
- [ ] `fstrim.timer` enabled
- [ ] LUKS1/plain volumes: `discard` added to crypttab or the kernel command line
- [ ] First manual trim done

## Sources

- [ArchWiki – Solid state drive: TRIM](https://wiki.archlinux.org/title/Solid_state_drive#TRIM)
- [ArchWiki – dm-crypt: Discard/TRIM support for solid state drives](https://wiki.archlinux.org/title/Dm-crypt/Specialties#Discard/TRIM_support_for_solid_state_drives_(SSD))
- [cryptsetup-refresh(8)](https://man7.org/linux/man-pages/man8/cryptsetup-refresh.8.html)
- [crypttab(5)](https://man7.org/linux/man-pages/man5/crypttab.5.html)
