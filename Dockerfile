# MySQL SQLite Bridge, for DB_DRIVER=pdo_sqlite. The version is in mysql-sqlite-bridge/composer.lock,
# which Dependabot updates. It is only PHP, so it is installed once, on the machine that builds,
# for every platform, and the PHP of that machine does not matter.
# The lock file names the commit; GitHub gives no checksum of its archives.
FROM --platform=$BUILDPLATFORM composer:2 AS mysql-sqlite-bridge
WORKDIR /app
COPY mysql-sqlite-bridge/ ./
RUN composer install --no-dev --no-interaction --no-progress --ignore-platform-reqs

# 4.1.x branch: Omeka S 4.1 needs PHP 8.3. alpine-php-webserver's -php83 variant
# runs it on Alpine 3.25; the floating tag picks up PHP security releases.
FROM ghcr.io/erseco/alpine-php-webserver:3.25-php83

LABEL maintainer="Ernesto Serrano <info@ernesto.es>"

LABEL org.opencontainers.image.source="https://github.com/erseco/alpine-omeka-s" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.title="Alpine Omeka S"

# Set shell with pipefail for Alpine
SHELL ["/bin/ash", "-eo", "pipefail", "-c"]

# Install system dependencies as root
USER root
# Composer from the official image: Alpine 3.25's composer package depends on
# php85 and would repoint /usr/bin/php.
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
RUN apk add --no-cache \
    unzip jq ghostscript poppler-utils imagemagick \
    netcat-openbsd php83-pecl-imagick php83-xsl php83-intl php83-xmlwriter \
    php83-pdo_sqlite

# Omeka S and Omeka-S-CLI version configuration
ARG OMEKA_VERSION=v4.1.1
# Omeka-S-Cli release, bumped by .github/workflows/check-omeka-s-cli-version.yml
ARG OMEKA_CLI_VERSION=1.0.1
# sha256 of that release's omeka-s-cli.phar (its asset digest on GitHub)
ARG OMEKA_CLI_SHA256=d56c588c8fa968e8b017d3c0f874f0beb683d3ac50428903f1e292a1599fc198

# Default environment variables
ENV APPLICATION_ENV=production \
    memory_limit=512M \
    upload_max_filesize=128M \
    post_max_size=128M \
    client_max_body_size=128M \
    max_execution_time=300 \
    HOME=/tmp

# Install Omeka-S-CLI
ADD --chmod=0755 --checksum=sha256:${OMEKA_CLI_SHA256} https://github.com/GhentCDH/Omeka-S-Cli/releases/download/v${OMEKA_CLI_VERSION}/omeka-s-cli.phar /usr/local/bin/omeka-s-cli

# MySQL SQLite Bridge runs Omeka S's MySQL code on a SQLite file, only when database.ini
# names its driver (see 02-configure-omeka.sh). Omeka S opens the connection before it
# reads local.config.php, so PHP itself registers the class loader, which does nothing
# with MySQL and MariaDB.
COPY --from=mysql-sqlite-bridge /app/vendor/erseco/mysql-sqlite-bridge /opt/mysql-sqlite-bridge
RUN echo 'auto_prepend_file = /opt/mysql-sqlite-bridge/autoload.php' > /etc/php83/conf.d/mysql-sqlite-bridge.ini

# Set working directory
WORKDIR /var/www/html

# Download, extract, and configure Omeka S in a single layer
RUN set -x && \
    \
    # 1. Download and extract Omeka S
    if [ "$OMEKA_VERSION" = "develop" ]; then \
      OMEKA_S_URL="https://github.com/omeka/omeka-s/archive/develop.tar.gz"; \
    else \
      OMEKA_S_URL="https://github.com/omeka/omeka-s/tarball/refs/tags/${OMEKA_VERSION}"; \
    fi && \
    echo "Downloading Omeka S from: $OMEKA_S_URL" && \
    curl -L "$OMEKA_S_URL" | tar xz --strip-components=1 -C . && \
    \
    # 2. Create the volume structure for persistent data
    mkdir -p volume/config \
             volume/files \
             volume/modules \
             volume/themes \
             volume/logs && \
    \
    # 3. Create symbolic links to the volume directories
    rm -rf config files modules themes logs && \
    ln -s volume/config . && \
    ln -s volume/files . && \
    ln -s volume/modules . && \
    ln -s volume/themes . && \
    ln -s volume/logs . && \
    \
    # 4. Set final permissions
    chown -R nobody:nobody volume .

# Copy custom entrypoint scripts
COPY --chown=nobody rootfs/ /

# Switch to non-privileged user
USER nobody

# Install Composer dependencies
RUN composer install --no-dev --optimize-autoloader --no-interaction

HEALTHCHECK --interval=30s --timeout=5s --retries=10 CMD ["/bin/sh", "-c", "curl -fsS http://127.0.0.1:8080/ >/dev/null || exit 1"]
