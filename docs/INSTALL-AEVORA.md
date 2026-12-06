# Installing Aevora on a spare drive

This puts Aevora on its own drive and leaves Windows exactly as it is. You choose which
system starts from your computer's boot menu, so nothing changes Windows' own start-up.

## Before you start

- A spare internal drive (or a fast external SSD), **with nothing on it you need**. The
  installer erases whatever drive you pick, so check the drive's size and name carefully.
- A USB stick of 8 GB or more (it will be erased).
- Your Windows BitLocker recovery key, saved somewhere safe. Firmware changes can make
  Windows ask for it.
- Back up anything important. This is good practice before any install.

> **Warning: do not use an installer built before the disk guard.** An ISO made by the earlier
> `tools/build-installer.sh` (before `tools/installer-config.sh` gave it a kickstart) erases
> **every disk** in the computer without asking. Delete any such ISO and rewrite the stick.
> The guarded installer is not ready yet either: it still needs one check inside the real
> installer in a VM (see FIXES.md, Installer).

## 1. Build the installer (once per release)

In WSL (FedoraLinux-44), as root, after the image build has passed:

```bash
cd "/mnt/c/Users/efunn/Documents/Project OS/.worktrees/claude-phase3"
bash tools/build-installer.sh            # uses localhost/aevora:dev
```

It writes `/root/aevora-installer/output/bootiso/install.iso` and a `.sha256` file
beside it. Copy both to Windows, for example:

```bash
cp /root/aevora-installer/output/bootiso/install.iso* /mnt/c/Users/efunn/Downloads/
```

## 2. Write the USB stick

On Windows, use **Fedora Media Writer** (choose "Select .iso file") or **Rufus** (DD
mode). Pick the USB stick, never a disk.

## 3. Start the installer

1. Plug in the USB stick and restart.
2. Open the boot menu (usually **F12**, **F11**, **F8** or **Esc** as the logo shows; on
   many laptops it is F12).
3. Choose the USB stick (the UEFI entry).
   - If it refuses to start, Secure Boot may be blocking it. In the firmware settings,
     either allow third-party UEFI certificates or turn Secure Boot off for the install.

## 4. In the installer

1. Choose your language and keyboard (English (UK), UK keyboard).
2. **Installation destination**: tick **only the spare drive**. Check its size and name
   against what you expect. Leave the Windows drive unticked.
3. Choose automatic partitioning on that drive (it uses Btrfs), and let it reclaim the
   space if the drive has old partitions.
4. Start the installation. When it finishes, remove the USB stick and restart.

## 5. First start

Aevora's setup asks for your name, account and password, then opens the desktop.

To start Windows instead, use the boot menu key again and pick **Windows Boot Manager**.
To make one of them the default, set the boot order in the firmware settings.

## Updates

Aevora changes only when you rebuild it. Until the image is published to a registry, the
installed system cannot download updates by itself. The update route (a private image on
GitHub's container registry, then `sudo bootc switch` once) is the next step after install.

## If something goes wrong

- **The installer does not see the spare drive**: in the firmware settings, set the
  storage mode to AHCI if it says RAID/RST. This can stop Windows booting, so change it
  back if you are unsure, and ask before going further.
- **Windows asks for the BitLocker key**: enter the recovery key from your backup. This
  happens after firmware changes and is expected.
- **Aevora does not appear in the boot menu**: the USB stick was probably started in
  legacy (non-UEFI) mode. Start it again from its UEFI entry.
