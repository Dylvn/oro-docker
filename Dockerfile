#syntax=docker/dockerfile:1

# Versions
ARG PHP_VERSION=8.2
ARG NODE_VERSION=20
ARG ORO_VERSION=5.1.8
ARG ORO_PACKAGE=oro/commerce-crm-application

FROM dunglas/frankenphp:1-php${PHP_VERSION} AS frankenphp_upstream
FROM node:${NODE_VERSION}-slim AS node

# Oro 7 runs pnpm from its Composer scripts
ARG PNPM_VERSION=10.34.9
RUN npm install -g pnpm@${PNPM_VERSION}

# The different stages of this Dockerfile are meant to be built into separate images
# https://docs.docker.com/build/building/multi-stage/#stop-at-a-specific-build-stage
# https://docs.docker.com/reference/compose-file/build/#target


# Base FrankenPHP image
FROM frankenphp_upstream AS frankenphp_base

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

WORKDIR /app

# persistent deps
# hadolint ignore=DL3008
RUN <<-EOF
	apt-get update
	apt-get install -y --no-install-recommends \
		file \
		git
	install-php-extensions \
		@composer \
		apcu \
		intl \
		opcache \
		zip
	rm -rf /var/lib/apt/lists/*
EOF

# procps: Oro's message queue consumer calls pgrep
# hadolint ignore=DL3008
RUN <<-EOF
	apt-get update
	apt-get install -y --no-install-recommends \
		acl \
		gettext-base \
		patch \
		postgresql-client \
		procps \
		unzip
	install-php-extensions \
		gd \
		pgsql \
		imap \
		soap \
		bcmath \
		ldap \
		pcntl \
		pdo_pgsql \
		mongodb
	rm -rf /var/lib/apt/lists/*
EOF

# Never copy node's /usr/lib: it would overwrite the base image's glibc
COPY --from=node /usr/local/lib /usr/local/lib
COPY --from=node /usr/local/include /usr/local/include
COPY --from=node /usr/local/bin /usr/local/bin

# https://getcomposer.org/doc/03-cli.md#composer-allow-superuser
ENV COMPOSER_ALLOW_SUPERUSER=1

# pnpm 10 reads npm_config_*, pnpm 11+ pnpm_config_*; npm 11's store-dir warning is expected
ENV npm_config_store_dir=/tmp/cache/pnpm/store pnpm_config_store_dir=/tmp/cache/pnpm/store

ENV PHP_INI_SCAN_DIR=":$PHP_INI_DIR/app.conf.d"

###> recipes ###
###< recipes ###

# Read by docker-entrypoint.sh to install Oro on the first start
ARG ORO_VERSION
ARG ORO_PACKAGE
ENV ORO_VERSION=${ORO_VERSION} \
	ORO_PACKAGE=${ORO_PACKAGE}

COPY --link frankenphp/conf.d/10-app.ini $PHP_INI_DIR/app.conf.d/
COPY --link --chmod=755 frankenphp/docker-entrypoint.sh /usr/local/bin/docker-entrypoint
COPY --link frankenphp/Caddyfile /etc/frankenphp/Caddyfile

ENTRYPOINT ["docker-entrypoint"]

HEALTHCHECK --start-period=300s CMD ["php", "-r", "exit(false === @file_get_contents('http://localhost:2019/metrics', context: stream_context_create(['http' => ['timeout' => 5]])) ? 1 : 0);"]
CMD [ "frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile" ]

# Dev FrankenPHP image
FROM frankenphp_base AS frankenphp_dev

# Repeated until hadolint inherits the parent stage SHELL: https://github.com/hadolint/hadolint/pull/1258
SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

ENV APP_ENV=dev
ENV XDEBUG_MODE=off
ENV FRANKENPHP_WORKER_CONFIG=watch
ENV ORO_ENV=dev
ENV ORO_DEBUG=1
# Otherwise FrankenPHP loads Oro's own php.ini from /app (1 GB memory_limit)
ENV PHPRC=$PHP_INI_DIR

# dev dependencies
RUN <<-EOF
	mv "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"
	install-php-extensions xdebug
	useradd -m -s /bin/bash nonroot
	git config --system --add safe.directory /app
EOF

COPY --link frankenphp/conf.d/20-app.dev.ini $PHP_INI_DIR/app.conf.d/

CMD [ "frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile", "--watch" ]

# Prod FrankenPHP image
FROM frankenphp_base AS frankenphp_prod

ENV APP_ENV=prod

RUN mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

COPY --link frankenphp/conf.d/20-app.prod.ini $PHP_INI_DIR/app.conf.d/

# prevent the reinstallation of vendors at every changes in the source code
COPY --link composer.* symfony.* ./
RUN set -eux; \
	composer install --no-cache --prefer-dist --no-dev --no-autoloader --no-scripts --no-progress

# copy sources
COPY --link --exclude=frankenphp/ . ./

RUN set -eux; \
	mkdir -p var/cache var/log var/share; \
	composer dump-autoload --classmap-authoritative --no-dev; \
	composer dump-env prod; \
	composer run-script --no-dev post-install-cmd; \
	chmod +x bin/console; \
	chmod -R g=u var; \
	sync
