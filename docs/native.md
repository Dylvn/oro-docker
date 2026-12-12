# PHP on the host (Symfony CLI)

You can run the Oro application on your machine's PHP through the [Symfony CLI](https://symfony.com/download)
local server, while Oro's services (PostgreSQL, Redis, the mail catcher and Gotenberg) keep running in Docker.
The Symfony CLI finds those services by itself: it reads the running containers of the project and exports
`ORO_DB_URL` and the other connection variables.

## What to expect

Measured once, on an Apple M4 Pro with Colima (6 CPUs), Oro 6.1.8, dev environment, Xdebug off:

| Step                              | PHP in Docker | PHP on the host |                |
| --------------------------------- | ------------- | --------------- | -------------- |
| Storefront `/`, warm              | 1000 ms       | 222 ms          | 4.5x faster    |
| First request after `cache:clear` | 2.0 s         | 0.88 s          | 2.3x faster    |
| Back-office grid (`/admin/user`)  | 1554 ms       | 802 ms          | 1.9x faster    |
| `cache:clear`                     | 26.1 s        | 25.3 s          | about the same |
| `oro:install`                     | 91 s          | 115 s           | 26 % slower    |

Page loads gain the most, because PHP reads the project's files from the disk instead of through Docker's file
sharing. Steps dominated by SQL gain little or lose, because every query crosses Colima's port forwarder.

## What you need (macOS)

- The Symfony CLI: `brew install symfony-cli/tap/symfony-cli`, then `symfony server:ca:install` once for HTTPS.
- The PHP of the application (its `.php-version`, e.g. 8.4 for Oro 6.1):
  `brew install shivammathur/php/php@8.4` (Xdebug: `brew install shivammathur/extensions/xdebug@8.4`).
- Node of the application (its `.nvmrc`), e.g. with fnm: `brew install fnm`, then `fnm install 22`. For Oro 7.0,
  pnpm at the version of `ARG PNPM_VERSION` in the `Dockerfile`: `npm install -g pnpm@<version>`.
- Docker, e.g. Colima. Bare `symfony` commands only read `DOCKER_HOST`, so export it in your shell profile:
  `export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"`.

On Linux, install the same tools from your distribution (PHP with php-fpm and the `pgsql`, `intl`, `gd`,
`mbstring`, `xml`, `zip`, `curl`, `bcmath`, `soap` extensions).

## Set up

You need an Oro application in the checkout: either an existing Oro project with the template copied into it
(see below), or a template checkout where the Docker stack has already installed Oro once (`make up`).

1. Start Oro's services only: `make services-up`. Stop the `php` container if it runs (`docker compose stop php`):
   both would use the same database.
2. Give PHP 2 GB of memory, as in the image: copy `frankenphp/conf.d/10-app.ini` to `zz-oro-template.ini` at the
   root of the project, without its `variables_order` line. The Symfony CLI reads the project's `.ini` files after
   Oro's `php.ini`, so its values win.
3. Create `.env-app.local`:

   ```dotenv
   ORO_ENV=dev
   ORO_PDF_GENERATOR_GOTENBERG_API_URL=http://${GOTENBERG_HOST}:${GOTENBERG_PORT}
   ```

4. Create `.symfony.local.yaml`, so the server runs the message consumer. Oro's consumer stops on purpose from time
   to time, and the Symfony CLI does not restart it, hence the loop:

   ```yaml
   workers:
     oro_consumer:
       cmd:
         [
           "sh",
           "-c",
           "while :; do symfony console oro:message-queue:consume -vv; sleep 1; done",
         ]
   ```

5. Create `var/data` if it is missing (`mkdir -p var/data`): the Docker stack keeps `var/` in a volume.
6. Install Oro once: `symfony console oro:install`.
7. Start the server: `symfony server:start -d`. It prints the URL (`https://127.0.0.1:8000` by default).

The three files are yours: add them to `.git/info/exclude` if you do not want to commit them.

## Daily use

| Task     | Command                                            |
| -------- | -------------------------------------------------- |
| Start    | `make services-up`, then `symfony server:start -d` |
| Stop     | `symfony server:stop`, then `make services-down`   |
| Console  | `symfony console …`                                |
| Composer | `symfony composer …`                               |
| Logs     | `symfony server:log`                               |
| Tests    | `ORO_ENV=test symfony php bin/phpunit …`           |

Use `symfony console`, `symfony composer` and `symfony php` rather than plain `php`: only they get the services'
variables and the project's `.ini` files.

To go back to PHP in Docker: `symfony server:stop`, then `make up`. Modules compiled into `node_modules` on one side may
not run on the other: delete `node_modules` and rebuild the assets after a switch.

## Xdebug

Load Xdebug in the PHP of `.php-version` (`symfony php -v` shows it), then:

- web requests: start the server with the mode, `XDEBUG_MODE=debug symfony server:start -d`, and trigger a session
  from the browser (the `XDEBUG_SESSION` cookie or an Xdebug extension);
- console commands: `XDEBUG_MODE=debug XDEBUG_SESSION=1 symfony console …`.

In PhpStorm, listen on port 9003 and create a server named after the host of the URL, with its port. No path
mapping is needed: PHP runs on the project's own files.

## Existing Oro project

Copy the template into the project without the files that would replace the project's own:

```console
cd oro-docker
git archive --format=tar HEAD | tar -x -C ../my-oro-project \
    --exclude=composer.json --exclude=README.md --exclude=.gitattributes
cd ../my-oro-project
cp .env.61 .env          # the preset of the project's Oro version; set ORO_VERSION to the exact version
```

Oro ships its own `docker-compose.yml` at the project root. The template does not use it: `compose.yaml` includes
the copy that `make oro-services` fetches into `oro-services/`. Rename Oro's file if you do not use it any more.
