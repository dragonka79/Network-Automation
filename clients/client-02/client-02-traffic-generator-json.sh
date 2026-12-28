#!/bin/bash
# Client-02 traffic generator: detailed local logs and JSON syslog events.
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

log_event() {
  local event="$1" status="$2" extra="${3-}" level="INFO" payload
  [[ -n "$extra" ]] || extra='{}'
  [[ "$status" == "failed" ]] && level="ERROR"
  payload=$(jq -cn --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg hostname "$CLIENT_NAME" --arg event "$event" \
    --arg status "$status" --arg level "$level" --argjson extra "$extra" \
    '$extra + {schema_version:"1.0",timestamp:$timestamp,level:$level,hostname:$hostname,service:"lab-client",event:$event,status:$status}') || return 1
  logger -t lab-client -- "$payload"
  submit_telemetry "$payload"
}

http_fields() {
  jq -cn --argjson http_status "$1" --arg seconds "$2" \
    '{http_status:$http_status,duration_ms:((($seconds|tonumber)*100000|round)/100)}'
}

log_http_event() {
  local label="$1" event="$2" url="$3" max_time="$4"
  local result curl_rc http_code response_time status
  result=$(curl -sS --max-time "$max_time" -o /dev/null \
    -w "%{http_code} %{time_total}" "$url" 2>> "$LOG")
  curl_rc=$?
  if [[ $curl_rc -eq 0 ]]; then
    read -r http_code response_time <<< "$result"
    echo "${label}: HTTP=${http_code} time=${response_time}s" >> "$LOG"
    status=failed
    [[ "$http_code" =~ ^2 ]] && status=success
    log_event "$event" "$status" "$(http_fields "$http_code" "$response_time")"
  else
    echo "${label}: curl_failed exit=${curl_rc}" >> "$LOG"
    log_event "$event" failed "$(jq -cn --argjson exit_code "$curl_rc" '{exit_code:$exit_code}')"
  fi
}

