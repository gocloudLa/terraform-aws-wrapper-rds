#!/usr/bin/env bash
# Usage: dump-create.sh [all | db1,db2,...]
# Without arguments, every database in DATABASES_CONFIG is dumped.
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

require_env SECRET_NAME
require_env BUCKET_NAME
require_env BACKUP_LATEST_NAME
require_env DATABASES_CONFIG
require_env POSTGRES_PASSWORD

shopt -s globstar nullglob

# Reads a setting of the current database from DATABASES_CONFIG.
db_setting() {
  jq -er --arg db "${CURRENT_DB}" --arg key "$1" '.[$db][$key] | tostring' <<< "${DATABASES_CONFIG}"
}

# Fills SELECTED with the requested databases, or exits if any name is not valid.
select_databases() {
  local requested="$1" name
  local available=() names=()
  if ! jq -e 'type == "object" and length > 0' <<< "${DATABASES_CONFIG}" >/dev/null 2>&1; then
    log_error "DATABASES_CONFIG is not a JSON object with at least one database"
    exit 1
  fi
  mapfile -t available < <(jq -r 'keys[]' <<< "${DATABASES_CONFIG}")

  SELECTED=()
  if [[ -z "${requested}" || "${requested}" == "all" || "${requested}" == "Ref::databases" ]]; then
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
log "Databases to dump: ${SELECTED[*]}"

PGUSER="${POSTGRES_USER:-postgres}"
DOCKER_ENTRYPOINT="$(command -v docker-entrypoint.sh || echo /usr/local/bin/docker-entrypoint.sh)"

start_local_postgres() {
  if pg_isready -h 127.0.0.1 -U "${PGUSER}" >/dev/null 2>&1; then
    return 0
  fi

  "${DOCKER_ENTRYPOINT}" postgres -c listen_addresses=127.0.0.1 &
  local engine_pid=$!
  until pg_isready -h 127.0.0.1 -U "${PGUSER}" >/dev/null 2>&1; do
    if ! kill -0 "${engine_pid}" 2>/dev/null; then
      echo "local PostgreSQL exited before becoming ready" >&2
      return 1
    fi
    sleep 2
  done
}

run_cmd "Starting local PostgreSQL" start_local_postgres
log "Local PostgreSQL is ready"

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

# Used by the local engine. Only dump_remote_database overrides it.
export PGPASSWORD="${POSTGRES_PASSWORD}"
LOCAL_PSQL=(psql -h 127.0.0.1 -U "${PGUSER}" -v ON_ERROR_STOP=1)

SANITIZE_SCRIPTS_DIR="/tmp/sanitize_scripts"
SANITIZE_SCRIPTS=()
RAW_DUMP="/tmp/raw_dump.sql"
FINAL_DUMP="/tmp/final_dump.sql"

load_database_settings() {
  S3_PREFIX="$(db_setting prefix)" &&
    LOCAL_DB_NAME="$(db_setting local_name)" &&
    SANITIZE_SCRIPTS_COUNT="$(db_setting sanitize_count)" || return
  if [[ ! "${SANITIZE_SCRIPTS_COUNT}" =~ ^[0-9]+$ ]]; then
    echo "sanitize_count must be a number, got '${SANITIZE_SCRIPTS_COUNT}'" >&2
    return 1
  fi
}

# Fails closed: when sanitization is configured, nothing is dumped or uploaded
# unless every expected script was downloaded.
download_sanitize_scripts() {
  mkdir -p "${SANITIZE_SCRIPTS_DIR}" || return
  aws s3 sync "s3://${BUCKET_NAME}/${S3_PREFIX}sanitize_scripts/" "${SANITIZE_SCRIPTS_DIR}/" --only-show-errors || return

  local LC_ALL=C
  SANITIZE_SCRIPTS=("${SANITIZE_SCRIPTS_DIR}"/**/*.sql)
  if [[ "${#SANITIZE_SCRIPTS[@]}" -lt "${SANITIZE_SCRIPTS_COUNT}" ]]; then
    echo "expected ${SANITIZE_SCRIPTS_COUNT} sanitization scripts, found ${#SANITIZE_SCRIPTS[@]}" >&2
    return 1
  fi
}

# Owners and GRANTs are dropped: the roles do not exist in the local engine. They are
# set at restore time with an owner or with the custom scripts of the restore.
dump_remote_database() {
  PGPASSWORD="${RDS_PASS}" pg_dump \
    -h "${RDS_HOST}" \
    -p "${RDS_PORT}" \
    -U "${RDS_USER}" \
    -F p \
    --no-owner \
    --no-acl \
    "${CURRENT_DB}" \
    -f "${RAW_DUMP}"
}

restore_raw_dump_locally() {
  "${LOCAL_PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS \"${LOCAL_DB_NAME}\";" &&
    "${LOCAL_PSQL[@]}" -d postgres -c "CREATE DATABASE \"${LOCAL_DB_NAME}\";" &&
    "${LOCAL_PSQL[@]}" -d "${LOCAL_DB_NAME}" -f "${RAW_DUMP}"
}

run_sanitize_scripts() {
  local script
  for script in "${SANITIZE_SCRIPTS[@]}"; do
    log "Running ${script#"${SANITIZE_SCRIPTS_DIR}"/}"
    "${LOCAL_PSQL[@]}" -d "${LOCAL_DB_NAME}" -f "${script}" || return
  done
}

dump_local_database() {
  pg_dump \
    -h 127.0.0.1 \
    -U "${PGUSER}" \
    -F p \
    --no-owner \
    --no-acl \
    "${LOCAL_DB_NAME}" \
    -f "${FINAL_DUMP}"
}

upload_dumps() {
  aws s3 cp "${FINAL_DUMP}" "s3://${BUCKET_NAME}/${HISTORY_KEY}" &&
    aws s3 cp "${FINAL_DUMP}" "s3://${BUCKET_NAME}/${LATEST_KEY}"
}

# Runs in a subshell: run_cmd exits on failure without stopping the other databases.
dump_database() {
  CURRENT_DB="$1"
  run_cmd "Loading settings" load_database_settings
  LATEST_KEY="${S3_PREFIX}${BACKUP_LATEST_NAME}"
  HISTORY_KEY="${S3_PREFIX}history/$(TZ='America/Argentina/Buenos_Aires' date +%Y-%m-%d_%H-%M).sql"

  if [[ "${SANITIZE_SCRIPTS_COUNT}" -gt 0 ]]; then
    run_cmd "Step 1/6: downloading sanitization scripts from s3://${BUCKET_NAME}/${S3_PREFIX}sanitize_scripts/" download_sanitize_scripts
  else
    log "Step 1/6: no sanitization scripts configured, the dump will be published UNSANITIZED"
  fi

  run_cmd "Step 2/6: dumping remote database from ${RDS_HOST}" dump_remote_database
  run_cmd "Step 3/6: restoring dump into local database ${LOCAL_DB_NAME}" restore_raw_dump_locally

  if [[ "${SANITIZE_SCRIPTS_COUNT}" -gt 0 ]]; then
    run_cmd "Step 4/6: running sanitization scripts" run_sanitize_scripts
  else
    log "Step 4/6: no sanitization scripts configured, skipping"
  fi

  run_cmd "Step 5/6: dumping local database" dump_local_database
  run_cmd "Step 6/6: uploading dump to s3://${BUCKET_NAME}/${HISTORY_KEY} and ${LATEST_KEY}" upload_dumps

  if [[ "${SANITIZE_SCRIPTS_COUNT}" -gt 0 ]]; then
    log "Dump pipeline completed successfully (${#SANITIZE_SCRIPTS[@]} sanitization scripts applied)"
  else
    log "Dump pipeline completed successfully (published UNSANITIZED)"
  fi
}

# Leaves no data, scripts or disk usage for the next database.
cleanup_database() {
  local local_name
  local_name="$(CURRENT_DB="$1" db_setting local_name)" || return
  rm -rf "${RAW_DUMP}" "${FINAL_DUMP}" "${SANITIZE_SCRIPTS_DIR}" &&
    "${LOCAL_PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS \"${local_name}\";"
}

FAILED=()
FINAL_EXIT_CODE=0
for database in "${SELECTED[@]}"; do
  exit_code=0
  ( dump_database "${database}" ) || exit_code=$?
  if [[ "${exit_code}" -ne 0 ]]; then
    FAILED+=("${database}")
    FINAL_EXIT_CODE="${exit_code}"
  fi
  run_cmd "Cleaning up local copy of ${database}" cleanup_database "${database}"
done

if [[ "${FINAL_EXIT_CODE}" -ne 0 ]]; then
  log_error "${#FAILED[@]} of ${#SELECTED[@]} databases failed: ${FAILED[*]}"
  exit "${FINAL_EXIT_CODE}"
fi
log "All databases dumped successfully: ${SELECTED[*]}"
