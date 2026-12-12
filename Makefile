# Executables (local)
DOCKER_COMP = docker compose

# Docker containers
PHP_CONT = $(DOCKER_COMP) exec php

# Executables
PHP      = $(PHP_CONT) php
COMPOSER = $(PHP_CONT) composer
SYMFONY  = $(PHP) bin/console

ORO_SERVICES = oro-services/docker-compose.yml
ORO_VERSIONS = oro-services/versions.yaml

# Misc
.DEFAULT_GOAL = help
.PHONY        : help build up start down logs sh composer vendor sf cc install consume \
                test unit functional behat behat-suite test-all up-test selenium-up selenium-down \
                oro-services services-up services-down FORCE

## —— 🎵 🐳 The Symfony Docker Makefile 🐳 🎵 ——————————————————————————————————
help: ## Outputs this help screen
	@grep -E '(^[a-zA-Z0-9\./_-]+:.*?##.*$$)|(^##)' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}{printf "\033[32m%-30s\033[0m %s\n", $$1, $$2}' | sed -e 's/\[32m##/[33m/'

## —— Docker 🐳 ————————————————————————————————————————————————————————————————
build: $(ORO_SERVICES) ## Builds the Docker images
	@$(DOCKER_COMP) build --pull --no-cache

up: $(ORO_SERVICES) ## Start the docker hub in detached mode (no logs)
	@$(DOCKER_COMP) up --detach

start: build up ## Build and start the containers

down: ## Stop the docker hub
	@[ -f $(ORO_SERVICES) ] && [ -f $(ORO_VERSIONS) ] || sh frankenphp/oro-services.sh .env oro-services
	@$(DOCKER_COMP) down --remove-orphans

logs: ## Show live logs
	@$(DOCKER_COMP) logs --tail=0 --follow

sh: ## Connect to the FrankenPHP container
	@$(PHP_CONT) sh

## —— Composer 🧙 ——————————————————————————————————————————————————————————————
composer: ## Run composer, pass the parameter "c=" to run a given command, example: make composer c='req symfony/orm-pack'
	@$(eval c ?=)
	@$(COMPOSER) $(c)

vendor: ## Install vendors according to the current composer.lock file
vendor: c=install --prefer-dist --no-dev --no-progress --no-scripts --no-interaction
vendor: composer

## —— Symfony 🎵 ———————————————————————————————————————————————————————————————
sf: ## List all Symfony commands or pass the parameter "c=" to run a given command, example: make sf c=about
	@$(eval c ?=)
	@$(SYMFONY) $(c)

cc: c=c:c ## Clear the cache
cc: sf

install: ## Install Oro, pass options via c=, example: make install c='--sample-data=y'
	@$(eval c ?=)
	@$(SYMFONY) oro:install $(c)

consume: ## Run the message consumer in the foreground
	@$(SYMFONY) oro:message-queue:consume -vv

## —— Tests 🧪 ————————————————————————————————————————————————————————————————
unit: ## Run PHPUnit unit tests (no DB required), pass options via c=
	@$(eval c ?=)
	@$(DOCKER_COMP) exec -e APP_ENV=test php bin/phpunit --testsuite=unit $(c)

functional: ## Run PHPUnit functional tests (DB required), pass options via c=
	@$(eval c ?=)
	@$(DOCKER_COMP) exec -e APP_ENV=test php bin/phpunit --testsuite=functional $(c)

test: ## Run all PHPUnit tests, pass options via c=, example: make test c="--stop-on-failure"
	@$(eval c ?=)
	@$(DOCKER_COMP) exec -e APP_ENV=test php bin/phpunit $(c)

behat: ## Run all Behat suites (start selenium first with make selenium-up), pass options via c=
	@$(eval c ?=)
	@$(DOCKER_COMP) -f compose.test.yaml exec php php bin/behat --profile=default -vvv $(c)

behat-suite: ## Run a specific Behat suite, example: make behat-suite c="--suite=OroProductBundle"
	@$(eval c ?=)
	@$(DOCKER_COMP) -f compose.test.yaml exec php php bin/behat -vvv $(c)

test-all: unit functional behat ## Run all tests (PHPUnit unit + functional + Behat)

up-test: $(ORO_SERVICES) ## Start full stack + selenium for Behat tests
	@$(DOCKER_COMP) -f compose.test.yaml up --detach --wait

selenium-up: ## Start only the selenium service
	@$(DOCKER_COMP) -f compose.test.yaml up --detach --wait selenium

selenium-down: ## Stop the selenium service
	@$(DOCKER_COMP) -f compose.test.yaml stop selenium

## —— Oro services 🐘 ——————————————————————————————————————————————————————————
oro-services: ## Fetch Oro's compose file (database, Redis, mail, Gotenberg) for the preset in .env into oro-services/
	@sh frankenphp/oro-services.sh .env oro-services

# FORCE, not file dates: a preset copied with an old date must still be fetched; the script skips unchanged inputs
$(ORO_SERVICES): .env FORCE
	@sh frankenphp/oro-services.sh --if-changed .env oro-services

FORCE:

.env:
	@echo 'No .env: copy a preset first, e.g. cp .env.61 .env' >&2; exit 1

services-up: $(ORO_SERVICES) ## Start Oro's services only (all but php), e.g. for PHP on the host (docs/native.md)
	@$(DOCKER_COMP) up --detach --wait $$($(DOCKER_COMP) config --services | grep -vx php)

services-down: ## Stop the services started by services-up
	@$(DOCKER_COMP) stop $$($(DOCKER_COMP) config --services | grep -vx php)
