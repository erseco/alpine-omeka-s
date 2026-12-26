#!/bin/sh
# Runs the Omeka S init script in failure scenarios, in a container of the image
# (entrypoint overridden: no web server). Writes .checks-ok in the volume when all pass, then
# stays up, so `docker compose up --abort-on-container-exit` keeps the other
# services running; any failure exits 1 and stops the test run.
set -u

INIT=/docker-entrypoint-init.d/02-configure-omeka.sh
fail=0

# expect <name> <expected exit: 0|nonzero> <grep pattern that must appear> [env ...]
expect() {
    name="$1" want="$2" pattern="$3"
    shift 3
    out=$(env -i PATH="$PATH" HOME=/tmp "$@" sh "$INIT" 2>&1)
    rc=$?
    rm -f /var/www/html/volume/config/database.ini
    if { [ "$want" = 0 ] && [ "$rc" -ne 0 ]; } || { [ "$want" != 0 ] && [ "$rc" -eq 0 ]; } \
        || ! printf '%s\n' "$out" | grep -q "$pattern" \
        || printf '%s\n' "$out" | grep -q 'Installing Omeka S'; then
        echo "FAIL: $name (exit $rc)"
        printf '%s\n' "$out" | tail -20
        fail=1
    else
        echo "ok: $name"
    fi
}

WRONG_DB="DB_HOST=mariadb DB_NAME=omeka_s DB_USER=omeka_s DB_PASSWORD=wrong-password"

# No administrator password, default OMEKA_BLUEPRINT_ON_ERROR=abort: the container stops
expect "abort without an administrator password" nonzero 'stopping startup (OMEKA_BLUEPRINT_ON_ERROR=abort)' \
    DB_DRIVER=pdo_sqlite DB_SQLITE_PATH=/var/www/html/volume/db/abort.db OMEKA_BLUEPRINT=/blueprint.json

# A SQLite site of an earlier image: refused, and the file stays as it was
OLD_DB=/var/www/html/volume/db/earlier.db
php -r '(new PDO("sqlite:" . $argv[1]))->exec("CREATE TABLE user (id INTEGER PRIMARY KEY)");' "$OLD_DB"
before=$(sha256sum "$OLD_DB")
expect "SQLite file of an earlier image" nonzero 'was created by an earlier version of this image' \
    DB_DRIVER=pdo_sqlite DB_SQLITE_PATH="$OLD_DB" OMEKA_ADMIN_EMAIL=admin@example.com OMEKA_ADMIN_PASSWORD=x OMEKA_SITE_TITLE=x
mkdir -p /var/www/html/volume/config
echo 'driver = "pdo_sqlite"' > /var/www/html/volume/config/database.ini
expect "database.ini of an earlier image, without DB_* variables" nonzero 'was created by an earlier version of this image'
[ "$(sha256sum "$OLD_DB")" = "$before" ] || { echo "FAIL: the earlier SQLite file changed"; fail=1; }

# A file that is not a database: the error does not blame an earlier image
echo 'this is not a database, only some text' > /var/www/html/volume/db/broken.db
expect "SQLite file that is not a database" nonzero 'could not read .*broken.db as a SQLite database' \
    DB_DRIVER=pdo_sqlite DB_SQLITE_PATH=/var/www/html/volume/db/broken.db OMEKA_ADMIN_EMAIL=admin@example.com OMEKA_ADMIN_PASSWORD=x OMEKA_SITE_TITLE=x

# Wrong database password, OMEKA_* install: an error, not "not installed"
# shellcheck disable=SC2086
expect "install_omeka on a database it cannot connect to" nonzero 'could not check whether Omeka S is installed' \
    $WRONG_DB OMEKA_ADMIN_EMAIL=admin@example.com OMEKA_ADMIN_PASSWORD=x OMEKA_SITE_TITLE=x

# The same for the blueprint, under abort and warn
# shellcheck disable=SC2086
expect "blueprint on a database it cannot connect to (abort)" nonzero 'could not check whether Omeka S is installed' \
    $WRONG_DB OMEKA_ADMIN_PASSWORD=x OMEKA_BLUEPRINT=/blueprint.json
# shellcheck disable=SC2086
expect "blueprint on a database it cannot connect to (warn)" 0 'continuing startup (OMEKA_BLUEPRINT_ON_ERROR=warn)' \
    $WRONG_DB OMEKA_ADMIN_PASSWORD=x OMEKA_BLUEPRINT=/blueprint.json OMEKA_BLUEPRINT_ON_ERROR=warn

[ "$fail" = 0 ] || exit 1
touch /var/www/html/volume/.checks-ok
echo "All entrypoint failure checks passed"
exec tail -f /dev/null
