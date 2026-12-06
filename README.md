geeko-hop
====

In-place installation of an (open)SUSE distribution.

https://github.com/user-attachments/assets/3e627dbd-23b4-4330-b83e-6f7df5963c8c

## Description

- Minimalist:
  - `dash` + basic tools: `awk`, `curl`, `jq`... Don't depend on `bash`,
    `python` or other complex scripting stacks.
  - No GUI, minimal interactions via command line.
- Rely on btrfs to make the process safe and reversible:
  - Create top-level snapshots for the current OS subvolumes.
  - Install openSUSE on a new top-level subvolume.
- Get openSUSE rootfs from a minimal container image fetched from
  [registry.opensuse.org](https://registry.opensuse.org).
- Get the openSUSE packages that install the binaries of the current OS, or
  provide a similar functionality, and install them via `chroot`.
  - Get packages installed on the source distribution. E.g., for Fedora/dnf:
    `dnf repoquery --userinstalled`
  - Get binaries installed by these packages. E.g., for Fedora/rpm:
    `rpm -ql ... | grep -E '/usr/s?bin/'`
    - Maintain a list of binaries per distribution that can be ignored.
  - Find openSUSE packages that install these binaries, or provide similar
    functionality. This can be achieved with
    [`cnf`](https://github.com/openSUSE/cnf).
    - Maintain a list of openSUSE packages that can be ignored: legacy,
      deprecated... E.g.: `gnome-bluetooth-1`, `mlocate`...
    - Maintain a hash map whose keys are binaries not shipped by openSUSE, and
      values refer to an openSUSE package that provides a binary with a similar
      functionality. E.g., for Fedora's `toolbox`, install the `distrobox`
      package in openSUSE.
    - If a binary can be installed by more than one package, let the user choose
      an option.
  - Check whether the current system is a server or has a desktop environment
    (gnome, xfce...), and install the appropriate openSUSE pattern in the latter
    case.
- Migrate configuration and data from the current OS: users, network, encrypted
  mount points...
- Install bootloader in ESP, and point EFI BootNext variable to the new openSUSE
  entry. With the next system reboot, openSUSE will then start up.
  - If the user takes no action, its former OS will start up after the next
    system reboot.
  - On the other hand, the user can decide to stay in openSUSE (via
    `geeko-hop --commit`).
    - Set the openSUSE entry first in the EFI BootOrder variable.
    - Keep an entry in the openSUSE bootloader to boot the previous OS using
      their btrfs snapshots that were created early on.

## Supported distributions

From:

- Fedora
- Fedora rawhide

To:

- openSUSE Leap<sup>1</sup>
- openSUSE Tumbleweed

<small>1. Latest version available, 16.1 at the time of writing.</small>

## Supported features

- Architectures: x86_64, aarch64
- Firmware: UEFI
- Bootloader: GRUB
- rootfs:
  - Filesystem: btrfs
  - Encryption: unencrypted or encrypted via password

## Install from OBS

### Fedora

Available repositories: https://download.opensuse.org/repositories/home:/afeijoo:/devel:/fedora/

E.g., for Fedora Rawhide:

- DNF5:

```
$ dnf config-manager addrepo --from-repofile=https://download.opensuse.org/repositories/home:/afeijoo:/devel:/fedora/Fedora_Rawhide/home:afeijoo:devel:fedora.repo
```

- DNF4:

```
$ dnf config-manager --add-repo https://download.opensuse.org/repositories/home:/afeijoo:/devel:/fedora/Fedora_Rawhide/home:afeijoo:devel:fedora.repo
```

Then install normally:

```
$ dnf install geeko-hop
```

## Example: Fedora 45 → openSUSE Leap 16.1

### Start

Run `geeko-hop` as root, it will gather some information from the running
system.

```
a@vm:~$ sudo geeko-hop-to-leap
[I] OS name: Fedora Linux
[I] OS version: 45
[I] System architecture: x86_64
[I] System firmware: UEFI
[I] Secure Boot: enabled
[I] Bootloader: GRUB
[I] ESP device: /dev/vda1
[I] ESP device UUID: 101B-49EE
[I] ESP device PARTUUID: b1c62788-2b7e-44d6-894d-e7c2b4faff65
[I] ESP FSTYPE: vfat
[I] ESP directory: /boot/efi
[I] XBOOTLDR device: no
[I] rootfs device: /dev/vda3
[I] rootfs device UUID: 0adf62d4-52ae-4442-b8a8-eae4cfe72809
[I] rootfs FSTYPE: btrfs
Start hop to openSUSE Leap? [y/N]:
```

### Prepare filesystem layout and working directory

A default Fedora installation using btrfs has the following subvolumes:

```
a@vm:~$ sudo btrfs subvolume list /
ID 256 gen 1646 top level 5 path home
ID 257 gen 1649 top level 5 path root
ID 258 gen 1562 top level 257 path var/lib/machines
```

We need a new top-level subvolume in the root device for our `/geeko_root`
working directory. We will also create snapshots to backup the current rootfs
and other btrfs subvolumes defined in fstab.

```
[I] Start hop to openSUSE Leap
[I] Create temporary directory to mount /dev/vda3 btrfs top-level
[I] Mount /dev/vda3 btrfs top-level in /tmp/tmp.yEr7pRt327
[I] Create snapshot to backup top-level subvolume home
[I] Create snapshot to backup top-level subvolume root
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/var
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/usr/local
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/tmp
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/srv
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/root
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/opt
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/.snapshots
[I] Create btrfs subvolume in /tmp/tmp.yEr7pRt327/geeko_root/home
[I] Create /geeko_root directory
[I] Create /geeko_root/mnt/data directory
[I] Mount btrfs subvolume /geeko_root on the /geeko_root directory
[I] Mount btrfs subvolume /geeko_root/var on the /geeko_root/var directory
[I] Mount btrfs subvolume /geeko_root/usr/local on the /geeko_root/usr/local directory
[I] Mount btrfs subvolume /geeko_root/tmp on the /geeko_root/tmp directory
[I] Mount btrfs subvolume /geeko_root/srv on the /geeko_root/srv directory
[I] Mount btrfs subvolume /geeko_root/root on the /geeko_root/root directory
[I] Mount btrfs subvolume /geeko_root/opt on the /geeko_root/opt directory
[I] Mount btrfs subvolume /geeko_root/.snapshots on the /geeko_root/.snapshots directory
[I] Mount btrfs subvolume /geeko_root/home on the /geeko_root/home directory
```

The classic openSUSE btrfs subvolumes are under the new `geeko_root` top-level
subvolume, which is mounted in `/geeko_root`.

```
a@vm:~$ sudo btrfs subvolume list /
ID 256 gen 1655 top level 5 path home
ID 257 gen 1675 top level 5 path root
ID 258 gen 1562 top level 257 path var/lib/machines
ID 293 gen 1674 top level 5 path geeko_backup_home
ID 294 gen 1674 top level 5 path geeko_backup_root
ID 295 gen 1676 top level 5 path geeko_root
ID 296 gen 1676 top level 295 path geeko_root/var
ID 297 gen 1675 top level 295 path geeko_root/usr/local
ID 298 gen 1675 top level 295 path geeko_root/tmp
ID 299 gen 1675 top level 295 path geeko_root/srv
ID 300 gen 1675 top level 295 path geeko_root/root
ID 301 gen 1675 top level 295 path geeko_root/opt
ID 302 gen 1675 top level 295 path geeko_root/.snapshots
ID 303 gen 1675 top level 295 path geeko_root/home
a@vm:~$ sudo lsblk
NAME   MAJ:MIN RM   SIZE RO TYPE MOUNTPOINTS
sr0     11:0    1  1024M  1 rom
zram0  251:0    0   3.8G  0 disk [SWAP]
vda    253:0    0    20G  0 disk 
├─vda1 253:1    0   600M  0 part /geeko_root/boot/efi
│                                /boot/efi
├─vda2 253:2    0     2G  0 part /boot
└─vda3 253:3    0  17.4G  0 part /geeko_root/home
                                 /geeko_root/.snapshots
                                 /geeko_root/opt
                                 /geeko_root/root
                                 /geeko_root/srv
                                 /geeko_root/tmp
                                 /geeko_root/usr/local
                                 /geeko_root/var
                                 /geeko_root
                                 /home
                                 /
vdb    253:16   0 102.4M  0 disk 
└─vdb1 253:17   0 101.4M  0 part /mnt/data
```

### Fetch rootfs from the openSUSE Container Registry

No `podman` dependency or similar: simply `curl` and `jq`.

```
[I] Fetch manifests for amd64
[I] Fetch image manifest (sha256:c80ba3dd3607392667b835e7f5b83f505aa23c4542b51493752a6d955d5f0f1c)
[I] Download base rootfs
######################################################################### 100.0%
[I] Extract base rootfs to /geeko_root
```

```
a@vm:~$ ls /geeko_root
bin  boot  dev  etc  home  lib  lib64  mnt  opt  proc  root  run  sbin  srv  sys  tmp  usr  var
a@vm:~$ cat /geeko_root/etc/os-release
NAME="openSUSE Leap"
VERSION="16.1"
ID="opensuse-leap"
ID_LIKE="suse opensuse"
VERSION_ID="16.1"
PRETTY_NAME="openSUSE Leap 16.1"
ANSI_COLOR="0;32"
CPE_NAME="cpe:/o:opensuse:leap:16.1"
BUG_REPORT_URL="https://bugs.opensuse.org"
HOME_URL="https://www.opensuse.org/"
DOCUMENTATION_URL="https://en.opensuse.org/Portal:Leap"
LOGO="distributor-logo-Leap"
```

### Migrate system configuration

Basic and most important: filesystems (fstab, crypttab...), users and network.

```
[I] Generate /etc/fstab with btrfs subvolumes for openSUSE Leap
[I] Migrate mounts from /etc/fstab
[I] UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809 -> /home (btrfs)
[I] UUID=a5a2281c-feb8-4620-af90-9ec226f287ba -> /mnt/data (ext4)
[I] Verified syntax of /geeko_root/etc/fstab
[I] Migrate device mapper configuration
[I] Copy /etc/crypttab
[I] Root account locked or has no password, skipping migration
[I] Copy /root/.
[I] Migrate users: a b c 
[I] Migrate wpa_supplicant configuration
[I] Copy /etc/wpa_supplicant/wpa_supplicant.conf
[I] Migrate DNS configuration
[I] Copy /etc/resolv.conf
[I] Merge /etc/hosts
[I] Migrate OpenVPN profiles and keys
[I] Migrate SSH host keys
[I] Copy /etc/ssh/ssh_host_ecdsa_key
[I] Copy /etc/ssh/ssh_host_ecdsa_key.pub
[I] Copy /etc/ssh/ssh_host_ed25519_key
[I] Copy /etc/ssh/ssh_host_ed25519_key.pub
[I] Copy /etc/ssh/ssh_host_rsa_key
[I] Copy /etc/ssh/ssh_host_rsa_key.pub
[I] Migrate SSH server configuration drop-ins
[I] Copy /etc/ssh/sshd_config.d/40-redhat-crypto-policies.conf
[I] Copy /etc/ssh/sshd_config.d/50-redhat.conf
[I] Migrate SSH client configuration drop-ins
[I] Copy /etc/ssh/ssh_config.d/20-systemd-ssh-proxy.conf
[I] Copy /etc/ssh/ssh_config.d/30-libvirt-ssh-proxy.conf
[I] Copy /etc/ssh/ssh_config.d/50-redhat.conf
[I] Migrate hostname, location and console keyboard configuration
[I] Copy /etc/hostname
[I] Copy /etc/localtime
[I] Copy /etc/locale.conf
[I] Copy /etc/vconsole.conf
[I] Migrate Bluetooth pairings
[I] Copy /var/lib/bluetooth
[I] Migrate libvirt definitions
[I] Copy /etc/libvirt
You can review and modify configuration in /geeko_root/etc. Confirm to continue [y/N]:
```

As indicated, this configuration can be reviewed in `/geeko_root/etc`. E.g.:

```
a@vm:~$ cat /etc/fstab

#
# /etc/fstab
# Created by anaconda on Tue Dec  1 09:21:18 2026
#
# Accessible filesystems, by reference, are maintained under '/dev/disk/'.
# See man pages fstab(5), findfs(8), mount(8) and/or blkid(8) for more info.
#
# After editing this file, run 'systemctl daemon-reload' to update systemd
# units generated from this file.
#
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809 / btrfs subvol=root,compress=zstd:1 0 0
UUID=6479139d-9b2b-4324-9da6-d00f3dd8d343 /boot ext4 defaults 1 2
UUID=101B-49EE /boot/efi vfat umask=0077,shortname=winnt 0 2
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809 /home btrfs subvol=home,compress=zstd:1 0 0
UUID=a5a2281c-feb8-4620-af90-9ec226f287ba /mnt/data ext4 defaults 0 0

a@vm:~$ cat /geeko_root/etc/fstab
# Generated by geeko-hop
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /  btrfs  defaults,subvol=/geeko_root  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /var  btrfs  subvol=/geeko_root/var  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /usr/local  btrfs  subvol=/geeko_root/usr/local  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /tmp  btrfs  subvol=/geeko_root/tmp  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /srv  btrfs  subvol=/geeko_root/srv  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /root  btrfs  subvol=/geeko_root/root  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /opt  btrfs  subvol=/geeko_root/opt  0  0
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /.snapshots  btrfs  subvol=/geeko_root/.snapshots  0  0
UUID=101B-49EE  /boot/efi  vfat  utf8,dmask=0077,noexec,nodev,nosuid,nosymfollow  0  2
UUID=0adf62d4-52ae-4442-b8a8-eae4cfe72809  /home  btrfs  subvol=/geeko_root/home,compress=zstd:1  0  0
UUID=a5a2281c-feb8-4620-af90-9ec226f287ba  /mnt/data  ext4  defaults  0  0
```

### Install packages

For each installed binary, find the openSUSE package which installs it (and
more actions, as describe above).

```
[I] Refresh openSUSE Leap repositories
[I] Get binaries installed in Fedora Linux
[I] Find packages that provide these binaries in openSUSE Leap
...
[W] No packages were found that provide 'VBoxClient-all'
Binaries whose matching packages were not found will not be installed. Confirm to continue [y/N]:

[I] Install packages in /geeko_root
```

`zypper` is called via `chroot`, so by using `chroot` an user could check what
packages were installed, or install more if something is missing.

```
a@vm:~$ rpm -q systemd
systemd-262-3.fc45.x86_64
a@vm:~$ sudo chroot /geeko_root rpm -q systemd
systemd-257.13-160100.3.5.x86_64
a@vm:~$ sudo chroot /geeko_root zypper se --installed-only patterns-
Loading repository data...
Reading installed packages...

S  | Name                        | Summary                              | Type
---+-----------------------------+--------------------------------------+--------
i  | patterns-base-base          | Base System                          | package
i  | patterns-base-basesystem    | Base System (alias pattern for base) | package
i+ | patterns-base-enhanced_base | Enhanced Base System                 | package
i+ | patterns-base-minimal_base  | Minimal Appliance Base               | package
i+ | patterns-base-selinux       | SELinux Support                      | package
i+ | patterns-fonts-fonts        | Fonts                                | package
i+ | patterns-fonts-fonts_opt    | Fonts (Extra)                        | package
i+ | patterns-gnome-gnome        | GNOME Desktop Environment (Wayland)  | package
i  | patterns-gnome-gnome_basic  | GNOME Desktop Environment (Basic)    | package
i  | patterns-gnome-gnome_basis  | GNOME Base System                    | package
```

Also, some actions have to be performed after the packages are installed: apply
systemd presets, enable specific systemd units...

```
[I] Enable NetworkManager.service
[I] Enable systemd-resolved.service
[I] Enable bluetooth.service
[I] Grant wheel/sudo access to a
[I] Copy /usr/sbin/geeko-hop-to-leap
[I] Copy /usr/lib/geeko-hop/.
You can review and modify post-install actions performed in /geeko_root. Confirm to continue [y/N]:
```

As before, these actions can be reviewed or modified via `chroot`.

```
a@vm:~$ systemctl is-enabled sshd.service
disabled
a@vm:~$ sudo chroot /geeko_root systemctl is-enabled sshd.service
disabled
a@vm:~$ sudo chroot /geeko_root systemctl enable sshd.service
Created symlink '/etc/systemd/system/multi-user.target.wants/sshd.service' → '/usr/lib/systemd/system/sshd.service'.
```

### Migrate data

In an ideal world, directories containing large amounts of data (homes,
databases, vms, containers...) are mounted on external devices. But if that is
not the case, we have to migrate their content.

```
[I] Migrate /home/a data
[I] Copy /home/a/.
[I] Migrate /home/b data
[I] Copy /home/b/.
[I] Migrate /home/c data
[I] Copy /home/c/.
You can review and modify data in /geeko_root/home. Confirm to continue [y/N]: y
[I] Migrate /var/lib/libvirt data
[I] Copy /var/lib/libvirt/.
[I] Set user/group for /var/lib/libvirt/qemu in openSUSE Leap
You can review and modify data from libvirt in /geeko_root/var/lib/. Confirm to continue [y/N]: y
```

### Migrate local applications

Not decided yet what to do with `/opt` and `/usr/local`.

### Install bootloader

Install bootloader in the ESP, configure it, and point BootNext EFI variable to
the new installed entry.

```
[I] Get BootOrder EFI variable
[I] Install grub2-x86_64-efi in /geeko_root
[I] Configure default kernel command line options in /etc/default/grub
[I] Configure SELinux in /etc/default/grub
[I] Install GRUB in /boot/efi/EFI/opensuse/
[I] Generate grub.cfg
[I] Get identifier of openSUSE Leap boot entry
[I] Restore previous value in BootOrder EFI variable
[I] Set BootNext EFI variable to boot openSUSE Leap
```

The result of this process can be verified by checking the ESP and `efibootmgr`.

```
a@vm:~$ sudo ls -l /geeko_root/boot/efi/EFI/opensuse
total 4580
-rwx------. 1 root root      58 Dec  1 15:02 boot.csv
-rwx------. 1 root root     148 Dec  1 15:02 grub.cfg
-rwx------. 1 root root 2349040 Dec  1 15:02 grub.efi
-rwx------. 1 root root  360448 Dec  1 15:02 grubx64.efi
-rwx------. 1 root root  924024 Dec  1 15:02 MokManager.efi
-rwx------. 1 root root 1042192 Dec  1 15:02 shim.efi
a@vm:~$ sudo efibootmgr
BootNext: 0001
BootCurrent: 0003
Timeout: 0 seconds
BootOrder: 0003,0002,0000
Boot0000* UiApp	FvVol(7cb8bdc9-f8eb-4f34-aaea-3ee4af6516a1)/FvFile(462caa21-7614-4503-836e-8ab6f4662331)
Boot0001* opensuse-secureboot	HD(1,GPT,b1c62788-2b7e-44d6-894d-e7c2b4faff65,0x800,0x12c000)/\EFI\opensuse\shim.efi
Boot0002* UEFI Misc Device	PciRoot(0x0)/Pci(0x2,0x4)/Pci(0x0,0x0){auto_created_boot_option}
Boot0003* Fedora	HD(1,GPT,b1c62788-2b7e-44d6-894d-e7c2b4faff65,0x800,0x12c000)/\EFI\fedora\shimx64.efi
```

The bootloader configuration can also be modified manually if needed.

```
a@vm:~$ grep -v -E ^\s*($|#) /geeko_root/etc/default/grub
GRUB_DEFAULT=0
GRUB_HIDDEN_TIMEOUT=0
GRUB_HIDDEN_TIMEOUT_QUIET=true
GRUB_TIMEOUT=10
GRUB_CMDLINE_LINUX_DEFAULT=" preempt=full mitigations=auto security=selinux selinux=1 enforcing=0"
GRUB_CMDLINE_LINUX=""
GRUB_BACKGROUND=
GRUB_THEME=/boot/grub2/themes/openSUSE/theme.txt

a@vm:~$ sudo chroot /geeko_root grub2-mkconfig -o /boot/grub2/grub.cfg
Generating grub configuration file ...
Found theme: /boot/grub2/themes/openSUSE/theme.txt
Found linux image: /boot/vmlinuz-6.12.0-160100.9-default
Found initrd image: /boot/initrd-6.12.0-160100.9-default
Warning: os-prober will not be executed to detect other bootable partitions.
Systems on them will not be added to the GRUB boot configuration.
Check GRUB_DISABLE_OS_PROBER documentation entry.
Adding boot menu entry for UEFI Firmware Settings ...
done
```

At this point, everything is ready to restart and boot up the new OS.

```
The system will now restart and boot into openSUSE Leap. Confirm to continue [y/N]:
```

### Commit changes

Use the `--commit` option to set openSUSE Leap 16.1 as the new default OS.

```
a@vm:~> sudo geeko-hop --commit
This action will set openSUSE Leap 16.1 as the new default OS. Confirm to continue [y/N]: y
[I] Generate boot entry in GRUB for Fedora Linux 45 (Workstation Edition)
[I] Copy /etc/grub.d/40_custom
[I] Install packages required for Snapper
...
[I] Create Snapper configuration
[I] Configure /etc/fstab
[I] Copy /etc/fstab
[I] Verified syntax of /etc/fstab
[I] Configure SUSE_BTRFS_SNAPSHOT_BOOTING in /etc/default/grub
[I] Copy /etc/default/grub
[I] Create read-only base snapshot
[I] Create read-write root snapshot
[I] Get btrfs id of root snapshot /.snapshots/2/snapshot
[I] Set /.snapshots/2/snapshot with id 365 as default btrfs subvolume
...
[I] Get BootOrder EFI variable
[I] Set openSUSE Leap boot entry 0001 first in BootNext EFI variable
The system will now restart. Confirm to continue [y/N]:
```

Basically, it will create a boot entry in GRUB for Fedora Linux 45, set up
[`snapper`](https://github.com/openSUSE/snapper), and set openSUSE Leap first in
the BootOrder EFI variable.

<img width="1280" height="800" alt="commit" src="https://github.com/user-attachments/assets/19e24154-0058-4057-85a8-d82fc4da5545" />

## Acknowledgments

♥ SUSE Hack Week 26
