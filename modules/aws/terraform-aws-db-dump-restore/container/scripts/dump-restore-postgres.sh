#!/usr/bin/env bash
# Usage: dump-restore.sh [all | db1,db2,...]
# Without arguments, the database is restored only if it is the only one configured.
set -euo pipefail

CURRENT_DB=""

log() {
  echo "[$(date -Iseconds)]${CURRENT_DB:+ [${CURRENT_DB}]} $*"
}

log_error() {
  echo "[$(date -Iseconds)]${CURRENT_DB:+ [${CURRENT_DB}]} ERROR: $*" >&2
}

on_error() {
  local exit_code=$?
  log_error "unexpected failure at line ${1} (exit code ${exit_code})"
  exit "${exit_code}"
}

trap 'on_error ${LINENO}' ERR

# Runs a step and exits with its real exit code when it fails. errexit is ignored
# inside the step, so steps with several commands must chain them with && or return.
run_cmd() {
  local description="$1"
  shift
  log "${description}"
  local err_file exit_code=0
  err_file="$(mktemp)"
  "$@" 2>"${err_file}" || exit_code=$?
  if [[ "${exit_code}" -ne 0 ]]; then
    while IFS= read -r line || [[ -n "${line}" ]]; do
      log_error "${line}"
    done < "${err_file}"
    log_error "${description} — failed (exit code ${exit_code})"
    rm -f "${err_file}"
    exit "${exit_code}"
  fi
  rm -f "${err_file}"
}

require_env() {
  local name="$1"
  if [[ -z "${!name:-}" ]]; then
    log_error "required environment variable ${name} is not set"
    exit 1
  fi
}

# Keep the real stderr: a step may exit while its stderr is redirected by run_cmd.
exec 3>&2

QUARANTINE_APPLIED=false
RESTORE_STARTED=false
RESTORED=()
PENDING=()

on_exit() {
  local exit_code=$?
  exec 2>&3
  if [[ "${QUARANTINE_APPLIED}" == true ]]; then
    release_quarantine_user || log_error "failed to release quarantine user access — manual intervention may be required"
  fi
  if [[ "${exit_code}" -ne 0 && "${RESTORE_STARTED}" == true ]]; then
    log_error "restore stopped — restored: ${RESTORED[*]:-none} | failed: ${CURRENT_DB:-none} | not attempted: ${PENDING[*]:-none}"
  fi
}

trap on_exit EXIT
# AWS Batch stops the container on timeout or termination, 30 seconds before SIGKILL.
# The postgres image sets STOPSIGNAL to SIGINT, so both signals are handled.
trap 'exit 143' TERM INT

# Runs a long step in the background so that SIGTERM is handled right away and
# the quarantine is released in time.
run_interruptible() {
  "$@" &
  wait "$!"
}

require_env SECRET_NAME
require_env BUCKET_NAME
require_env BUCKET_BACKUP_FILE
require_env DATABASES_CONFIG

# Reads a setting of the current database from DATABASES_CONFIG.
db_setting() {
  jq -er --arg db "${CURRENT_DB}" --arg key "$1" '.[$db][$key] | tostring' <<< "${DATABASES_CONFIG}"
}

# Fills SELECTED with the requested databases, or exits if any name is not valid.
# A restore drops data: "all" has to be requested explicitly.
select_databases() {
  local requested="$1" name
  local available=() names=()
  if ! jq -e 'type == "object" and length > 0' <<< "${DATABASES_CONFIG}" >/dev/null 2>&1; then
    log_error "DATABASES_CONFIG is not a JSON object with at least one database"
    exit 1
  fi
  mapfile -t available < <(jq -r 'keys[]' <<< "${DATABASES_CONFIG}")

  SELECTED=()
  if [[ -z "${requested}" || "${requested}" == "none" || "${requested}" == "Ref::databases" ]]; then
    if [[ "${#available[@]}" -ne 1 ]]; then
      log_error "several databases are configured, set the job parameter 'databases' to one name, several separated by commas, or all — available: ${available[*]}"
      exit 1
    fi
    requested="all"
  fi
  if [[ "${requested}" == "all" ]]; then
    SELECTED=("${available[@]}")
    return
  fi

  IFS=',' read -ra names <<< "${requested// /}"
  for name in "${names[@]}"; do
    if [[ -z "${name}" || " ${available[*]} " != *" ${name} "* ]]; then
      log_error "database '${name}' is not configured, available: ${available[*]}"
      exit 1
    fi
    if [[ " ${SELECTED[*]:-} " == *" ${name} "* ]]; then
      log_error "database '${name}' was requested more than once"
      exit 1
    fi
    SELECTED+=("${name}")
  done
}

