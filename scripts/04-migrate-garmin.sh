#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${HOME}/SelfHostPodman"
DB_NAME="${DB_NAME:-GarminStats}"
INFLUX_CONTAINER="${INFLUX_CONTAINER:-influxdb}"
FETCH_CONTAINER="${FETCH_CONTAINER:-garmin-fetch-data}"

usage() {
    cat <<EOF
Usage:
  $(basename "$0") backup [output_archive_path]
      Run on your local Docker VM to export InfluxDB (${DB_NAME}) and Garmin OAuth tokens
      into a portable .tar.gz archive (default: ./garmin-migration-backup.tar.gz).

      Optional environment overrides:
        INFLUX_CONTAINER   Docker InfluxDB container name (default: influxdb)
        FETCH_CONTAINER    Docker fetcher container name (default: garmin-fetch-data)
        DB_NAME            InfluxDB database name (default: GarminStats)
        GARMIN_DIR         Path to local garmin-grafana repo/folder containing garminconnect-tokens

  $(basename "$0") restore <backup_archive.tar.gz>
      Run on rutabega (after running 03-install-quadlets.sh) to restore the Garmin
      OAuth tokens and InfluxDB database into the Podman Quadlet services.
EOF
}

cmd_backup() {
    local out_archive="${1:-./garmin-migration-backup.tar.gz}"
    local stage_dir
    stage_dir="$(mktemp -d)"
    trap 'rm -rf "$stage_dir"' EXIT

    mkdir -p "${stage_dir}/influxdb_backup" "${stage_dir}/tokens"

    if ! command -v docker >/dev/null 2>&1; then
        echo "ERROR: 'docker' command not found. Run 'backup' on the local Docker VM." >&2
        exit 1
    fi

    echo "=== Step 1: Backing up InfluxDB database '${DB_NAME}' from container '${INFLUX_CONTAINER}' ==="
    docker exec "${INFLUX_CONTAINER}" rm -rf /tmp/influxdb_backup
    docker exec "${INFLUX_CONTAINER}" influxd backup -portable -db "${DB_NAME}" /tmp/influxdb_backup
    docker cp "${INFLUX_CONTAINER}:/tmp/influxdb_backup/." "${stage_dir}/influxdb_backup/"
    docker exec "${INFLUX_CONTAINER}" rm -rf /tmp/influxdb_backup

    if [ -z "$(ls -A "${stage_dir}/influxdb_backup" 2>/dev/null)" ]; then
        echo "ERROR: InfluxDB backup directory is empty. Verify container '${INFLUX_CONTAINER}' and DB '${DB_NAME}'." >&2
        exit 1
    fi

    echo "=== Step 2: Copying Garmin Connect OAuth tokens ==="
    local copied_tokens=false
    if docker inspect "${FETCH_CONTAINER}" >/dev/null 2>&1; then
        if docker cp "${FETCH_CONTAINER}:/home/appuser/.garminconnect/." "${stage_dir}/tokens/" 2>/dev/null && \
           [ -n "$(ls -A "${stage_dir}/tokens" 2>/dev/null)" ]; then
            echo "Copied tokens from ${FETCH_CONTAINER}:/home/appuser/.garminconnect"
            copied_tokens=true
        elif docker cp "${FETCH_CONTAINER}:/root/.garminconnect/." "${stage_dir}/tokens/" 2>/dev/null && \
             [ -n "$(ls -A "${stage_dir}/tokens" 2>/dev/null)" ]; then
            echo "Copied tokens from ${FETCH_CONTAINER}:/root/.garminconnect"
            copied_tokens=true
        fi
    fi

    if [ "${copied_tokens}" = false ]; then
        local local_tokens_dir=""
        if [ -n "${GARMIN_DIR:-}" ] && [ -d "${GARMIN_DIR}/garminconnect-tokens" ]; then
            local_tokens_dir="${GARMIN_DIR}/garminconnect-tokens"
        elif [ -d "./garminconnect-tokens" ]; then
            local_tokens_dir="./garminconnect-tokens"
        fi

        if [ -n "${local_tokens_dir}" ] && [ -n "$(ls -A "${local_tokens_dir}" 2>/dev/null)" ]; then
            cp -a "${local_tokens_dir}/." "${stage_dir}/tokens/"
            echo "Copied tokens from host directory: ${local_tokens_dir}"
            copied_tokens=true
        fi
    fi

    if [ "${copied_tokens}" = false ]; then
        echo "WARNING: No Garmin Connect OAuth tokens were found in '${FETCH_CONTAINER}' or 'garminconnect-tokens/'."
        echo "         You will need to authenticate interactively once on rutabega after restoring."
    fi

    echo "=== Step 3: Creating migration archive '${out_archive}' ==="
    mkdir -p "$(dirname "${out_archive}")"
    tar -czf "${out_archive}" -C "${stage_dir}" influxdb_backup tokens

    echo ""
    echo "Backup complete: ${out_archive}"
    echo "Next steps:"
    echo "  1. Copy this archive to rutabega:"
    echo "       scp \"${out_archive}\" agortmaker@rutabega.lab.gorkster.net:~/"
    echo "  2. On rutabega, ensure Quadlets are installed and run:"
    echo "       ~/SelfHostPodman/scripts/03-install-quadlets.sh"
    echo "       ~/SelfHostPodman/scripts/04-migrate-garmin.sh restore ~/$(basename "${out_archive}")"
}

