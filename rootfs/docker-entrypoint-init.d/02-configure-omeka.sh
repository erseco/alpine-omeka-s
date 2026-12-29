#!/bin/sh
set -eu

# --- Functions ---

# Wait until the database port accepts TCP connections. Credentials and the
# database itself are checked later, by omeka_install_state.
check_db_availability() {
    local db_host="$1"
    local db_port="$2"
    echo "Waiting for $db_host:$db_port to accept connections..."
    while ! nc -w 1 "$db_host" "$db_port" >/dev/null 2>&1; do
        echo -n '.'
        sleep 1
    done
    echo
    echo "Database port $db_host:$db_port is open."
}

old_sqlite_error() {
    echo "ERROR: $1 was created by an earlier version of this image, and this one cannot use it. Its data has not been changed. Use another DB_SQLITE_PATH (or a new volume) for a new site, or go back to the image that created it." >&2
}

# Earlier images stored SQLite sites through another adapter, with a schema that
# MySQL SQLite Bridge cannot use. Fails if $1 is one of those files, or not a database.
check_sqlite_file() {
    [ -s "$1" ] || return 0
    local status=0
    php -r '
        $tables = (new PDO("sqlite:" . $argv[1]))->query("SELECT name FROM sqlite_master")->fetchAll(PDO::FETCH_COLUMN);
        exit(in_array("user", $tables, true) && !preg_grep("/^_wp_sqlite_/", $tables) ? 3 : 0);
    ' "$1" || status=$?
    case "$status" in
        0) return 0 ;;
        3) old_sqlite_error "$1" ;;
        *) echo "ERROR: could not read $1 as a SQLite database." >&2 ;;
    esac
    return 1
}

