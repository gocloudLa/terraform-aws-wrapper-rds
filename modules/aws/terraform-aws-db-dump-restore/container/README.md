# Container entrypoint scripts

Shell scripts used by AWS Image Builder to build the ECR images.

**Parent images** (same as dump-create), tagged with `engine_major_version`:

| Engine | Parent image |
|--------|----------------|
| MySQL | `mysql:<major>` (`mysql` client) |
| MariaDB | `mariadb:<major>` (`mariadb` client) |
| PostgreSQL | `postgres:<major>` (`psql`) |

Terraform embeds each entrypoint inline (gzip + base64). Dependencies are
installed with `apt-get` or `microdnf`/`dnf`/`yum`, and AWS CLI v2 via the official zip
installer.

| Script | Engine |
|--------|--------|
| `dump-restore-mysql.sh` | MySQL / MariaDB |
| `dump-restore-postgres.sh` | PostgreSQL |

Restore jobs are on-demand via Batch SubmitJob and are never retried
automatically. At runtime the restore only reads from S3.

**Databases:** `DATABASES_CONFIG` is a JSON object keyed by target database, with the S3
`prefix` of its source, the `custom_scripts_uri`, the `owner`, the `quarantine_user` and
`quarantine_kill_sessions`. The script receives the names to restore as its argument
(`db1,db2` or `all`), taken from the Batch job parameter `databases`. Without it, the
database is restored only if it is the only one configured.

Every selected database is checked, and its custom scripts downloaded, before any of
them is touched. They are restored one by one and the job stops at the first failure;
the last log line says which ones were restored, failed or not attempted. The
quarantined user is always released.

**Custom scripts:** the `.sql` files at the top level of `custom_scripts_uri` run after
the restore, as the admin user. Each database has its own directory, and if any download
fails the job stops before touching any database. The URI points to the bucket of the
restore when the database has `local_path_custom_scripts`. Otherwise it is empty
and nothing runs.

**PostgreSQL permissions:** dumps carry no owners or `GRANT`s.
- `restore_owner` (`owner` inside `databases`): the database and all its objects are created as that user, which
  needs no `GRANT`. The user must exist; this is checked before the database is dropped.
- Custom scripts: for several users or roles. They run last.

Both can be used together.
