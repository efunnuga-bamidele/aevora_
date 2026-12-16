# Nightly backups (restic)

Novrin Server backs up your apps every night with [restic](https://restic.net): encrypted,
deduplicated snapshots on a USB drive, on another machine on your tailnet, or both.

## What is backed up

- `/var/lib/novrin-server`: every app's data, settings and generated secrets.
- `/etc/novrin-server` and `/etc/containers/systemd`: your choices (which apps are on, pins, devices).
- Supabase's `db-config` volume, when Supabase has been set up.
- Database dumps, made just before each backup for the apps that are running, in
  `/var/lib/novrin-server/backup-dumps/`: PostgreSQL, MariaDB, MongoDB, Immich's database,
  Supabase's database and Forgejo (`forgejo dump`).

Left out, because the apps rebuild them or the dumps cover them: Immich thumbnails and encoded
video, Jellyfin's cache and transcodes, Nextcloud previews, any `cache` folder, and the databases'
raw data folders. The full list is `/usr/share/novrin-server/config/backups/excludes`.

## Schedule and retention

- Every night at 03:00 (up to 15 minutes later; a missed night runs at the next boot).
- Kept: the last 7 daily, 4 weekly and 6 monthly snapshots. Older ones are pruned.
- On Sundays the repository is also checked (`restic check`).
- A failed backup sends an alert through ntfy. So does a backup that is more than 2 days old,
  checked every day at 12:00 (for example when the USB drive has stayed unplugged).

## Targets

Use one or both.

- **A USB drive.** It is used as it is: Novrin never formats, wipes or partitions a drive. Its
  filesystem must be one restic can write to: ext4, xfs, btrfs, exFAT, FAT (vfat) or NTFS. It is
  mounted at `/var/mnt/novrin-backup` only while a backup runs (a systemd mount unit; `/etc/fstab`
  is not touched). A night when the drive is not plugged in is skipped, with an alert.
- **Another machine on your tailnet**, either a [rest-server](https://github.com/restic/rest-server)
  (`rest <url>`) or any machine you can reach by SSH (`sftp <user@host:/path>`).

## Set it up

1. Plug in the drive and list it: `sudo novrin-server backup setup usb`
2. Use its filesystem's UUID: `sudo novrin-server backup setup usb <UUID>`
3. And/or a tailnet target:
   - `sudo novrin-server backup setup rest http://<machine>:8000/novrin`. If the rest-server has a
     login, it asks for the user name and password (leave the user name empty when it has none);
     piped in, they are the first two lines of stdin. Never put them in the URL: a URL with
     `user:password@` is refused, because a command line is visible to other programs and logged by
     pkexec. They are kept in `/var/lib/novrin-server/secrets/backups.env` (0600) and given to restic
     through its environment (`RESTIC_REST_USERNAME`, `RESTIC_REST_PASSWORD`, restic 0.17 or later).
   - `sudo novrin-server backup setup sftp <user>@<machine>:/srv/backups/novrin`. This prints the
     server's SSH key: add it to `~/.ssh/authorized_keys` of that user on the other machine, then
     run the same command again.
4. Check it: `sudo novrin-server backup status`. Back up now: `sudo novrin-server backup now`.

Setup makes the restic repository when there is none and switches the nightly timers on
(`novrin-server enable backups` does the same once a target is set up; `disable backups` stops them).

## Keep the password

The first setup makes the repository password and shows it once. **Keep a copy of this password
somewhere safe (password manager): without it the backups can't be read**, by you or anyone. If
the server's disk dies, the password dies with it unless you kept a copy. See it again with
`sudo novrin-server secret backups`.

## Restore

Always do a dry run first: it lists what would come back and where, and changes nothing.

    sudo novrin-server restore nextcloud                    # from the latest snapshot
    sudo novrin-server restore nextcloud --snapshot 1a2b3c4d # an older one (IDs: backup status)

Then restore for real:

    sudo novrin-server restore nextcloud --yes

This stops the app, moves its current folder aside to
`/var/lib/novrin-server/nextcloud.before-restore-<date>` (never deleted: remove it yourself once
you are happy), restores the folder and starts the app again. For a database app (postgres,
mariadb, mongodb, immich, supabase) it also restores the database dump and prints the command to
load it; it does not load it for you. The current dump in `/var/lib/novrin-server/backup-dumps/` is
moved aside the same way first (`<dump>.before-restore-<date>`). A snapshot that has nothing in the
app's folder is refused, and nothing is stopped or moved.

## What this protects against

Losing the server's disk, a bad update, a mistaken delete, and ransomware on the server. A copy
that stays plugged into the server can be lost with it (fire, theft, a power surge, ransomware that
reaches the drive), so keep one copy off the machine: unplug the USB drive between backups or
rotate two drives, or back up over the tailnet to a machine somewhere else.
