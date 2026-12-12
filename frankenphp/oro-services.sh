#!/bin/sh
# Fetch the preset's Oro docker-compose.yml (and the files it bind-mounts) into DIR, and write DIR/versions.yaml
# from the application's .php-version and .nvmrc. --if-changed skips the fetch when nothing changed (offline).
#   sh frankenphp/oro-services.sh [--if-changed] ENV_FILE DIR
set -eu

die() {
	echo "oro-services: $*" >&2
	exit 1
}

IF_CHANGED=
if [ "${1:-}" = --if-changed ]; then
	IF_CHANGED=1
	shift
fi
[ "$#" -eq 2 ] || die 'usage: oro-services.sh [--if-changed] ENV_FILE DIR'
ENV_FILE=$1
DIR=${2%/} # oro-services/ from shell completion is oro-services
[ -f "$ENV_FILE" ] || die "$ENV_FILE not found: copy a preset first, e.g. cp .env.61 .env"

env_value() {
	sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1 | tr -d "\"'\r"
}

# The shell wins over the env file, as with Compose
ORO_PACKAGE=${ORO_PACKAGE:-$(env_value ORO_PACKAGE)}
ORO_PACKAGE=${ORO_PACKAGE:-oro/commerce-crm-application}
ORO_REPOSITORY=${ORO_REPOSITORY:-$(env_value ORO_REPOSITORY)}
ORO_REPOSITORY=${ORO_REPOSITORY:-https://packagist.oroinc.com}
ORO_VERSION=${ORO_VERSION:-$(env_value ORO_VERSION)}
[ -n "$ORO_VERSION" ] || die "ORO_VERSION is not set in $ENV_FILE"

# DIR is replaced wholesale: never take over a directory this script did not write
MARKER=$DIR/.oro-services
if [ -e "$DIR" ] && [ ! -f "$MARKER" ] && [ -n "$(ls -A "$DIR")" ]; then
	die "$DIR was not written by this script: remove it, or point ORO_COMPOSE_FILE and ORO_VERSIONS_FILE elsewhere"
fi

INPUTS="$ORO_PACKAGE $ORO_VERSION $ORO_REPOSITORY"
if [ -n "$IF_CHANGED" ] && [ "$(cat "$MARKER" 2>/dev/null)" = "$INPUTS" ] &&
	[ -f "$DIR/docker-compose.yml" ] && [ -f "$DIR/versions.yaml" ]; then
	exit 0
fi

# Next to DIR, so the final mv is a rename
mkdir -p "$(dirname "$DIR")"
TMP=$(mktemp -d "$DIR.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
# dash runs the EXIT trap on a signal only through exit
trap 'exit 1' HUP INT TERM

echo "oro-services: fetching the docker-compose.yml of $ORO_PACKAGE $ORO_VERSION" >&2
# --init: Ctrl-C stops composer. --ignore-platform-reqs: the container's PHP may be newer than Oro allows
# shellcheck disable=SC2016 # the container script expands its own arguments
docker run --rm --init -e TINI_KILL_PROCESS_GROUP=1 -e COMPOSER_AUTH \
	-e COMPOSER_CACHE_DIR=/tmp/composer-cache -v oro-docker-composer-cache:/tmp/composer-cache \
	--entrypoint sh composer:2 -ec '
		composer create-project --no-install --no-scripts --no-plugins --no-interaction --no-progress \
			--ignore-platform-reqs "$1" /tmp/app "$2" --repository="$3" >&2
		cd /tmp/app
		# short-syntax ./ bind sources (the only form Oro uses)
		binds=$(sed -n "s|^ *- *\./\([^:]*\):.*|\1|p" docker-compose.yml)
		tar -cf - docker-compose.yml $binds $(ls .php-version .nvmrc 2>/dev/null)
	' sh "$ORO_PACKAGE" "$ORO_VERSION" "$ORO_REPOSITORY" >"$TMP/fetch.tar" ||
	die "could not fetch $ORO_PACKAGE $ORO_VERSION from $ORO_REPOSITORY (see the output above)"
mkdir "$TMP/new"
tar -xf "$TMP/fetch.tar" -C "$TMP/new"

# first line that is not blank or a comment
version() {
	sed -e 's/#.*//' -e 's/[[:space:]]//g' "$TMP/new/$1" 2>/dev/null | grep -v '^$' | head -n 1
}
PHP=$(version .php-version | cut -d. -f1,2)
NODE=$(version .nvmrc | sed 's/^v//')
[ -n "$PHP" ] || die "$ORO_PACKAGE $ORO_VERSION has no .php-version"
[ -n "$NODE" ] || die "$ORO_PACKAGE $ORO_VERSION has no .nvmrc"
rm -f "$TMP/new/.php-version" "$TMP/new/.nvmrc"

cat >"$TMP/new/versions.yaml" <<EOF
# Written by frankenphp/oro-services.sh from $ORO_PACKAGE $ORO_VERSION (.php-version, .nvmrc).
# A PHP_VERSION or NODE_VERSION set in .env or exported in the shell wins over these values.
services:
  php:
    build:
      args:
        PHP_VERSION: "\${PHP_VERSION:-$PHP}"
        NODE_VERSION: "\${NODE_VERSION:-$NODE}"
EOF
echo "$INPUTS" >"$TMP/new/.oro-services"

rm -rf "$DIR"
mv "$TMP/new" "$DIR"
echo "oro-services: wrote $DIR (Oro $ORO_VERSION, PHP $PHP, Node $NODE)" >&2