iteration=0
while true; do
  iteration=$((iteration + 1))
  echo "===== $(date -Is) client=$CLIENT_NAME profile=$PROFILE iteration=$iteration =====" >> "$LOG"

  if ping -c 1 -W 2 "$GATEWAY" >> "$LOG" 2>&1; then
    log_event gateway_ping success "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  else
    log_event gateway_ping failed "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  fi

  DNS_RESULT=$(dig +short "$DNS_TEST" 2>> "$LOG")
  DIG_RC=$?
  [[ -z "$DNS_RESULT" ]] || printf '%s\n' "$DNS_RESULT" >> "$LOG"
  if [[ $DIG_RC -eq 0 && -n "$DNS_RESULT" ]]; then
    log_event dns_lookup success "$(jq -cn --arg target "$DNS_TEST" '{target:$target}')"
  else
    log_event dns_lookup failed "$(jq -cn --arg target "$DNS_TEST" --argjson exit_code "$DIG_RC" '{target:$target,exit_code:$exit_code}')"
  fi

  log_http_event "VLAN20 Nginx" vlan20_nginx "$VLAN20_URL" 5
  log_http_event "API Health" api_health "$API_HEALTH_URL" 5
  if (( iteration % 2 == 0 )); then
    log_http_event "API Status" api_status "$API_STATUS_URL" 5
  fi
  if (( iteration % 3 == 0 )); then
    log_http_event "Internet HTTPS" internet_https "$INTERNET_URL" 10
  fi

  if (( iteration % 15 == 0 )); then
    FILE_RESULT=$(curl -sS --max-time 30 -o /dev/null \
      -w "%{http_code} %{size_download} %{time_total} %{speed_download}" \
      "$FILE_URL" 2>> "$LOG")
    CURL_RC=$?
    if [[ $CURL_RC -eq 0 ]]; then
      read -r HTTP_CODE SIZE_DOWNLOAD RESPONSE_TIME DOWNLOAD_SPEED <<< "$FILE_RESULT"
      echo "File Download: HTTP=${HTTP_CODE} size=${SIZE_DOWNLOAD} time=${RESPONSE_TIME}s speed=${DOWNLOAD_SPEED}B/s" >> "$LOG"
      STATUS=failed
      [[ "$HTTP_CODE" =~ ^2 ]] && STATUS=success
      EXTRA=$(jq -cn --argjson http_status "$HTTP_CODE" \
        --arg seconds "$RESPONSE_TIME" --arg bytes "$SIZE_DOWNLOAD" \
        --arg speed "$DOWNLOAD_SPEED" \
        '{http_status:$http_status,bytes:($bytes|tonumber),duration_ms:((($seconds|tonumber)*100000|round)/100),speed_bytes_per_sec:($speed|tonumber)}')
      log_event file_download "$STATUS" "$EXTRA"
    else
      echo "File Download: curl_failed exit=${CURL_RC}" >> "$LOG"
      log_event file_download failed "$(jq -cn --argjson exit_code "$CURL_RC" '{exit_code:$exit_code}')"
    fi
  fi

  if (( iteration % 15 == 0 )); then
    if ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 \
      "$SSH_USER@$SSH_HOST" "hostname && uptime" >> "$LOG" 2>&1; then
      log_event ssh_session success "$(jq -cn --arg target "$SSH_HOST" --arg user "$SSH_USER" '{target:$target,user:$user}')"
    else
      SSH_RC=$?
      log_event ssh_session failed "$(jq -cn --arg target "$SSH_HOST" --arg user "$SSH_USER" --argjson exit_code "$SSH_RC" '{target:$target,user:$user,exit_code:$exit_code}')"
    fi
  fi

  # Controlled UDP traffic burst, every 30th iteration.
  # Execution success and packet-loss measurements are distinct concepts.
  if (( iteration % 30 == 0 )); then
    echo "Controlled Traffic Burst: START bandwidth=$IPERF_BANDWIDTH duration=${IPERF_DURATION}s" >> "$LOG"
    BURST_FIELDS=$(jq -cn --arg target "$IPERF_SERVER" --arg bandwidth "$IPERF_BANDWIDTH" \
      --arg duration "$IPERF_DURATION" \
      '{phase:"start",target:$target,protocol:"udp",bandwidth:$bandwidth,duration_seconds:($duration|tonumber)}')
    log_event traffic_burst started "$BURST_FIELDS"

    # Capture native iperf3 JSON; keep full diagnostic output in the local log.
    IPERF_JSON=$(iperf3 -c "$IPERF_SERVER" -u -b "$IPERF_BANDWIDTH" \
      -t "$IPERF_DURATION" -J 2>> "$LOG")
    IPERF_RC=$?
    printf 'Controlled Traffic Burst: iperf3 JSON (exit=%s)\n%s\n' \
      "$IPERF_RC" "$IPERF_JSON" >> "$LOG"

    if [[ $IPERF_RC -eq 0 ]]; then
      # Only accept complete, numeric receiver measurements.
      METRICS=$(jq -c -e --arg target "$IPERF_SERVER" \
        --arg bandwidth "$IPERF_BANDWIDTH" --arg duration "$IPERF_DURATION" '
        .end.sum_received as $r |
        if ($r | type) == "object" and
           ([$r.bits_per_second,$r.jitter_ms,$r.lost_packets,$r.packets,$r.lost_percent] | all(. != null and (type == "number")))
        then {
          phase:"end",target:$target,protocol:"udp",bandwidth:$bandwidth,
          duration_seconds:($duration|tonumber),
          throughput_bps:($r.bits_per_second|round),
          jitter_ms:(($r.jitter_ms*100|round)/100),
          lost_packets:$r.lost_packets,
          total_packets:$r.packets,
          packet_loss_percent:(($r.lost_percent*100|round)/100)
        } else empty end
      ' <<< "$IPERF_JSON" 2>> "$LOG")
      if [[ -n "$METRICS" ]]; then
        log_event traffic_burst success "$METRICS"
      else
        echo "Controlled Traffic Burst: missing/invalid receiver metrics" >> "$LOG"
        log_event traffic_burst failed "$(jq -cn --arg target "$IPERF_SERVER" '{phase:"end",target:$target,protocol:"udp",error:"missing_receiver_metrics"}')"
      fi
    else
      echo "Controlled Traffic Burst: END status=failed exit=$IPERF_RC" >> "$LOG"
      log_event traffic_burst failed "$(jq -cn --arg target "$IPERF_SERVER" --argjson exit_code "$IPERF_RC" '{phase:"end",target:$target,protocol:"udp",exit_code:$exit_code}')"
    fi
  fi
  sleep "$INTERVAL"
done
