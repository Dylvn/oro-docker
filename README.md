# Oro Docker

A [Docker](https://www.docker.com/)-based installer and runtime for the [Oro](https://www.oroinc.com/) applications,
with [FrankenPHP](https://frankenphp.dev) and [Caddy](https://caddyserver.com/) inside!

## Getting Started

### Linux / Docker

1. If not already done, [install Docker Compose](https://docs.docker.com/compose/install/) (v2.29+; 2.21 and 2.24 reject this setup)
2. Copy a version preset: `cp .env.51 .env` (or `.env.60` / `.env.61` / `.env.70` for OroCommerce 6.0 / 6.1 / 7.0)
3. Run `make oro-services` to fetch the services and the PHP and Node versions of that Oro version (see
   [Oro's services](#oros-services) and [Supported Versions](#supported-versions))
4. Run `docker compose build --pull --no-cache` to build fresh images
5. Run `docker compose up --wait` to start the project (bootstraps OroCommerce on first run)
6. Run `docker compose exec php php bin/console oro:install --application-url='https://localhost'` to install OroCommerce
7. Open `https://localhost` in your favorite web browser and [accept the auto-generated TLS certificate](https://stackoverflow.com/a/15076602/1352334)
8. Run `docker compose down --remove-orphans` to stop the Docker containers.

`make build`, `make up` and `make start` fetch the services themselves when they are missing, and again
when a fetch input in `.env` changes (Oro version, package, repository); `make down`
only fetches when a file of `oro-services/` is missing, so it works offline once `oro-services/` holds Oro's compose
file and `versions.yaml` (a checkout fetched before `versions.yaml` existed needs one fetch, online).
Plain `docker compose` commands need `oro-services/` (Oro's compose file and `versions.yaml`) to exist: if you
deleted it, run `make oro-services` first, even to stop the stack. The Dev Container runs the same check when it opens (a `.env` is needed).
`oro-services/` is not ignored by Git: commit it with your project or ignore it, as you prefer (a committed copy also
gets `versions.yaml` and a changed `.oro-services` marker at the next fetch).

### Native mode (Symfony CLI on the host)

On macOS, Oro's pages load several times faster when PHP runs on your machine through the Symfony CLI, with only
Oro's services in Docker (`make services-up`). [docs/native.md](docs/native.md) gives the steps.

## Oro's Services

The template defines only the FrankenPHP `php` service. The database, Redis, the mail catcher and
Gotenberg come from the `docker-compose.yml` that the Oro application ships for its version, so they
change with Oro (for example `oroinc/pgsql` up to 6.1, the official `postgres` image from 7.0):

- `make oro-services` fetches that file for the preset in `.env` into `oro-services/` (from the Oro
  Composer package, in a throwaway `composer:2` container; it needs network access).
- The same fetch reads the application's `.php-version` and `.nvmrc` and writes `oro-services/versions.yaml`: the
  PHP and Node versions the `php` image is built with (see [Supported Versions](#supported-versions)).
- `compose.yaml` includes it (`ORO_COMPOSE_FILE`, default `oro-services/docker-compose.yml`) and points
  `php` at Oro's service names: `pgsql`, `redis`, `mailcatcher`, `gotenberg`.
- The fetch reads `ORO_VERSION`, `ORO_PACKAGE` and `ORO_REPOSITORY` from plain `KEY=value` lines of `.env` (no
  `export`, no comment on the same line); a variable exported in the shell wins.
- Doctrine's `serverVersion` is `13.7` in `compose.yaml`, the value Oro's own `.env-app` uses whatever PostgreSQL
  version its compose file runs.
- To switch Oro's services to another preset: `docker compose down -v` (a PostgreSQL data volume
  cannot move to another major version; this deletes the dev database), `cp .env.<preset> .env`, then
  `make oro-services` (or `make up`, which fetches again because a fetch input changed). Native mode
  then needs the steps of [docs/native.md](docs/native.md) again. The full Docker stack also needs a fresh checkout, since the first
  start installs the Oro version into it, and `make build` for the PHP image of the new preset.
- Host ports of Oro's services are random, as in Oro's file: `docker compose port pgsql 5432`,
  `docker compose port mailcatcher 1080` (web UI), and so on.
- For Oro up to 6.1, every `docker compose` command warns that the attribute `version` is obsolete:
  that line is in Oro's own file and is harmless.
- `make` always fetches into `oro-services/`. `ORO_COMPOSE_FILE` and `ORO_VERSIONS_FILE` (default
  `oro-services/versions.yaml`) point the stack at another copy: set them together, to the
  two files of one fetch, or the stack mixes one Oro version's services with another's PHP and Node. You then fetch
  that copy yourself with `sh frankenphp/oro-services.sh .env <dir>`. The fetch never replaces an `oro-services/`
  it did not write (no `.oro-services` marker): `make` and the Dev Container stop there until you remove it or
  point these two variables at your copy.

## Supported Versions

| Version         | PHP (`.php-version`) | Node (`.nvmrc`)                                                       | PostgreSQL (from Oro's file)     | Preset    |
| --------------- | -------------------- | --------------------------------------------------------------------- | -------------------------------- | --------- |
| OroCommerce 5.1 | 8.2                  | 18.18, set by the preset (`.nvmrc` says 18; Oro 5.1 requires npm <10) | 13.7                             | `.env.51` |
| OroCommerce 6.0 | 8.3                  | 20                                                                    | 13.7                             | `.env.60` |
| OroCommerce 6.1 | 8.4                  | 22                                                                    | 17.4                             | `.env.61` |
| OroCommerce 7.0 | 8.5                  | 24                                                                    | 18.3 (official `postgres` image) | `.env.70` |

Copy the preset to `.env` before building: `cp .env.61 .env`

The CI checks 6.0, 6.1 and 7.0. A fresh 5.1 install now fails: npm picks dependency releases that need Node 20,
while Oro 5.1 requires Node 18. Existing 5.1 projects, which have their `package-lock.json`, are not affected.

The PHP and Node versions come from the Oro application itself: `make oro-services` reads its `.php-version` and
`.nvmrc` at the preset's `ORO_VERSION` and writes them to `oro-services/versions.yaml`, which `compose.yaml` extends.
To build with other versions, set them in `.env` (or export them): `PHP_VERSION=8.4`, `NODE_VERSION=22`. A value
there always wins, as the 5.1 preset's `NODE_VERSION=18.18` does.

The images include pnpm, pinned in the Dockerfile's `node` stage: Oro 7.x calls it instead of npm.
`dev-master` (Oro 7.1 development) is not supported yet.

> [!IMPORTANT]
> **Upgrading an existing setup:** re-copy the preset, run `make oro-services`, then
> `docker compose down --remove-orphans`: it also removes the old `database` container, which keeps
> running otherwise.
>
> - PHP and Node now come from the application (`oro-services/versions.yaml`), not from the presets: run
>   `make oro-services` (or any `make` target that builds or starts the stack, which fetches again by itself), since
>   plain `docker compose` commands fail until that file exists. `PHP_VERSION` / `NODE_VERSION` lines left in your
>   `.env` still win; re-copy the preset to follow the application.
> - The services now come from Oro's own compose file. The database service is `pgsql` and its
>   volume is `postgres`, so the dev database starts empty. The old `database_data` volume is left in
>   place: dump it first if you need it, then remove it with `docker volume rm <project>_database_data`.
> - PostgreSQL is now what Oro ships: 13.7 for 5.1 (it was 15.3) and for 6.0 (it was 16.15), 17.4 for
>   6.1, and the official `postgres:18.3` image for 7.0 (it was `oroinc/pgsql:17.11`).
> - `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `POSTGRES_CHARSET`, `POSTGRES_IMAGE`,
>   `REDIS_HOST`, `REDIS_PORT` and `ORO_GOTENBERG_DSN` are no longer used: Oro's file fixes the images,
>   service names and credentials (the Gotenberg URL is `ORO_PDF_GENERATOR_GOTENBERG_API_URL`).
> - The fixed host ports of the old `compose.services.yaml` (`POSTGRES_PORT` 5432, `REDIS_PORT` 6379,
>   `MAILCATCHER_SMTP_PORT` 1025, `MAILCATCHER_WEB_PORT` 1080, `GOTENBERG_PORT` 3000) are gone: the ports
>   are random now. Look them up with `docker compose port <service> <port>`, or pin them in
>   `compose.override.yaml`.
> - Switching presets later: see [Oro's services](#oros-services) (`down -v`, then fetch again).
> - The Dev Container checks and fetches Oro's services when it opens (it needs a `.env`).
> - `make services-up-61` and `compose.services.yaml` are gone: `make services-up` works for every
>   version.
> - Mercure and `FRANKENPHP_SITE_CONFIG=hot_reload` were removed (Oro does not use them), so drop
>   `hot_reload` from your own environment if you set it.

### Moving from the Alpine images

The PHP images are now built on Debian (glibc), like upstream symfony-docker, instead of Alpine (musl).

- Rebuild every image: `make build`.
- In a mounted project, reinstall the frontend dependencies: some native Node packages (`@swc/core`,
  `@parcel/watcher`, ...) ship one binary for musl and another for glibc, so delete `node_modules` and run
  `make sf c=oro:assets:install` (Oro reinstalls them with npm, or pnpm on 7.x, when `node_modules` is missing).
- A Dockerfile that extends ours with `apk add` must use `apt-get update` and `apt-get install` instead, with
  Debian package names (they often differ from Alpine's).
- The PostgreSQL client tools are version 17 (Debian's): `pg_dump` refuses to dump a newer server, such as 7.0's
  PostgreSQL 18; run it in the `pgsql` container instead (`docker compose exec pgsql pg_dump ...`).

## Features

- Development, CI, and production ready
- OroCommerce 5.1, 6.0, 6.1 and 7.0 support via build ARGs
- Classic PHP mode by default, [FrankenPHP worker mode](https://frankenphp.dev/docs/worker/) as an opt-in (`FRANKENPHP_WORKER_MODE=on`, see [options](docs/options.md#frankenphp-worker-mode))
- Automatic HTTPS (in dev and prod)
- HTTP/3 and [Early Hints](https://symfony.com/blog/new-in-symfony-6-3-early-hints) support
- Native [XDebug](docs/xdebug.md) integration
- Behat + PHPUnit test targets with Selenium
- PHP on the host through the Symfony CLI, with Oro's services in Docker ([docs/native.md](docs/native.md))

**Enjoy!**

## Docs

1. [Options available](docs/options.md)
2. [Using Symfony Docker with an existing project](docs/existing-project.md)
3. [Support for extra services](docs/extra-services.md)
4. [Deploying in production](docs/production.md)
5. [Debugging with Xdebug](docs/xdebug.md)
6. [TLS Certificates](docs/tls.md)
7. [GitLab CI](docs/gitlab-ci.md)
8. [Using a Makefile](docs/makefile.md)
9. [Troubleshooting](docs/troubleshooting.md)
10. [Updating the template](docs/updating.md)
11. [PHP on the host (Symfony CLI)](docs/native.md)

## License

Symfony Docker is available under the MIT License.

## Credits

Created by [Kévin Dunglas](https://dunglas.dev), co-maintained by [Maxime Helias](https://twitter.com/maxhelias) and sponsored by [Les-Tilleuls.coop](https://les-tilleuls.coop).
Oro adaptations by [Dylan Trochain](https://github.com/Dylvn).
