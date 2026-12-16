# Forgejo: your own Git server

Forgejo is a self-hosted Git forge (repositories, issues, pull requests, a container registry and
CI). Turn it on with `novrin-server enable forgejo`; it is then at `https://<server>.local:8410/`
(and on your Tailscale name, same port). Memory: about 150-300 MB.

Its data is `/var/lib/novrin-server/forgejo` (repositories, the SQLite database `gitea/forgejo.db`,
the registry's blobs). Settings are rewritten on every start from
`/var/lib/novrin-server/forgejo.env`; `SECRET_KEY` and `INTERNAL_TOKEN` are generated once in
`/var/lib/novrin-server/secrets/forgejo.env` and never change.

## The first admin

Sign-ups are off, so nobody else can make an account. Make yours once Forgejo is up:

    sudo podman exec -u 1000 novrin-forgejo forgejo admin user create --admin \
        --username <you> --email <you@example.com> --random-password

It prints a random password; log in and change it (Settings, Account). Add more people the same
way without `--admin`, or from Site administration, User accounts.

## Cloning over SSH

Forgejo runs its own SSH server on port 2222 (not the machine's sshd). Add your public key under
Settings, SSH / GPG keys, then:

    git clone ssh://git@<server>.local:2222/<user>/<repo>.git

No firewall change is needed: Novrin Shield's home zone allows ports 1025-65535 on the LAN, and
Tailscale is a trusted interface. On a public or untrusted network, 2222 stays closed.

## The container registry

Every user and organisation has a registry at `<server>.local:8410`:

    podman login <server>.local:8410
    podman push <image> <server>.local:8410/<user>/<image>:<tag>

Log in with your Forgejo user and an access token (Settings, Applications) with the package scope.
The address uses Caddy's own certificate authority: trust it first (`novrin-server ca` shows how),
or point podman at it with `--cert-dir` / `--tls-verify` for that registry. Over Tailscale with
`novrin-server remote on`, the `*.ts.net` name has a real certificate.

## Mirrors to and from GitHub

- **Pull mirror** (keep a copy of a GitHub repository): New migration, GitHub, tick "This
  repository will be a mirror". For a private repository, paste a GitHub token in that form.
- **Push mirror** (publish your repository to GitHub): the repository's Settings, Mirror settings,
  Push mirror: the GitHub URL, your GitHub user and a token with write access to that repository.

Tokens are typed by you in the web UI and stored by Forgejo; nothing in Novrin Server holds them.

## Backups

`novrin-server backup` runs `forgejo dump` every night while Forgejo is on (see backups.md): one
archive with the database, the repositories and the settings.

## CI jobs: the Forgejo Runner (optional, off)

`novrin-server enable forgejorunner` (about 100 MB idle) turns Forgejo on too, then prepares the
system user `novrin-runner`: a subuid/subgid range, lingering, and its own rootless Podman socket.
Register it once with a token from Site administration, Actions, Runners, Create new runner:

    sudo novrin-server forgejo runner-register

The token is typed at a hidden prompt and passed to the runner on its standard input, never on a
command line. The runner reaches Forgejo on `127.0.0.1:13010` (same machine, no TLS needed on
loopback); its jobs run in `node:20-bookworm` containers (label `docker`) and reach Forgejo by its
HTTPS name, trusting Caddy's certificate for that address only.

**Risk:** a job runs code from your repositories, and whatever those repositories pull in, with
access to `novrin-runner`'s containers and to your network. It is not root, but treat it as code
running on your server: register the runner only for repositories you trust, and never let it run
workflows from forks or other people's pull requests.
