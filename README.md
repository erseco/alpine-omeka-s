# Omeka S on Alpine Linux

[![Docker Pulls](https://img.shields.io/docker/pulls/erseco/alpine-omeka-s.svg)](https://hub.docker.com/r/erseco/alpine-omeka-s/)
![Docker Image Size](https://img.shields.io/docker/image-size/erseco/alpine-omeka-s)
![License MIT](https://img.shields.io/badge/license-MIT-blue.svg)

A lightweight and secure Omeka S setup for Docker, built on Alpine Linux. This image is optimized for performance and size, making it an ideal choice for development and production environments.

Repository: https://github.com/erseco/alpine-omeka-s

## Key Features

- **Lightweight:** Built on the `erseco/alpine-php-webserver` base image for a minimal footprint (+/- 70MB).
- **Performant:** Uses PHP-FPM with an `ondemand` process manager to optimize resource usage.
- **Secure:** Services run under a non-privileged user (`nobody`). Logs are directed to the container's STDOUT.
- **Multi-Arch Support:** `amd64`, `arm/v6`, `arm/v7`, `arm64`, `ppc64le`, `s390x`.
- **Configurable:** Easily configure the container using environment variables.
- **Extensible:** Automatically install themes and modules on startup.
- **SQLite (experimental):** Run Omeka S in a single container, without a database service, for development, demos and CI.
- **Simple & Transparent:** Follows the KISS principle for easy understanding and customization.

## Usage

Here is a minimal `docker-compose.yml` example to get you started:

```yaml
---
services:
  mariadb:
    image: mariadb:lts
    restart: unless-stopped
    environment:
      - MYSQL_ROOT_PASSWORD=omeka_s
      - MYSQL_DATABASE=omeka_s
      - MYSQL_USER=omeka_s
      - MYSQL_PASSWORD=omeka_s
    volumes:
      - mariadb_data:/var/lib/mysql

  omeka-s:
    image: erseco/alpine-omeka-s:latest
    build:
      context: .
    restart: unless-stopped
    ports:
      - "8080:8080"
    environment:
      # Omeka S Installation Details
      OMEKA_ADMIN_EMAIL: admin@example.com
      OMEKA_ADMIN_PASSWORD: PLEASE_CHANGEME
      OMEKA_SITE_TITLE: "My Omeka S Site"
      # Database Connection
      DB_HOST: mariadb
      DB_NAME: omeka_s
      DB_USER: omeka_s
      DB_PASSWORD: omeka_s
    volumes:
      - omeka_data:/var/www/html/volume
    depends_on:
      - mariadb

volumes:
  mariadb_data: null
  omeka_data: null
```

To start the services, run:
```bash
docker compose up
```
Once the container is running, Omeka S will be installed and accessible at `http://localhost:8080`.

### Image tags

| Tag | Omeka S | Updated |
|-----|---------|---------|
| `latest`, `4.3` | newest 4.3.x release | on every push to `main` |
| `4.2` | newest 4.2.x release | on every push to `main` |
| `4.1` | 4.1.1, on PHP 8.3 | from the `4.1.x` branch, which is kept apart until 4.1 support ends |
| `develop`, `main`, `beta` | `develop` branch (also tagged with its minor, e.g. `4.4`, until that is released) | on every push to `main` |
| `v4.3.0`, `v4.2.1`, … | that exact release | with the minor tag while it is the newest patch of that minor, then never again |

Use a minor tag (`4.3`) to get the image fixes and features as they land, or a `vX.Y.Z` tag to stay on one Omeka S release. The image behind a tag can change: to pin a build, use its digest (`erseco/alpine-omeka-s@sha256:…`).

<!-- tags:start -->
See the [releases](https://github.com/erseco/alpine-omeka-s/releases) for the current list.
<!-- tags:end -->

## Configuration

You can configure the container using the following environment variables in your `docker-compose.yml` file.

### Build Arguments

| Argument | Description | Default |
|----------|-------------|---------|
| `OMEKA_VERSION` | Omeka S tag to install, or `develop` for the development branch. | `develop` |
| `OMEKA_CLI_VERSION` | Omeka-S-CLI release bundled in the image. | `1.0.1` |
| `OMEKA_CLI_SHA256` | sha256 of that release's `omeka-s-cli.phar`; the build fails if it does not match. | digest of `1.0.1` |

Pinning `OMEKA_CLI_VERSION` keeps image builds reproducible while still allowing explicit CLI upgrades (update `OMEKA_CLI_SHA256` with it).

### Omeka S Installation

| Variable Name          | Description                                | Default      |
|------------------------|--------------------------------------------|--------------|
| `OMEKA_ADMIN_EMAIL`    | Email for the primary administrator user.  | `null`       |
| `OMEKA_ADMIN_PASSWORD` | Password for the administrator.            | `null`       |
| `OMEKA_SITE_TITLE`     | Public title of the Omeka S site.          | `null`       |
| `OMEKA_ADMIN_NAME`     | Name of the administrator.                 | `Site Administrator` |
| `OMEKA_TIMEZONE`       | Installation timezone (e.g., `America/New_York`). | `UTC`        |
| `OMEKA_LOCALE`         | Interface locale for the installation.     | `en_US`      |
| `OMEKA_THEMES`         | List of theme names                        |              |
| `OMEKA_MODULES`        | List of module names                       |              |
| `OMEKA_CSV_IMPORT_FILE`| Path to a CSV file for initial data import.| `null`       |
| `OMEKA_BLUEPRINT`      | Path or URL of an [Omeka S blueprint](#omeka-s-blueprints) to apply at startup. It also installs Omeka S when the `OMEKA_*` variables above do not. | `null` |
| `OMEKA_BLUEPRINT_ON_ERROR` | What to do when the blueprint cannot be applied: `abort` (stop the container) or `warn` (log a warning and keep starting). | `abort` |
| `OMEKA_BLUEPRINT_SKIP` | Comma-separated blueprint phases not to apply (`modules`, `themes`, `files`, `vocabularies`, `resourceTemplates`, `users`, `sites`, `itemSets`, `items`, `settings`). E.g. `files` in a dev stack whose module builds those files locally. `core` is always skipped once Omeka S is installed. | (none) |

**Note:** The Omeka S installation will only run if `OMEKA_ADMIN_EMAIL`, `OMEKA_ADMIN_PASSWORD`, and `OMEKA_SITE_TITLE` are all set, or if an [`OMEKA_BLUEPRINT`](#omeka-s-blueprints) installs it.

### Automatic CSV Import

If you specify the `OMEKA_CSV_IMPORT_FILE` environment variable, the container will automatically import data from the given CSV file at startup.

**Example:**

```yaml
environment:
  OMEKA_CSV_IMPORT_FILE: /path/to/your/data.csv
```

The CSV file should be mounted into the container. For example, you can add this to your `docker-compose.yml`:

```yaml
volumes:
  - ./my-data.csv:/path/to/your/data.csv
```

**CSV Format Recommendations:**

*   **Encoding:** The file must be UTF-8 encoded.
*   **Headers:** Use headers that match Omeka S properties, like `dcterms:title`, `dcterms:creator`, etc., for automatic mapping.
*   For more details, refer to the official [Omeka S CSV Import documentation](https://omeka.org/s/docs/user-manual/modules/csvimport/).

### Database Connection

| Variable Name   | Description                   | Default   |
|-----------------|-------------------------------|-----------|
| `DB_HOST`       | Database host.                | `null`    |
| `DB_USER`       | Database user.                | `null`    |
| `DB_PASSWORD`   | Database password.            | `null`    |
| `DB_NAME`       | Database name.                | `null`    |
| `DB_PORT`       | Database port.                | `3306`    |
| `DB_DRIVER`     | `pdo_sqlite` for [SQLite (experimental)](#sqlite-experimental); MySQL/MariaDB otherwise. | `null` |
| `DB_SQLITE_PATH` | SQLite database file, inside `/var/www/html/volume`. | `/var/www/html/volume/db/omeka.db` |

### PHP & Webserver

| Variable Name         | Description                               | Default      |
|-----------------------|-------------------------------------------|--------------|
| `APPLICATION_ENV`     | Set to `development` for debug mode and to enable OPcache timestamp validation (development mode). | `production` |
| `OPCACHE_ENABLE`      | Set to `0` to configure OPcache for development mode (enables timestamp validation). Note: OPcache remains enabled, but with development-friendly settings. | `1` (production mode) |
| `memory_limit`        | PHP memory limit.                         | `512M`       |
| `upload_max_filesize` | Max size for uploaded files.              | `128M`       |
| `post_max_size`       | Max size of POST data.                    | `128M`       |
| `client_max_body_size`| Nginx max body size for uploads.          | `128M`       |
| `max_execution_time`  | PHP max execution time in seconds.        | `300`        |

### Other Configuration variables

| Variable Name               | Description                                       | Default |
|-----------------------------|---------------------------------------------------|---------|
| PRE_CONFIGURE_COMMANDS      | Commands to run before starting the configuration |         |
| POST_CONFIGURE_COMMANDS     | Commands to run after finishing the configuration |         |

`jq` is available in both hooks, for example to parse `omeka-s-cli ... --json` output.


## Advanced Features

### OPcache Configuration for Development

By default, the image uses production-optimized OPcache settings that do not validate file timestamps, which provides maximum performance but prevents code changes from being immediately visible (requires container restart).

For development workflows where you need code changes to be reflected immediately (e.g., when developing Omeka S modules with mounted volumes), you can enable OPcache timestamp validation using either of these methods:

**Option 1: Using `OPCACHE_ENABLE` variable**
```yaml
environment:
  OPCACHE_ENABLE: "0"  # Configures OPcache for development (enables timestamp validation)
```

**Option 2: Using `APPLICATION_ENV` variable**
```yaml
environment:
  APPLICATION_ENV: development  # Auto-enables timestamp validation
```

When either `OPCACHE_ENABLE=0` or `APPLICATION_ENV=development` is set, the container will configure OPcache to validate file timestamps on every request (`opcache.validate_timestamps=1` and `opcache.revalidate_freq=0`), allowing code changes to be immediately visible without restarting the container.

**Production mode (default):**
- `opcache.enable=1`
- `opcache.validate_timestamps=0` (no timestamp checking for maximum performance)

**Development mode:**
- `opcache.enable=1`
- `opcache.validate_timestamps=1` (checks files on every request)
- `opcache.revalidate_freq=0` (no delay in revalidation)

### Installing Modules and Themes

This image includes the [Omeka-S-CLI](https://github.com/GhentCDH/Omeka-S-Cli) tool, which simplifies the management of modules and themes. You can automatically install them by providing space-separated names in the `OMEKA_MODULES` and `OMEKA_THEMES` environment variables.

**Example:**
```yaml
environment:
  OMEKA_THEMES: "default"
  OMEKA_MODULES: "Common EasyAdmin"
```

### Omeka S Blueprints

> [!WARNING]
> Experimental. Applied with the `blueprint:deploy` command of the bundled `omeka-s-cli` (see `OMEKA_CLI_VERSION`).

A blueprint is a declarative JSON file describing modules, themes, files, vocabularies, resource templates, users, sites and settings, following the shared [Omeka S blueprint specification](https://github.com/omeka-s-contrib/omeka-s-blueprints). The same file can be used with [Omeka S Playground](https://github.com/ateeducacion/omeka-s-playground).

Set `OMEKA_BLUEPRINT` to a path inside the container or a URL:

```yaml
environment:
  OMEKA_BLUEPRINT: /blueprint.json
volumes:
  - ./blueprint.json:/blueprint.json:ro
```

See [`examples/blueprint.json`](examples/blueprint.json):

```json
{
  "$schema": "https://omeka-s-contrib.github.io/omeka-s-blueprints/schema/v0/blueprint-schema.json",
  "install": { "title": "Omeka S Blueprint Site", "locale": "en_US", "timezone": "UTC" },
  "modules": [{ "name": "Common", "state": "activate" }],
  "settings": { "installation_title": "Omeka S Blueprint Site" }
}
```

The blueprint can also install Omeka S. With [SQLite](#sqlite-experimental), one container and one file set up a whole site:

```yaml
services:
  omeka-s:
    image: erseco/alpine-omeka-s:4.3
    ports:
      - "8080:8080"
    environment:
      DB_DRIVER: pdo_sqlite
      OMEKA_ADMIN_EMAIL: admin@example.com
      OMEKA_ADMIN_PASSWORD: PLEASE_CHANGEME
      OMEKA_BLUEPRINT: /blueprint.json
    volumes:
      - omeka_data:/var/www/html/volume
      - ./blueprint.json:/blueprint.json:ro

volumes:
  omeka_data:
```

How it works:

- If `OMEKA_ADMIN_EMAIL`, `OMEKA_ADMIN_PASSWORD` and `OMEKA_SITE_TITLE` are all set, the container installs Omeka S from the `OMEKA_*` variables, as without a blueprint, and the blueprint's `install` block is ignored.
- Otherwise the blueprint installs Omeka S: its core phase takes the title, locale and timezone from `install`, and the administrator from `install.admin`. `OMEKA_ADMIN_NAME`, `OMEKA_ADMIN_EMAIL` and `OMEKA_ADMIN_PASSWORD` override `install.admin` when set, so the password need not be in the blueprint. An administrator password is required, from `OMEKA_ADMIN_PASSWORD` or from `install.admin.password` in a local JSON blueprint (for a URL or a JSONC file, use the variable). Without one, nothing is installed, rather than letting `omeka-s-cli` create the administrator with its default password `admin`, and `OMEKA_BLUEPRINT_ON_ERROR` applies. The database is the one configured from the `DB_*` variables (MySQL/MariaDB or SQLite).
- Once Omeka S is installed, later starts apply the blueprint on top with `omeka-s-cli blueprint:deploy --skip core --force`. A blueprint never resets an installed instance.
- It runs on every start. Deploy is idempotent: existing modules, themes, users, sites, item sets and items (matched by title) are skipped, and settings are re-applied.
- It runs before `OMEKA_THEMES`, `OMEKA_MODULES` and `OMEKA_CSV_IMPORT_FILE`, which keep working.
- With `DB_HOST` set (MySQL/MariaDB), the container first waits, without a time limit, until the database port accepts connections. Then `omeka-s-cli core:status` checks the installation. If it cannot tell (wrong credentials, a missing database), that is an error, never taken for "not installed": nothing is installed over it.
- If the blueprint cannot be applied (that error, no administrator password for a fresh install, the file or URL cannot be read, or the deploy fails), `OMEKA_BLUEPRINT_ON_ERROR` decides: `abort` (default) stops the container, `warn` logs a warning and starts without it, installed or not. Use `warn` with `restart: unless-stopped` to avoid a restart loop. An error while the container installs Omeka S from the `OMEKA_*` variables always stops it.
- To end up with the same administrator in the container and the Playground, leave `OMEKA_SITE_TITLE` unset so `install` is used, or keep the `OMEKA_*` variables in line with it.
- `omeka-s-cli` applies modules, themes, files, vocabularies, resource templates, users, sites (with their permissions), item sets, items and settings. It ignores `users[].settings`.
- `omeka-s-cli` prints the administrator password while it installs Omeka S, so it ends up in the container log, whether the container or the blueprint installs it.
- Playground-only fields (`login`, `landingPage`, `debug`, `phpConstants`) go under `x-playground`, which the container ignores.
- Blueprints may contain passwords (`install.admin.password`, `users[].password`). Do not commit production credentials; create those users out of band instead.

### SQLite (experimental)

> [!WARNING]
> For development, demos and CI only. Do not run production sites on SQLite: Omeka S supports only MySQL and MariaDB, and SQLite allows a single writer at a time.

With `DB_DRIVER: pdo_sqlite`, Omeka S stores its data in a SQLite file in the volume, so the `omeka-s` container is all you need:

```yaml
services:
  omeka-s:
    image: erseco/alpine-omeka-s:4.3
    ports:
      - "8080:8080"
    environment:
      OMEKA_ADMIN_EMAIL: admin@example.com
      OMEKA_ADMIN_PASSWORD: PLEASE_CHANGEME
      OMEKA_SITE_TITLE: "Omeka S SQLite Demo"
      DB_DRIVER: pdo_sqlite
    volumes:
      - omeka_data:/var/www/html/volume

volumes:
  omeka_data:
```

How it works:

- Omeka S has no SQLite support of its own, and the image does not change its code. [MySQL SQLite Bridge](https://github.com/erseco/mysql-sqlite-bridge) takes the place of the MySQL driver: Omeka S and its modules keep sending MySQL statements, and the library runs them on the SQLite file. It is only used with `DB_DRIVER: pdo_sqlite`; with MySQL or MariaDB the image uses PHP's own driver.
- At startup, the container does not wait for `DB_HOST`. It writes a `database.ini` with the `DB_SQLITE_PATH` file, and installs Omeka S into it. The file must be inside `/var/www/html/volume`, so it survives the container.
- `OMEKA_BLUEPRINT`, `OMEKA_THEMES`, `OMEKA_MODULES` and `OMEKA_CSV_IMPORT_FILE` work as usual, so a blueprint can install and set up a whole site in one container. Only some of MySQL's spatial functions exist: with the Mapping module an item can have a location and be searched by distance, but the block of grouped maps fails.

Limitations:

- The `db:export`, `db:import` and `db:clear` commands of `omeka-s-cli` need MySQL/MariaDB, and refuse a SQLite `database.ini`.
- There is no migration between SQLite and MySQL/MariaDB.
- SQLite sites created by earlier versions of this image, which patched Omeka S instead, cannot be used. The container stops with an error and does not change their data: start a new site with another `DB_SQLITE_PATH` or a new volume, or go back to the last image that can read them. No tag points to it any more, so use its digest:

  | Omeka S | Last image with the earlier SQLite support |
  |---------|--------------------------------------------|
  | 4.3.0 | `erseco/alpine-omeka-s@sha256:a6a281d8fd5016633d8ffd60cefd00e2343a934fb4104c3e3f30bc8dc2a058d3` |
  | 4.2.1 | `erseco/alpine-omeka-s@sha256:9f3d36515e59a1133784b69702a223eb16d4e9a49c77515b28f97f9f5e96f174` |
  | 4.1.1 | `erseco/alpine-omeka-s@sha256:201f51e91698b4c16e2499b3f715b041f89c1d5c0bbbcce629bbb58ed35cd673` |

### Advanced Management with `omeka-s-cli`

For more advanced tasks, you can use `omeka-s-cli` directly within the container. This allows you to list, install, uninstall, and manage modules and themes.

**Example Commands:**

*   **List all installed modules:**
    ```bash
    docker compose exec omeka-s omeka-s-cli module:list
    ```

*   **Install a new theme:**
    ```bash
    docker compose exec omeka-s omeka-s-cli theme:download foundation
    ```

After changing the version, rebuild the image:
```bash
docker compose build omeka-s
```


### Automatic CSV Import (`OMEKA_CSV_IMPORT_FILE`)

If you set `OMEKA_CSV_IMPORT_FILE`, the container will import data at startup using the **CSVImport** module and the bundled `import_cli.php`. The importer is configured as an **upsert**:

- If an item with the same **title** (`dcterms:title`) already exists, it will be **updated**.
- If not found, a **new item** will be **created**.

#### How to enable

```yaml
services:
  omeka-s:
    environment:
      # ...
      OMEKA_CSV_IMPORT_FILE: /data/sample_data.csv
    volumes:
      - ./data:/data:ro
````

> The entrypoint ensures the `CSVImport` module is present and runs the import once on startup.
> The importer makes a **temporary copy** of your CSV before dispatching the job, so your original file is not deleted.

#### Expected CSV format

* **Encoding:** UTF-8 (no BOM).
* **Delimiter:** `,` (comma).
* **Quote:** `"` (double quote).
* **Escape:** `\` (backslash).
* **Header row:** required.

Minimum headers supported by the default mapping included in this image:

| Column Name           | Required | Purpose                                                         |
| --------------------- | -------- | --------------------------------------------------------------- |
| `dcterms:title`       | Yes      | Used as the **identifier** for upsert (update vs create).       |
| `dcterms:creator`     | No       | Creator (example mapping).                                      |
| `dcterms:description` | No       | Description (example mapping).                                  |
| `media_url`           | No       | A direct URL to a media file; ingested with the `url` ingester. |

**Upsert behavior:**

* Action: `update`
* Identifier property: `dcterms:title`
* If no match by title: `create`

If multiple items share the same title, the module’s default lookup can update the first match. Prefer unique titles for deterministic results.

#### Example CSV

```csv
dcterms:title,dcterms:creator,dcterms:description,media_url
Eiffel Tower,Gustave Eiffel,"A wrought-iron lattice tower in Paris, France.",https://upload.wikimedia.org/wikipedia/commons/a/a8/Tour_Eiffel_Wikimedia_Commons.jpg
Mona Lisa,Leonardo da Vinci,"A portrait painting by the Italian Renaissance artist.",https://upload.wikimedia.org/wikipedia/commons/thumb/e/ec/Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg/800px-Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg
Statue of Liberty,Frédéric Auguste Bartholdi,"A neoclassical sculpture on Liberty Island, New York Harbor.",https://upload.wikimedia.org/wikipedia/commons/a/a1/Statue_of_Liberty_7.jpg
```

#### What the importer does under the hood

* Loads Omeka S and the `CSVImport` module.
* Authenticates using the admin configured during installation.
* Reads the header row to build the column list.
* Applies a built-in mapping:

  * `dcterms:title` → property id `1`
  * `dcterms:creator` → property id `2`
  * `dcterms:description` → property id `4`
  * `media_url` → ingester `url`
* Dispatches `CSVImport\Job\Import` with:

  * `action=update`
  * `identifier_property=dcterms:title`
  * `action_unidentified=create`
  * batches of `rows_by_batch=20`


### Running Commands as Root

If you need to run commands as `root` inside the container (e.g., to install system packages), use `docker compose exec`:

```bash
docker compose exec --user root omeka-s sh
```
