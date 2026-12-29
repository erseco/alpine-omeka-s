#!/usr/bin/env sh
set -e
apk --no-cache add curl

# Seconds to wait for each service; a failed install must not hang the run
TIMEOUT=${TEST_TIMEOUT:-600}
start=$(date +%s)

# Wait until "$@" succeeds, up to TIMEOUT seconds since the start of the run
wait_for() {
    label="$1"
    shift
    echo "Waiting for $label"
    while ! "$@" >/dev/null 2>&1; do
        if [ $(($(date +%s) - start)) -ge "$TIMEOUT" ]; then
            echo "FAIL: $label not ready after ${TIMEOUT}s"
            exit 1
        fi
        echo -n '.'
        sleep 2
    done
    echo "$label is ready"
}

for app in app app-sqlite app-sqlite-blueprint app-sqlite-nopass app-blueprint; do
    wait_for "$app" nc -w 1 "$app" 8080
done
# app-blueprint is ready once its init script has run a second time
wait_for "app-blueprint restart" test -f /blueprint-volume/.restarted
wait_for "app-checks" test -f /checks/.checks-ok
# Give it another 3 seconds.
sleep 3;

jar=$(mktemp)
trap 'rm -f "$jar"' EXIT

# Log in to $1 as $2 with password $3: only a redirect to /admin counts
login() {
    rm -f "$jar"
    csrf=$(curl -s -c "$jar" "http://$1:8080/login" | sed -n 's/.*name="loginform_csrf" value="\([^"]*\)".*/\1/p')
    [ -n "$csrf" ] || { echo "FAIL: no login form on $1"; exit 1; }
    location=$(curl -s -b "$jar" -c "$jar" -o /dev/null -w '%{http_code} %{redirect_url}' \
        --data-urlencode "email=$2" --data-urlencode "password=$3" \
        --data-urlencode "loginform_csrf=$csrf" --data-urlencode "submit=Log in" \
        "http://$1:8080/login")
    case "$location" in
        "302 "*/admin) echo "Logged in to $1 as $2" ;;
        *) echo "FAIL: login to $1 as $2 ($location)"; exit 1 ;;
    esac
}

# GET an admin page of $1 with the session: it must answer 200 itself, not redirect
admin_get() {
    body=$(curl -s -b "$jar" -w '\n%{http_code}' "http://$1:8080$2")
    [ "$(printf '%s' "$body" | tail -n 1)" = 200 ] || { echo "FAIL: GET $2 on $1"; exit 1; }
    printf '%s' "$body" | sed '$d' | tr -d '\n'
}

# Module $2 is listed among the active modules of $1 (logged in)
assert_module_active() {
    admin_get "$1" "/admin/module?state=active" \
        | grep -Eq "class=\"module-name\">[[:space:]]*(<a[^>]*>)?[[:space:]]*$2[[:space:]]*(</a>)?[[:space:]]*</span>" \
        || { echo "FAIL: $2 is not active on $1"; exit 1; }
    echo "$2 is active on $1"
}

# $1 has exactly $3 resources of API type $2 (logged in)
assert_count() {
    total=$(curl -s -b "$jar" -o /dev/null -D - "http://$1:8080/api/$2" \
        | tr -d '\r' | sed -n 's/^[Oo]meka-[Ss]-[Tt]otal-[Rr]esults: //p')
    [ "$total" = "$3" ] || { echo "FAIL: $1 has '$total' $2, expected $3"; exit 1; }
    echo "$1 has $3 $2"
}

# MariaDB, installed from the OMEKA_* variables; the title comes from the blueprint's settings
curl --silent --fail http://app:8080 | grep 'Sites · Omeka S Blueprint Site'
login app admin@example.com PLEASE_CHANGEME
assert_module_active app Common
info=$(admin_get app /admin/system-info) || { echo "$info"; exit 1; }
if printf '%s' "$info" | grep -q 'MySQL SQLite Bridge'; then
    echo "FAIL: app runs on SQLite instead of MariaDB"; exit 1
fi

# Nobody can download the database, its settings or the logs
for path in volume/db/omeka.db volume/config/database.ini config/database.ini logs/application.log modules/Common/config/module.ini; do
    code=$(curl -s -o /dev/null -w '%{http_code}' "http://app-sqlite-blueprint:8080/$path")
    [ "$code" = 404 ] || { echo "FAIL: /$path answers $code"; exit 1; }
done

# SQLite: installed with no database service, into the volume
curl --silent --fail http://app-sqlite:8080 | grep 'Sites · Omeka S SQLite Site'
test -s /sqlite/db/omeka.db

# SQLite installed by the blueprint: install.admin's email, OMEKA_ADMIN_PASSWORD
curl --silent --fail http://app-sqlite-blueprint:8080 | grep 'Sites · Omeka S Blueprint Site'
login app-sqlite-blueprint blueprint-admin@example.com PLEASE_CHANGEME
assert_module_active app-sqlite-blueprint Common
admin_get app-sqlite-blueprint /admin/system-info | grep -q 'MySQL SQLite Bridge' \
    || { echo "FAIL: app-sqlite-blueprint does not run on MySQL SQLite Bridge"; exit 1; }

# No administrator password: not installed, and still serving (OMEKA_BLUEPRINT_ON_ERROR=warn)
if curl --silent --fail http://app-sqlite-nopass:8080 | grep -q 'Sites ·'; then
    echo "FAIL: app-sqlite-nopass was installed"; exit 1
fi
curl --silent --fail --location http://app-sqlite-nopass:8080 | grep -qi 'install'

# MariaDB installed by the blueprint, password from install.admin, after a second
# run of the init script: same administrator, module active, no duplicated content
login app-blueprint blueprint-admin@example.com PLEASE_CHANGEME_TOO
assert_module_active app-blueprint Common
assert_count app-blueprint sites 1
assert_count app-blueprint item_sets 1
assert_count app-blueprint items 1

echo "All tests passed"