select_databases "${1:-}"
log "Databases to restore: ${SELECTED[*]}"

load_database_settings() {
  CUSTOM_SCRIPTS_DIR="/tmp/custom_scripts/${CURRENT_DB}"
  S3_PREFIX="$(db_setting prefix)" &&
    CUSTOM_SCRIPTS_URI="$(db_setting custom_scripts_uri)" &&
    RESTORE_OWNER="$(db_setting owner)" &&
    QUARANTINE_USER="$(db_setting quarantine_user)" &&
    QUARANTINE_KILL_SESSIONS="$(db_setting quarantine_kill_sessions)" || return
  # PostgreSQL roles have no host: accept the MySQL-style user@host and drop the host.
  QUARANTINE_USER="${QUARANTINE_USER%%@*}"
  # Restoring as the admin user is the default, so naming it explicitly changes nothing.
  if [[ "${RESTORE_OWNER}" == "${RDS_USER}" ]]; then
    RESTORE_OWNER=""
  fi
}

# NOLOGIN blocks new logins on the whole instance, like ACCOUNT LOCK in MySQL.
# Revoking CONNECT is not enough: PUBLIC keeps it by default.
lock_quarantine_user() {
  "${PSQL[@]}" -d postgres -c "ALTER ROLE \"${QUARANTINE_USER}\" NOLOGIN;"
}

release_quarantine_user() {
  "${PSQL[@]}" -d postgres -c "ALTER ROLE \"${QUARANTINE_USER}\" LOGIN;" &&
    QUARANTINE_APPLIED=false
}

terminate_db_sessions() {
  local only_user="${1:-}"
  local sql="SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${CURRENT_DB}' AND pid <> pg_backend_pid()"
  if [[ -n "${only_user}" ]]; then
    sql+=" AND usename = '${only_user}'"
  fi
  "${PSQL[@]}" -d postgres -c "${sql};"
}

BACKUP_LOCAL_PATH="/tmp/latest_backup.dump"

load_rds_secret() {
  SECRET_JSON="$(aws secretsmanager get-secret-value \
    --secret-id "${SECRET_NAME}" \
    --query SecretString \
    --output text)"
}

run_cmd "Fetching RDS credentials from Secrets Manager" load_rds_secret

RDS_HOST="$(echo "${SECRET_JSON}" | jq -r '.host')"
RDS_USER="$(echo "${SECRET_JSON}" | jq -r '.username')"
RDS_PASS="$(echo "${SECRET_JSON}" | jq -r '.password')"
RDS_PORT="$(echo "${SECRET_JSON}" | jq -r '.port // "5432"')"

export PGPASSWORD="${RDS_PASS}"
PSQL=(psql -h "${RDS_HOST}" -p "${RDS_PORT}" -U "${RDS_USER}" -v ON_ERROR_STOP=1)

# Runs for every selected database before any of them is locked or dropped. The admin
# user is not a superuser in RDS: it must be a member of the owner role to create
# objects on its behalf.
preflight() {
  load_database_settings || return
  if ! aws s3 ls "s3://${BUCKET_NAME}/${S3_PREFIX}${BUCKET_BACKUP_FILE}" >/dev/null; then
    echo "backup s3://${BUCKET_NAME}/${S3_PREFIX}${BUCKET_BACKUP_FILE} not found" >&2
    return 1
  fi
  if [[ -n "${QUARANTINE_USER}" ]]; then
    if [[ "${QUARANTINE_USER}" == "${RDS_USER}" ]]; then
      echo "quarantine user ${QUARANTINE_USER} is the user running the restore, refusing to lock it" >&2
      return 1
    fi
    local found
    found="$("${PSQL[@]}" -d postgres -tAc "SELECT COUNT(*) FROM pg_roles WHERE rolname = '${QUARANTINE_USER}';")" || return
    if [[ "${found}" != "1" ]]; then
      echo "quarantine user ${QUARANTINE_USER} does not exist" >&2
      return 1
    fi
  fi
  if [[ -n "${RESTORE_OWNER}" ]]; then
    "${PSQL[@]}" -d postgres \
      -c "GRANT \"${RESTORE_OWNER}\" TO CURRENT_USER;" \
      -c "SET ROLE \"${RESTORE_OWNER}\";"
  fi
}

