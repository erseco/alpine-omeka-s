#!/usr/bin/env sh
set -e
apk --no-cache add curl

for app in app app-sqlite app-sqlite-blueprint app-sqlite-nopass; do
    echo "Waiting for $app to be ready"
    while ! nc -w 1 "$app" 8080; do
        # Show some progress
        echo -n '.';
        sleep 1;
    done
    echo "$app is ready"
done
# Give it another 3 seconds.
sleep 3;

# Log in to $1 as $2/$3 and print the admin's active module list
active_modules() {
    jar=$(mktemp)
    csrf=$(curl -s -c "$jar" "http://$1:8080/login" | sed -n 's/.*name="loginform_csrf" value="\([^"]*\)".*/\1/p')
    curl -s -b "$jar" -c "$jar" -o /dev/null \
        --data-urlencode "email=$2" --data-urlencode "password=$3" \
        --data-urlencode "loginform_csrf=$csrf" --data-urlencode "submit=Log in" \
        "http://$1:8080/login"
    curl -s --fail -b "$jar" "http://$1:8080/admin/module?state=active"
}

# The title comes from the blueprint's settings, applied after the install.
curl --silent --fail http://app:8080 | grep 'Sites · Omeka S Blueprint Site'
active_modules app admin@example.com PLEASE_CHANGEME | grep -q 'Common'

# SQLite: installed with no database service, into the volume
curl --silent --fail http://app-sqlite:8080 | grep 'Sites · Omeka S SQLite Site'
test -s /sqlite/db/omeka.db

# SQLite installed by the blueprint: install.admin's email, OMEKA_ADMIN_PASSWORD
curl --silent --fail http://app-sqlite-blueprint:8080 | grep 'Sites · Omeka S Blueprint Site'
active_modules app-sqlite-blueprint blueprint-admin@example.com PLEASE_CHANGEME | grep -q 'Common'

# No administrator password: not installed, and still serving (OMEKA_BLUEPRINT_ON_ERROR=warn)
if curl --silent --fail http://app-sqlite-nopass:8080 | grep -q 'Sites ·'; then exit 1; fi
curl --silent --fail --location http://app-sqlite-nopass:8080 | grep -qi 'install'

echo "All tests passed"