cmd_restore() {
    local archive="${1:-}"
    if [ -z "${archive}" ] || [ ! -f "${archive}" ]; then
        echo "ERROR: Backup archive not found: '${archive}'" >&2
        usage
        exit 1
    fi

    if ! command -v podman >/dev/null 2>&1; then
        echo "ERROR: 'podman' command not found. Run 'restore' on rutabega." >&2
        exit 1
    fi

    local stage_dir
    stage_dir="$(mktemp -d)"
    trap 'rm -rf "$stage_dir"' EXIT

    echo "=== Step 1: Extracting archive '${archive}' ==="
    tar -xzf "${archive}" -C "${stage_dir}"

    if [ ! -d "${stage_dir}/influxdb_backup" ] || [ -z "$(ls -A "${stage_dir}/influxdb_backup" 2>/dev/null)" ]; then
        echo "ERROR: Archive does not contain a valid 'influxdb_backup/' directory." >&2
        exit 1
    fi

    echo "=== Step 2: Restoring Garmin Connect OAuth tokens ==="
    mkdir -p "${BASE_DIR}/garmin/tokens"
    if [ -d "${stage_dir}/tokens" ] && [ -n "$(ls -A "${stage_dir}/tokens" 2>/dev/null)" ]; then
        cp -a "${stage_dir}/tokens/." "${BASE_DIR}/garmin/tokens/"
        echo "Restored OAuth tokens into ${BASE_DIR}/garmin/tokens/"
    else
        echo "NOTE: Archive contained no OAuth tokens; skipping token restore."
    fi

    echo "=== Step 3: Stopping garmin-fetch-data and ensuring influxdb is running ==="
    systemctl --user stop garmin-fetch-data.service 2>/dev/null || true
    systemctl --user start influxdb.service

    echo "Waiting for InfluxDB container to become ready..."
    local ready=false
    for _ in $(seq 1 30); do
        if podman exec influxdb influx -execute 'SHOW DATABASES' >/dev/null 2>&1; then
            ready=true
            break
        fi
        sleep 1
    done

    if [ "${ready}" = false ]; then
        echo "ERROR: Timed out waiting for InfluxDB to respond inside container 'influxdb'." >&2
        echo "Check logs with: journalctl --user -u influxdb -n 50" >&2
        exit 1
    fi

    echo "=== Step 4: Restoring InfluxDB database '${DB_NAME}' ==="
    chmod -R a+rX "${stage_dir}/influxdb_backup"
    podman exec influxdb rm -rf /tmp/influxdb_backup
    podman cp "${stage_dir}/influxdb_backup" influxdb:/tmp/influxdb_backup

    # Drop auto-initialized empty database so influxd restore does not fail with 'database already exists'
    podman exec influxdb influx -execute "DROP DATABASE \"${DB_NAME}\"" >/dev/null 2>&1 || true

    podman exec influxdb influxd restore -portable -db "${DB_NAME}" /tmp/influxdb_backup
    podman exec influxdb rm -rf /tmp/influxdb_backup

    echo "=== Step 5: Verifying restored measurements in '${DB_NAME}' ==="
    podman exec influxdb influx -database "${DB_NAME}" -execute 'SHOW MEASUREMENTS'

    echo "=== Step 6: Starting garmin-fetch-data and grafana services ==="
    systemctl --user start garmin-fetch-data.service grafana.service

    echo ""
    echo "Migration restore complete!"
    echo "Check service status and logs with:"
    echo "  systemctl --user status influxdb garmin-fetch-data grafana"
    echo "  journalctl --user -u garmin-fetch-data -f"
}

main() {
    local subcommand="${1:-}"
    case "${subcommand}" in
        backup)
            shift
            cmd_backup "$@"
            ;;
        restore)
            shift
            cmd_restore "$@"
            ;;
        -h|--help|"")
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown subcommand '${subcommand}'" >&2
            usage
            exit 1
            ;;
    esac
}

main "$@"