download_backup() {
  aws s3 cp "s3://${BUCKET_NAME}/${S3_PREFIX}${BUCKET_BACKUP_FILE}" "${BACKUP_LOCAL_PATH}"
}

# A failed sync stops the job before any database is touched.
download_custom_scripts() {
  aws s3 sync "${CUSTOM_SCRIPTS_URI}" "${CUSTOM_SCRIPTS_DIR}/" --only-show-errors
}

recreate_database() {
  local owner_clause=""
  if [[ -n "${RESTORE_OWNER}" ]]; then
    owner_clause=" OWNER \"${RESTORE_OWNER}\""
  fi
  "${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS \"${CURRENT_DB}\";" &&
    "${PSQL[@]}" -d postgres -c "CREATE DATABASE \"${CURRENT_DB}\"${owner_clause};"
}

# Some extensions can only be created by the admin user, so those statements run
# outside the owner role. pg_dump writes them before any table data: the range stops
# at the first COPY to never alter rows.
run_extensions_as_admin() {
  local set_role="SET ROLE \"${RESTORE_OWNER}\";"
  sed -E "1,/^COPY .* FROM stdin;\$/ s/^(CREATE|COMMENT ON) EXTENSION .*;\$/RESET ROLE;\n&\n${set_role}/" "${BACKUP_LOCAL_PATH}"
}

restore_backup() {
  if [[ -z "${RESTORE_OWNER}" ]]; then
    "${PSQL[@]}" -d "${CURRENT_DB}" -f "${BACKUP_LOCAL_PATH}"
    return
  fi
  run_extensions_as_admin | "${PSQL[@]}" -d "${CURRENT_DB}" -c "SET ROLE \"${RESTORE_OWNER}\";" -f -
}

# Runs as the admin user, also when the database has an owner.
run_custom_scripts() {
  cat "${CUSTOM_SCRIPTS_DIR}"/*.sql | "${PSQL[@]}" -d "${CURRENT_DB}"
}

restore_database() {
  run_cmd "Loading settings" load_database_settings
  run_cmd "Downloading backup s3://${BUCKET_NAME}/${S3_PREFIX}${BUCKET_BACKUP_FILE}" download_backup

  if [[ -n "${QUARANTINE_USER}" ]]; then
    # Set before locking, so a SIGTERM received meanwhile also releases the user.
    QUARANTINE_APPLIED=true
    run_cmd "Quarantining user ${QUARANTINE_USER}" lock_quarantine_user
    run_cmd "Killing sessions for user ${QUARANTINE_USER}" terminate_db_sessions "${QUARANTINE_USER}"
    if [[ "${QUARANTINE_KILL_SESSIONS}" == "true" ]]; then
      run_cmd "Killing all sessions" terminate_db_sessions
    fi
  fi

  run_cmd "Dropping and recreating database (owner: ${RESTORE_OWNER:-${RDS_USER}})" recreate_database
  run_cmd "Restoring backup" run_interruptible restore_backup

  if compgen -G "${CUSTOM_SCRIPTS_DIR}/*.sql" > /dev/null; then
    run_cmd "Executing custom scripts" run_interruptible run_custom_scripts
  fi

  if [[ "${QUARANTINE_APPLIED}" == true ]]; then
    run_cmd "Releasing quarantine for user ${QUARANTINE_USER}" release_quarantine_user
  fi

  rm -f "${BACKUP_LOCAL_PATH}"
  log "Restore completed successfully"
}

for CURRENT_DB in "${SELECTED[@]}"; do
  run_cmd "Checking that the restore can run" preflight
  if [[ -n "${CUSTOM_SCRIPTS_URI}" ]]; then
    run_cmd "Downloading custom scripts from ${CUSTOM_SCRIPTS_URI}" download_custom_scripts
  fi
done

RESTORE_STARTED=true
PENDING=("${SELECTED[@]}")
for CURRENT_DB in "${SELECTED[@]}"; do
  PENDING=("${PENDING[@]:1}")
  restore_database
  RESTORED+=("${CURRENT_DB}")
done
CURRENT_DB=""

log "All databases restored successfully: ${RESTORED[*]}"
