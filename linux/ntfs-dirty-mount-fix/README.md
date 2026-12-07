# NTFS disk that no longer mounts after a power loss – Linux

## Purpose

A data disk formatted NTFS (shared with Windows, or simply never reformatted) stops mounting on
Linux after the machine loses power or shuts down hard. Until then it mounted by itself at boot
from `/etc/fstab`.

## Symptom

```text
$ sudo mount /mnt/Volume
mount: /mnt/Volume: wrong fs type, bad option, bad superblock on /dev/sdb1, missing codepage or
       helper program, or other error.
```

With `nofail` in `/etc/fstab` the system still boots, but the mountpoint stays empty.

## Why it happens

NTFS keeps a "dirty" flag and a journal (`$LogFile`) that are only cleared on a clean unmount. A
power loss leaves both behind, sometimes with `$MFTMirr` out of step with `$MFT`. The kernel's
`ntfs3` driver refuses to mount a dirty volume read-write, and it never clears the flag itself, so
rebooting changes nothing.

## Prerequisites

- `sudo` access.
- The partition's device name: `lsblk -o NAME,SIZE,LABEL,FSTYPE,MOUNTPOINTS`.
- On Arch, `ntfsfix` ships in **`ntfsprogs`**, an optional dependency that `ntfs-3g` does not pull
  in: installing `ntfs-3g` alone leaves `ntfsfix: command not found`.

## Steps

```bash
# 1. Quick access without changing anything: a read-only mount works on a dirty volume.
#    It lasts until the next reboot.
sudo mount -o ro /dev/sdb1 /mnt/Volume

# 2. Permanent fix. Back up anything irreplaceable first: ntfsfix does light repairs only.
sudo umount /mnt/Volume
sudo pacman -S ntfs-3g ntfsprogs        # Debian/Ubuntu: sudo apt install ntfs-3g
sudo ntfsfix -d /dev/sdb1               # -d clears the dirty flag; it also fixes $MFTMirr and empties the journal

# 3. Mount it the normal way, from /etc/fstab. No error = fixed, boots will mount it again.
sudo mount /mnt/Volume
```

A successful run of `ntfsfix -d` ends with:

```text
Correcting differences in $MFTMirr record 3...OK
...
Going to empty the journal ($LogFile)... OK
NTFS partition /dev/sdb1 was processed successfully.
```

## Troubleshooting

- **`ntfsfix` reports errors, or the disk still won't mount:** run a full `chkdsk /f` from
  Windows (the only complete NTFS checker). Without a Windows machine, a Windows VM works if the
  whole physical disk is passed through to it.
- **The read-only mount fails too:** stop and check the disk's health
  (`sudo smartctl -a /dev/sdb`) before any repair attempt.

## Checklist

- [ ] `sudo mount /mnt/Volume` runs without errors
- [ ] `ls /mnt/Volume` shows the data
- [ ] After a reboot, the disk is mounted on its own

---

**Last updated:** December 2026
