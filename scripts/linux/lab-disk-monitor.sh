#!/usr/bin/env bash
set -euo pipefail

FILESYSTEM="/"
WARNING_THRESHOLD=75
CRITICAL_THRESHOLD=90

STATE_DIR="/var/lib/lab-disk-monitor"
STATE_FILE="${STATE_DIR}/state"

mkdir -p "$STATE_DIR"

# Read filesystem utilization.
USAGE=$(df -P "$FILESYSTEM" | awk 'NR==2 {gsub(/%/, "", $5); print $5}')

if [[ ! "$USAGE" =~ ^[0-9]+$ ]]; then
    logger -p user.err -t lab-disk-monitor \
        "Unable to determine filesystem usage"
    exit 1
fi

# Determine current state.
if (( USAGE >= CRITICAL_THRESHOLD )); then
    STATUS="critical"
elif (( USAGE >= WARNING_THRESHOLD )); then
    STATUS="warning"
else
    STATUS="healthy"
fi

PREVIOUS_STATUS="unknown"

if [[ -f "$STATE_FILE" ]]; then
    PREVIOUS_STATUS=$(cat "$STATE_FILE")
fi

# Emit an event only when the state changes.
if [[ "$STATUS" != "$PREVIOUS_STATUS" ]]; then

    if [[ "$STATUS" == "healthy" ]]; then
        LEVEL="INFO"
    elif [[ "$STATUS" == "warning" ]]; then
        LEVEL="WARNING"
    else
        LEVEL="ERROR"
    fi

    PAYLOAD=$(jq -cn \
        --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        --arg hostname "$(hostname -s)" \
        --arg level "$LEVEL" \
        --arg status "$STATUS" \
        --arg previous_status "$PREVIOUS_STATUS" \
        --arg filesystem "$FILESYSTEM" \
        --argjson usage_percent "$USAGE" \
        '{
            schema_version: "1.0",
            timestamp: $timestamp,
            hostname: $hostname,
            service: "lab-disk-monitor",
            level: $level,
            event: "disk_usage_state_change",
            status: $status,
            previous_status: $previous_status,
            filesystem: $filesystem,
            usage_percent: $usage_percent
        }')

    logger -t lab-disk-monitor -- "$PAYLOAD"

    printf '%s\n' "$STATUS" > "$STATE_FILE"
fi
