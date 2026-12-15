# Git a home server

Push to Forgejo and its runner applies `compose.yaml`, then waits for healthy services.
The server hosts its own Git, CI, updates and encrypted backups.

## Start

Use a dedicated Linux machine with Git, Docker Engine and the Compose plugin.
Leave ports 80 and 443 free. Mount a backup disk at `/srv/backup` first.
Without a mount, the backups share the server's disk.

```sh
git clone https://github.com/splch/git-a-home-server.git
cd git-a-home-server
./bootstrap.sh
```

Save both printed passwords off the server. Sign in to [Forgejo](http://git.localhost)
with your Linux username and the generated password. Watch the first deploy
under Actions, then open [the example site](http://hello.localhost).

Bootstrap creates a private `home-server` repository and sets the local
branch to track its `master` through the `home` remote. The original remote
stays available as `origin`. Edit, commit and run `git push`. To undo a change,
`git revert` it and push again.

**Trust repository writers as root.** This repository's runner mounts the host
Docker socket, including for pull request tests. Keep registration closed.
The disposable project isolates test data, not untrusted code.

## Customize

- **Services.** Copy `hello` and its Caddy site in [compose.yaml](compose.yaml).
  Give each service a health check and keep state in named volumes.
- **Access.** The default HTTP names work on the server. For remote access use
  a VPN and private DNS. With public DNS, replace `localhost`, remove `http://`
  from Caddy sites and set Forgejo's `ROOT_URL` to HTTPS. Update the Git remote too.
- **Secrets.** Add them in Forgejo under Settings → Actions → Secrets.
  Pass each to [deploy](.forgejo/workflows/deploy.yml) via `env` and reference
  it in Compose. Manual `docker compose up` can replace secrets with empty values.
  To repair CI, start only `docker compose up -d --wait forgejo runner caddy`.
- **Tests.** [Pull requests](.forgejo/workflows/test.yml) boot a separate project
  with [ports removed](compose.test.yaml). Exclude any new host mounts or devices
  from that copy. [Renovate](renovate.json) proposes updates nightly. Stable
  minor and patch updates can merge after the required test passes.
- **Maintenance.** [Nightly jobs](.forgejo/workflows/cron.yml) copy the volumes,
  pause services for a final pass, check the backup and prune unused Docker
  resources older than a week. Add scheduled work there.

## Restore

On a fresh Docker host, mount the backup at `/srv/backup`. From a clone with
the same Compose project name, run:

```sh
./bootstrap.sh restore
```

Enter the backup password when Restic asks. This restores all Docker volumes
from the latest paused snapshot and starts Forgejo, Caddy and the runner.
Run **deploy** in Forgejo Actions to start the remaining services with their
secrets, or wait for the nightly deploy. The backed-up run may appear active
until Forgejo times it out.

This assumes Docker's default `/var/lib/docker/volumes` directory. Bind mounts
and off-site copies are separate. For an existing installation named `home`,
keep `name: home` in Compose and take a new backup before using this restore command.
