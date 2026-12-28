#!/bin/bash
# Client-01 traffic generator. Detailed command output remains in traffic.log;
# selected JSON events are sent to syslog with the lab-client tag.
CONFIG="/opt/lab-client/client.conf"
LOG="/opt/lab-client/logs/traffic.log"

if [[ ! -f "$CONFIG" ]]; then
  echo "Missing configuration: $CONFIG"
  exit 1
fi
source "$CONFIG"

submit_telemetry() {
  local payload="$1"
  local api_payload http_code curl_rc

  [[ -n "${TELEMETRY_API_KEY:-}" ]] || return 0
  [[ -n "${TELEMETRY_API_URL:-}" ]] || return 0

  api_payload=$(jq -c '{
    schema_version,
    timestamp,
    source: .hostname,
    event,
    status,
    details: (
      del(
        .schema_version,
        .timestamp,
        .hostname,
        .service,
        .event,
        .status,
        .level
      )
    )
  }' <<< "$payload") || return 1

  http_code=$(
    printf 'header = "X-API-Key: %s"\n' "$TELEMETRY_API_KEY" |
      curl -sS \
        --connect-timeout 3 \
        --max-time 5 \
        -o /dev/null \
        -w "%{http_code}" \
        -X POST \
        -H "Content-Type: application/json" \
        --config - \
        --data-binary "$api_payload" \
        "$TELEMETRY_API_URL" 2>> "$LOG"
  )

  curl_rc=$?

  if [[ $curl_rc -ne 0 || "$http_code" != "201" ]]; then
    echo "Telemetry submission failed: curl_rc=${curl_rc} http=${http_code}" >> "$LOG"
  fi
}

# Extra fields must be a JSON object produced by jq, not hand-escaped text.
log_event() {
  local event="$1" status="$2" extra="${3-}" level="INFO" payload
  [[ -n "$extra" ]] || extra="{}"
  [[ "$status" == "failed" ]] && level="ERROR"
  payload=$(jq -cn \
    --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg hostname "$CLIENT_NAME" \
    --arg event "$event" \
    --arg status "$status" \
    --arg level "$level" \
    --argjson extra "$extra" \
    '$extra + {schema_version:"1.0",timestamp:$timestamp,level:$level,hostname:$hostname,service:"lab-client",event:$event,status:$status}') || return 1
  logger -t lab-client -- "$payload"
  submit_telemetry "$payload"
}

# curl time_total is seconds; convert to milliseconds.
log_http_event() {
  local event="$1" status="$2" http_code="$3" response_time="$4"
  local extra
  extra=$(jq -cn --argjson http_status "$http_code" \
    --arg response_time "$response_time" \
    '{http_status:$http_status,duration_ms:((($response_time|tonumber)*1000)*100|round/100)}') || return 1
  log_event "$event" "$status" "$extra"
}

while true; do
  echo "===== $(date -Is) client=$CLIENT_NAME profile=$PROFILE =====" >> "$LOG"

  # Gateway connectivity
  if ping -c 1 -W 2 "$GATEWAY" >> "$LOG" 2>&1; then
    log_event gateway_ping success "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  else
    log_event gateway_ping failed "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  fi

  # DNS
  DNS_RESULT=$(dig +short "$DNS_TEST" 2>> "$LOG")
  DIG_RC=$?
  if [[ -n "$DNS_RESULT" ]]; then
    printf '%s\n' "$DNS_RESULT" >> "$LOG"
  fi
  if [[ $DIG_RC -eq 0 && -n "$DNS_RESULT" ]]; then
    log_event dns_lookup success "$(jq -cn --arg target "$DNS_TEST" '{target:$target}')"
  else
    log_event dns_lookup failed "$(jq -cn --arg target "$DNS_TEST" --argjson exit_code "$DIG_RC" '{target:$target,exit_code:$exit_code}')"
  fi

  # Internet HTTPS
  INTERNET_RESULT=$(curl -sS --max-time 10 -o /dev/null \
    -w "%{http_code} %{time_total}" "$INTERNET_URL" 2>> "$LOG")
  CURL_RC=$?
  if [[ $CURL_RC -eq 0 ]]; then
    read -r HTTP_CODE RESPONSE_TIME <<< "$INTERNET_RESULT"
    echo "Internet HTTPS: HTTP=${HTTP_CODE} time=${RESPONSE_TIME}s" >> "$LOG"
    STATUS=failed
    [[ "$HTTP_CODE" =~ ^2 ]] && STATUS=success
    log_http_event internet_https "$STATUS" "$HTTP_CODE" "$RESPONSE_TIME"
  else
    echo "Internet HTTPS: curl_failed exit=$CURL_RC" >> "$LOG"
    log_event internet_https failed "$(jq -cn --argjson exit_code "$CURL_RC" '{exit_code:$exit_code}')"
  fi

  # VLAN 20 Nginx application
  APP_RESULT=$(curl -sS --max-time 5 -o /dev/null \
    -w "%{http_code} %{time_total}" "$VLAN20_URL" 2>> "$LOG")
  CURL_RC=$?
  if [[ $CURL_RC -eq 0 ]]; then
    read -r HTTP_CODE RESPONSE_TIME <<< "$APP_RESULT"
    echo "VLAN20 APP: HTTP=${HTTP_CODE} time=${RESPONSE_TIME}s" >> "$LOG"
    STATUS=failed
    [[ "$HTTP_CODE" =~ ^2 ]] && STATUS=success
    log_http_event vlan20_app "$STATUS" "$HTTP_CODE" "$RESPONSE_TIME"
  else
    echo "VLAN20 APP: curl_failed exit=$CURL_RC" >> "$LOG"
    log_event vlan20_app failed "$(jq -cn --argjson exit_code "$CURL_RC" '{exit_code:$exit_code}')"
  fi

  # VLAN 20 FastAPI health check
  API_RESULT=$(curl -sS --max-time 5 -o /dev/null \
    -w "%{http_code} %{time_total}" "$API_HEALTH_URL" 2>> "$LOG")
  CURL_RC=$?
  if [[ $CURL_RC -eq 0 ]]; then
    read -r HTTP_CODE RESPONSE_TIME <<< "$API_RESULT"
    echo "VLAN20 API Health: HTTP=${HTTP_CODE} time=${RESPONSE_TIME}s" >> "$LOG"
    STATUS=failed
    [[ "$HTTP_CODE" =~ ^2 ]] && STATUS=success
    log_http_event api_health "$STATUS" "$HTTP_CODE" "$RESPONSE_TIME"
  else
    echo "VLAN20 API Health: curl_failed exit=$CURL_RC" >> "$LOG"
    log_event api_health failed "$(jq -cn --argjson exit_code "$CURL_RC" '{exit_code:$exit_code}')"
  fi

  sleep "$INTERVAL"
done
