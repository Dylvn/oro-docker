#!/bin/sh
set -e

if [ "$1" = 'frankenphp' ] || [ "$1" = 'php' ] || [ "$1" = 'bin/console' ]; then
	FRANKENPHP_WORKER_MODE=${FRANKENPHP_WORKER_MODE:-off}
	case "$FRANKENPHP_WORKER_MODE" in
	on | off) export FRANKENPHP_WORKER_MODE ;;
	*)
		echo "Invalid FRANKENPHP_WORKER_MODE '$FRANKENPHP_WORKER_MODE': use 'on' or 'off' (lowercase)." >&2
		exit 1
		;;
	esac

	if [ ! -f composer.json ]; then
		echo "Cannot start: no composer.json in $(pwd). Mount a project there." >&2
		exit 1
	fi

	###> dunglas/symfony-docker ###
	# Install the project the first time PHP is started
	# This block will remove itself after the installation
	if [ "$(cat composer.json)" = '{}' ]; then
		rm -Rf tmp/

		# Oro moved its Composer repository at 6.0
		ORO_MAJOR=$(printf '%s\n' "${ORO_VERSION:-5.1.4}" | cut -d. -f1)
		if [ "$ORO_MAJOR" -ge 6 ]; then
			PACKAGIST_URL="https://packagist.oroinc.com"
		else
			PACKAGIST_URL="https://packagist.orocrm.com"
		fi

		composer create-project \
			"${ORO_PACKAGE:-oro/commerce-crm-application}" tmp \
			"${ORO_VERSION:-5.1.4}" \
			--repository="{\"type\":\"composer\",\"url\":\"$PACKAGIST_URL\"}" \
			--no-progress --no-interaction --no-install

		cd tmp
		rm -Rf docker-compose.yml docker-compose.yaml
		cp -Rp . ..
		cd -
		rm -Rf tmp/

		# PHP_VERSION is the image's full version (e.g. 8.4.22): pin major.minor only
		PHP_MAJOR_MINOR=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
		composer config --json extra.symfony.docker 'true'
		# No update scripts: Oro's delete the front-end lock file; composer install below installs from it
		composer require --no-install --no-scripts "php:>=$PHP_MAJOR_MINOR"

		# Remove the project install block from this script and compose.yaml
		if [ -f frankenphp/docker-entrypoint.sh ]; then
			sed -i '/^\t###> dunglas\/symfony-docker ###/,/^\t###< dunglas\/symfony-docker ###/d' frankenphp/docker-entrypoint.sh
		fi
		if [ -f compose.yaml ]; then
			sed -i '/###> dunglas\/symfony-docker ###/,/###< dunglas\/symfony-docker ###/d' compose.yaml
		fi

		echo 'To finish the installation, run: docker compose exec php php bin/console oro:install --application-url=https://localhost'
	fi
	###< dunglas/symfony-docker ###

	if [ -z "$(ls -A 'vendor/' 2>/dev/null)" ]; then
		composer install --prefer-dist --no-progress --no-interaction
	fi

	DB_HOST=$(printf '%s\n' "${ORO_DB_URL:-}" | sed 's|.*@\([^:/]*\).*|\1|')
	if [ -n "$DB_HOST" ]; then
		echo "Waiting for PostgreSQL at $DB_HOST..."
		ATTEMPTS_LEFT=60
		until [ "$ATTEMPTS_LEFT" -eq 0 ] || pg_isready -h "$DB_HOST" -q; do
			sleep 1
			ATTEMPTS_LEFT=$((ATTEMPTS_LEFT - 1))
			echo "Still waiting for PostgreSQL... $ATTEMPTS_LEFT attempts left."
		done

		if [ "$ATTEMPTS_LEFT" -eq 0 ]; then
			echo 'PostgreSQL is not reachable, aborting.'
			exit 1
		fi

		echo 'PostgreSQL is ready.'
	fi

	mkdir -p var
	setfacl -R -m u:www-data:rwX -m u:"$(whoami)":rwX var
	setfacl -dR -m u:www-data:rwX -m u:"$(whoami)":rwX var

	echo 'PHP app ready!'
fi

exec docker-php-entrypoint "$@"