# The database must be in the volume, and not in the directories of it that nginx serves
check_sqlite_path() {
    case "$1" in
        *//*|*/./*|*/../*) echo "ERROR: write the path of the SQLite database without '//', '/./' or '/../': $1" >&2 ;;
        /var/www/html/volume/files/*|/var/www/html/volume/modules/*|/var/www/html/volume/themes/*)
            echo "ERROR: anybody could download the SQLite database from there: $1" >&2 ;;
        /var/www/html/volume/?*) return 0 ;;
        *) echo "ERROR: DB_SQLITE_PATH must be a file inside /var/www/html/volume: $1" >&2 ;;
    esac
    return 1
}

configure_database_ini() {
    local config_file="/var/www/html/volume/config/database.ini"

    if [ "${DB_DRIVER:-}" = "pdo_sqlite" ]; then
        # SQLite (experimental): a single file, in the volume so it survives the container
        local db_path="${DB_SQLITE_PATH:-/var/www/html/volume/db/omeka.db}"
        check_sqlite_path "$db_path" || return 1
        check_sqlite_file "$db_path" || return 1
        echo "Configuring $config_file for SQLite at $db_path..."
        mkdir -p "$(dirname "$db_path")"
        # driverClass is what Omeka S uses. It ignores driver, which is there for
        # omeka-s-cli: its db:* commands only work with a MySQL server.
        {
            echo 'driver   = "pdo_sqlite"'
            echo 'user     = ""'
            echo 'password = ""'
            echo 'dbname   = "omeka"'
            echo 'host     = ""'
            echo 'driverClass = "MysqlSqliteBridge\Doctrine\Dbal2\Driver"'
            echo "path     = \"$db_path\""
            echo 'driverOptions.pragmas.0 = "journal_mode = WAL"'
        } > "$config_file"
    elif [ -n "${DB_USER:-}" ] || [ -n "${DB_PASSWORD:-}" ] || \
       [ -n "${DB_NAME:-}" ] || [ -n "${DB_HOST:-}" ]; then
        echo "Configuring $config_file from environment variables..."
        {
            echo "user     = ${DB_USER:-}"
            echo "password = ${DB_PASSWORD:-}"
            echo "dbname   = ${DB_NAME:-}"
            echo "host     = ${DB_HOST:-}"
            echo "port     = ${DB_PORT:-3306}"
            [ -n "${MYSQL_UNIX_PORT:-}" ] && echo "unix_socket = $MYSQL_UNIX_PORT" || echo ";unix_socket ="
            [ -n "${MYSQL_LOG_PATH:-}" ] && echo "log_path = $MYSQL_LOG_PATH" || echo ";log_path ="
        } > "$config_file"
    elif grep -q pdo_sqlite "$config_file" 2>/dev/null && ! grep -q driverClass "$config_file"; then
        old_sqlite_error "The SQLite site of $config_file"
        return 1
    else
        local ini_path
        ini_path=$(sed -n 's/^path *= *"\(.*\)"$/\1/p' "$config_file" 2>/dev/null) || true
        [ -z "$ini_path" ] || check_sqlite_path "$ini_path" || return 1
        echo "No database env vars found. Skipping database.ini generation."
        return
    fi

    chmod 600 "$config_file"
    chown nobody:nobody "$config_file"
}

install_items_from_names() {
    local kind="$1"
    local names="$2"

    [ -z "$names" ] && echo "No $kind to install. Skipping." && return

    for name in $names; do
        [ -z "$name" ] && continue
        echo "Processing $name..."

        if [ "$kind" = "modules" ]; then
            if omeka-s-cli module:download "$name" --install; then
                echo "Module installed successfully: $name"
            else
                echo "ERROR: Failed to download and install module: $name" >&2
            fi
        elif omeka-s-cli theme:download "$name"; then
            echo "Theme downloaded successfully: $name"
        else
            echo "ERROR: Failed to download theme: $name" >&2
        fi
    done
}

# Ensure a module is present (download+install if missing).
ensure_module() {
    local name="$1"
    if omeka-s-cli module:list | awk '{print $2}' | grep -qx "$name"; then
        echo "Module already installed: $name"
        return 0
    fi
    echo "Installing module: $name"
    omeka-s-cli module:download "$name" --install
}

# The single check of whether Omeka S is installed: prints "installed" or "missing".
# Fails when core:status cannot tell (exit 255: no connection, wrong credentials or
# database); that is never taken for "missing", so nothing is installed over it.
omeka_install_state() {
    local status=0
    omeka-s-cli core:status --is-installed || status=$?
    case "$status" in
        0) echo installed ;;
        1) echo missing ;;
        *) echo "ERROR: could not check whether Omeka S is installed (core:status exit $status). Check the database settings (DB_* variables) and that the database exists." >&2; return 1 ;;
    esac
}

# Install Omeka S only if required environment variables are set and not empty
install_omeka() {
    [ -z "${OMEKA_ADMIN_EMAIL:-}" ] && return
    [ -z "${OMEKA_ADMIN_PASSWORD:-}" ] && return
    [ -z "${OMEKA_SITE_TITLE:-}" ] && return

    local state
    state=$(omeka_install_state) || return 1
    if [ "$state" = installed ]; then
        echo "Omeka S is already installed."
        return
    fi

    echo "Installing Omeka S via CLI..."
    omeka-s-cli core:install \
        --admin-email "$OMEKA_ADMIN_EMAIL" \
        --admin-name "${OMEKA_ADMIN_NAME:-Site Administrator}" \
        --admin-password "$OMEKA_ADMIN_PASSWORD" \
        --title "$OMEKA_SITE_TITLE" \
        --time-zone "${OMEKA_TIMEZONE:-UTC}" \
        --locale "${OMEKA_LOCALE:-en_US}"
}

# Apply an Omeka S blueprint (https://github.com/omeka-s-contrib/omeka-s-blueprints)
# with omeka-s-cli. Deploy is idempotent, so it runs on every start. If install_omeka
# did not install the core, the blueprint's core phase installs it from its `install`.
deploy_blueprint() {
    local state
    state=$(omeka_install_state) || return 1

    case "$state" in
        installed)
            echo "Applying blueprint: $OMEKA_BLUEPRINT"
            omeka-s-cli blueprint:deploy "$OMEKA_BLUEPRINT" \
                --skip "core${OMEKA_BLUEPRINT_SKIP:+,$OMEKA_BLUEPRINT_SKIP}" --force
            ;;
        missing)
            # Without a password, omeka-s-cli would create the administrator with the password "admin"
            if [ -z "${OMEKA_ADMIN_PASSWORD:-}" ] && \
               ! jq -e '.install.admin.password | strings | length > 0' "$OMEKA_BLUEPRINT" >/dev/null 2>&1; then
                echo "ERROR: installing Omeka S from the blueprint needs an administrator password: set OMEKA_ADMIN_PASSWORD, or install.admin.password in a local JSON blueprint." >&2
                return 1
            fi
            # database.ini is already written, so no --db-* options; OMEKA_ADMIN_* override install.admin
            echo "Installing Omeka S and applying blueprint: $OMEKA_BLUEPRINT"
            set -- blueprint:deploy "$OMEKA_BLUEPRINT" --base-path /var/www/html
            [ -n "${OMEKA_BLUEPRINT_SKIP:-}" ] && set -- "$@" --skip "$OMEKA_BLUEPRINT_SKIP"
            [ -n "${OMEKA_ADMIN_NAME:-}" ] && set -- "$@" --admin-name "$OMEKA_ADMIN_NAME"
            [ -n "${OMEKA_ADMIN_EMAIL:-}" ] && set -- "$@" --admin-email "$OMEKA_ADMIN_EMAIL"
            [ -n "${OMEKA_ADMIN_PASSWORD:-}" ] && set -- "$@" --admin-password "$OMEKA_ADMIN_PASSWORD"
            omeka-s-cli "$@"
            ;;
    esac
}

# Any blueprint failure follows OMEKA_BLUEPRINT_ON_ERROR (as in alpine-moodle):
#   abort (default) -> stop the container
#   warn            -> log a warning and continue startup
apply_blueprint() {
    [ -z "${OMEKA_BLUEPRINT:-}" ] && return

    local on_error="${OMEKA_BLUEPRINT_ON_ERROR:-abort}"
    case "$on_error" in
        abort|warn) ;;
        *)
            echo "ERROR: invalid OMEKA_BLUEPRINT_ON_ERROR='$on_error' (expected 'abort' or 'warn')." >&2
            return 1
            ;;
    esac

    deploy_blueprint && return

    if [ "$on_error" = "warn" ]; then
        echo "WARNING: blueprint not applied; continuing startup (OMEKA_BLUEPRINT_ON_ERROR=warn)." >&2
        return
    fi
    echo "ERROR: blueprint not applied; stopping startup (OMEKA_BLUEPRINT_ON_ERROR=abort)." >&2
    return 1
}

# Automatically import data from a CSV file, if provided
import_from_csv() {
    [ -z "${OMEKA_CSV_IMPORT_FILE:-}" ] && return

    echo "CSV file specified: $OMEKA_CSV_IMPORT_FILE. Preparing for import..."

    # Check if the import file exists
    if [ ! -f "$OMEKA_CSV_IMPORT_FILE" ]; then
        echo "WARNING: CSV import file not found: $OMEKA_CSV_IMPORT_FILE. Skipping."
        return
    fi

    # Import each file once: the volume keeps a marker named after its checksum,
    # so a restart does not duplicate the items and a changed file is imported.
    local marker
    marker="/var/www/html/volume/.csv-imported-$(sha256sum "$OMEKA_CSV_IMPORT_FILE" | cut -d ' ' -f 1)"
    if [ -f "$marker" ]; then
        echo "CSV already imported: $OMEKA_CSV_IMPORT_FILE. Skipping."
        return
    fi

    # Ensure the CSVImport module is installed
    ensure_module "CSVImport"

    echo "Starting CSV import from $OMEKA_CSV_IMPORT_FILE..."
    if php import_cli.php "$OMEKA_CSV_IMPORT_FILE"; then
        touch "$marker"
        echo "CSV import completed successfully."
    else
        echo "WARNING: CSV import failed. Please check the logs for details."
    fi
}

# --- Main Execution ---

echo "=== Omeka S Entrypoint start ==="

[ -n "${DB_HOST:-}" ] && [ "${DB_DRIVER:-}" != "pdo_sqlite" ] && check_db_availability "$DB_HOST" "${DB_PORT:-3306}"

# Execute pre-configure commands if the variable is set
if [ -n "${PRE_CONFIGURE_COMMANDS:-}" ]; then
    echo "Executing pre-configure commands..."
    eval "$PRE_CONFIGURE_COMMANDS"
fi

configure_database_ini

install_omeka

apply_blueprint

install_items_from_names "themes" "${OMEKA_THEMES:-}"
install_items_from_names "modules" "${OMEKA_MODULES:-}"

import_from_csv

# Execute post-configure commands if the variable is set
if [ -n "${POST_CONFIGURE_COMMANDS:-}" ]; then
    echo "Executing post-configure commands..."
    eval "$POST_CONFIGURE_COMMANDS"
fi

echo "=== Omeka S Entrypoint completed ==="
exec "$@"
