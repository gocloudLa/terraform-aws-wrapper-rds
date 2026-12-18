# Container entrypoint scripts

Shell scripts used by AWS Image Builder to build the ECR images.

**Parent images** (same for dump-create and dump-restore), tagged with
`engine_major_version` so the client tools match the server:

| Engine | Parent image |
|--------|----------------|
| MySQL | `mysql:<major>` (`mysqldump` / `mysql` client) |
| MariaDB | `mariadb:<major>` (`mariadb-dump` / `mariadb` client) |
| PostgreSQL | `postgres:<major>` (`pg_dump` / `psql`) |

Terraform embeds each entrypoint inline in the Image Builder component (gzip +
base64, because the document is limited to 16000 characters). Dependencies are installed with `apt-get` (Debian/Ubuntu) or
`microdnf`/`dnf`/`yum` (Oracle Linux, used by `mysql`). AWS CLI v2 is installed via the
official zip installer, not the deprecated `awscli` apt package.

| Script | Engine |
|--------|--------|
| `dump-create-mysql.sh` | MySQL / MariaDB |
| `dump-create-postgres.sh` | PostgreSQL |

`dump-create-mysql.sh` uses `mariadb-dump` when present. MySQL-only flags
(`--set-gtid-purged`, `--skip-definer`) are applied only if the installed binary
supports them.

**Databases:** `DATABASES_CONFIG` is a JSON object keyed by database name, with the S3
`prefix` (empty for `db_name`, `<db>/` for `databases`), the `local_name` and the
`sanitize_count`. The script receives the names to dump as its argument (`db1,db2` or
`all`), taken from the Batch job parameter `databases`. The schedule submits one job per
database; a job without the parameter dumps all of them one by one. A database that fails
does not stop the others, but the job ends with an error.

**Sanitization:** the job downloads `<prefix>sanitize_scripts/` from the dump bucket and
runs every `.sql` file, recursively and in path order. `sanitize_count` is the number of
files Terraform uploaded: if fewer are found, or any of them fails, that database fails
and its dump is not uploaded. With `0`, the dump is published unsanitized.

**Grants:** PostgreSQL dumps use `--no-acl`, because the roles do not exist in the
local engine. Put the `GRANT` statements in the custom scripts of dump-restore, which
run after the restore.

Images are built on `terraform apply` when `build_container_image = true`.
