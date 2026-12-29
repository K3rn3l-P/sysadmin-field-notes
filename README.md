# sysadmin-field-notes

[![shellcheck](https://github.com/K3rn3l-P/sysadmin-field-notes/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/K3rn3l-P/sysadmin-field-notes/actions/workflows/shellcheck.yml)

> Tested scripts, guides and configuration for administering, virtualising and tuning Linux
> systems (mainly Proxmox VE), Windows and GPU hardware.

Every folder stands on its own: it holds a `README.md` with the full guide and, where useful, the
scripts and config files ready to copy. The point is to have an archive to reach for quickly —
during a restore, a reinstall, or when re-applying a fix that was already solved once before.

---

## 🔎 Quick index

| Category | Guide | Contents |
|---|---|---|
| **Proxmox VE** | [NVIDIA RTX 2070 passthrough](linux/proxmox/passthrough-nvidia-rtx2070/README.md) | Full guide + vfio diagnostic script |
| | [e1000e NIC hang fix (82579LM)](linux/proxmox/e1000e-nic-hang-fix/README.md) | Diagnosis + watchdog + network/storage/smartd config |
| | [NVIDIA fix on the Proxmox host](linux/proxmox/old-proxmox-nvidia-host/README.md) | Driver blacklisting for GPU passthrough |
| | [Restoring a VM from external backup](linux/proxmox/proxmox-backup-restore/README.md) | Copy over SCP + `qmrestore` |
| | [Importing an OVF](linux/proxmox/import-ovf-proxmox/README.md) | `qm importovf` |
| | [Laying out disks](linux/proxmox/strutturazione-dischi/README.md) | LVM, LVM-Thin, Directory, ZFS ⚠️ CIFS-to-self warning |
| | [Resetting a stuck LVM disk](linux/proxmox/disco-lvm-reset/README.md) | Releasing and reusing an LVM disk |
| | [Email notifications via Postfix/Gmail relay](linux/proxmox/postfix-gmail-relay/README.md) | Why the notifications never arrive + automated script |
| **GPU / NVIDIA** | [Clean NVIDIA driver install](linux/gpu-nvidia-install-guide/README.md) | Debian 12 / VM / Proxmox |
| | [Safe NVIDIA driver upgrade](linux/gpu-nvidia-update/README.md) | Debian/Ubuntu, VMs, Proxmox, passthrough + automated script |
| | [VRAM per Docker container](linux/gpu-tools/README.md) | Maps `nvidia-smi` output to containers + script |
| **Raspberry Pi** | [OpenMediaVault NAS](linux/raspberry/openmediavault/README.md) | Install, Docker/Portainer, WireGuard, SSH certs + hot backup script |
| | [Zigbee coordinator over the network (ser2net)](linux/raspberry/ser2net-zigbee-bridge/README.md) | Pi Zero W serial bridge, headless card prep, ZHA over `socket://`, Wi-Fi dropout watchdog ⚠️ Wi-Fi blocked by rfkill + ARMv6 vs ARMv7 `.deb` |
| **System & disks** | [Automatic swap for VMs](linux/create-swap/README.md) | Script + Proxmox/Linux guide |
| | [Hardware and disk commands](linux/disk-info-hw/README.md) | CPU, RAM, disks, buses, SMART |
| | [Disk usage analysis (ncdu)](linux/ncdu-disk-usage/README.md) | Interactive usage |
| | [NTFS disk not mounting after a power loss](linux/ntfs-dirty-mount-fix/README.md) | Dirty flag, `ntfsfix -d`, read-only mount ⚠️ `ntfsfix` is in `ntfsprogs` on Arch |
| | [Disk analysis and cleanup on Arch Linux](linux/arch-cleanup/README.md) | Read-only disk report, then cache/journal/core dump/mise/Docker/Flatpak/Trash cleanup + dry-run-first scripts |
| | [SSD TRIM check and fix](linux/ssd-trim/README.md) | Finds SSDs that never get TRIM (LUKS without `allow-discards`, timer off) and fixes them + script ⚠️ apps freezing while they open |
| | [VPS CPU check](linux/vps-cpu-check/README.md) | CPU flags behind a masked VPS model, stolen time, single-core speed to compare providers + script |
| | [Temperature and hardware sensors](linux/sensors-hw/README.md) | `lm-sensors` + monitor script + boot/hang logs |
| **Docker** | [Deep Docker cleanup](linux/docker-clean/README.md) | Cache, images, volumes |
| **Network** | [Samba share](linux/samba-share/README.md) | LAN share setup + ⚠️ how to wire it into Proxmox without CIFS-to-self |
| | [Dual-uplink LAN routing](linux/dual-uplink-lan-route/README.md) | Fix unreachable LAN subnet when a second uplink (Wi-Fi/hotspot) wins the default route + script |
| | [Dual-uplink DNS routing](linux/dual-uplink-dns-routing/README.md) | Fix a split-horizon LAN domain not resolving when a second uplink's resolver answers instead + script |
| **Self-hosted services** | [Mandatory email 2FA in Vaultwarden](linux/vaultwarden-email-2fa/README.md) | Database triggers that give every sign-up email 2FA and put it back if removed, Docker or Home Assistant + script ⚠️ check it after updates |
| **Windows** | [Chocolatey](windows/chocolatey/README.md) | Package manager install + bulk upgrade script |
| | [RDP hardening and port change](windows/rdp-change-port/README.md) | Remote Desktop setup, registry tweak, moving off port 3389 |

---

## 🌳 Repository layout

```text
sysadmin-field-notes/
├── linux/
│   ├── arch-cleanup/                    📄 guide + 🔧 disk-report.sh, arch-cleanup.sh
│   ├── create-swap/                     📄 guide + 🔧 create_swap.sh
│   ├── disk-info-hw/                    📄 guide
│   ├── docker-clean/                    📄 guide
│   ├── dual-uplink-dns-routing/         📄 guide + 🔧 set-dns-routing-domain.sh
│   ├── dual-uplink-lan-route/           📄 guide + 🔧 add-lan-route.sh
│   ├── gpu-nvidia-install-guide/        📄 guide
│   ├── gpu-nvidia-update/               📄 guide + 🔧 nvidia_safe_upgrade.sh, nvidia_safe_upgrade_auto.sh
│   ├── gpu-tools/                       📄 guide + 🔧 gpu-vram-by-container.sh
│   ├── ncdu-disk-usage/                 📄 guide
│   ├── ntfs-dirty-mount-fix/            📄 guide
│   ├── raspberry/
│   │   ├── openmediavault/              📄 guide + 🔧 backup_script.sh
│   │   └── ser2net-zigbee-bridge/       📄 guide + 🔧 prepare-pi-card.sh, harden-pi-bridge.sh, fix-wifi-dropouts.sh
│   ├── proxmox/
│   │   ├── disco-lvm-reset/             📄 guide
│   │   ├── e1000e-nic-hang-fix/         📄 guide + 🔧 watchdog + ⚙️ config (interfaces/storage/smartd)
│   │   ├── import-ovf-proxmox/          📄 guide
│   │   ├── old-proxmox-nvidia-host/     📄 guide
│   │   ├── passthrough-nvidia-rtx2070/  📄 guide + 🔧 check-vfio-bind.sh
│   │   ├── postfix-gmail-relay/         📄 guide + 🔧 script + ⚙️ credential/email templates
│   │   ├── proxmox-backup-restore/      📄 guide
│   │   └── strutturazione-dischi/       📄 guide
│   ├── samba-share/                     📄 guide
│   ├── sensors-hw/                      📄 guide + 🔧 monitor-cpu-temp.sh
│   ├── ssd-trim/                        📄 guide + 🔧 ssd-trim.sh
│   ├── vaultwarden-email-2fa/           📄 guide + 🔧 vaultwarden-email-2fa.sh
│   └── vps-cpu-check/                   📄 guide + 🔧 vps-cpu-check.sh
└── windows/
    ├── chocolatey/                      📄 guide + 🔧 upgrade-choco-packages.ps1
    └── rdp-change-port/                 📄 guide + 🔧 change-rdp-port.bat + ⚙️ no-rdp-lock.reg
```

**Legend:** 📄 guide (README.md) · 🔧 executable script · ⚙️ config file or snippet

---

## ✍️ Conventions

- One folder per topic, under `linux/`, `linux/proxmox/`, `linux/raspberry/` or `windows/`.
- Each folder has a `README.md`: the guide for its topic, with command blocks.
- `.sh` scripts need to be made executable before use: `chmod +x script-name.sh`.
- When adding a guide: create the folder, write its `README.md`, then **update the quick index
  table and the tree above** — that's the only thing that has to be kept in sync by hand.

Host addresses in these guides and scripts are examples: replace them with your own.

---

## 📚 Other pages

- [`INDEX.md`](INDEX.md) — alias, points back here.
