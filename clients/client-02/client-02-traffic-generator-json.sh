#!/bin/bash
# Client-02 traffic generator: preserve detailed local logs, emit JSON to syslog.
CONFIG="/opt/lab-client/client.conf"
LOG="/opt/lab-client/logs/traffic.log"
if [[ ! -f "$CONFIG" ]]; then
  echo "Missing configuration: $CONFIG"
  exit 1
fi
source "$CONFIG"

log_event() {
  local event="$1" status="$2" extra="${3-}" level="INFO" payload
  [[ -n "$extra" ]] || extra='{}'
  [[ "$status" == "failed" ]] && level="ERROR"
  payload=$(jq -cn \
    --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg hostname "$CLIENT_NAME" --arg event "$event" \
    --arg status "$status" --arg level "$level" \
    --argjson extra "$extra" \
    '$extra + {schema_version:"1.0",timestamp:$timestamp,level:$level,hostname:$hostname,service:"lab-client",event:$event,status:$status}') || return 1
  logger -t lab-client -- "$payload"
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

  # 1. Gateway reachability - every cycle
  if ping -c 1 -W 2 "$GATEWAY" >> "$LOG" 2>&1; then
    log_event gateway_ping success "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  else
    log_event gateway_ping failed "$(jq -cn --arg target "$GATEWAY" '{target:$target}')"
  fi

  # 2. DNS lookup - every cycle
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

  # 3. VLAN 20 Nginx - every cycle
  log_http_event "VLAN20 Nginx" vlan20_nginx "$VLAN20_URL" 5

  # 4. FastAPI health - every cycle
  log_http_event "API Health" api_health "$API_HEALTH_URL" 5

  # 5. FastAPI status - every second cycle
  if (( iteration % 2 == 0 )); then
    log_http_event "API Status" api_status "$API_STATUS_URL" 5
  fi

  # 6. Internet HTTPS - every third cycle
  if (( iteration % 3 == 0 )); then
    log_http_event "Internet HTTPS" internet_https "$INTERNET_URL" 10
  fi

  # 7. Small file download - every 15th cycle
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

  # 8. SSH session - every 15th cycle
  if (( iteration % 15 == 0 )); then
    if ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 \
      "$SSH_USER@$SSH_HOST" "hostname && uptime" >> "$LOG" 2>&1; then
      log_event ssh_session success "$(jq -cn --arg target "$SSH_HOST" --arg user "$SSH_USER" '{target:$target,user:$user}')"
    else
      SSH_RC=$?
      log_event ssh_session failed "$(jq -cn --arg target "$SSH_HOST" --arg user "$SSH_USER" --argjson exit_code "$SSH_RC" '{target:$target,user:$user,exit_code:$exit_code}')"
    fi
  fi

  # 9. Controlled UDP burst - every 30th cycle
  if (( iteration % 30 == 0 )); then
    echo "Controlled Traffic Burst: START bandwidth=$IPERF_BANDWIDTH duration=${IPERF_DURATION}s" >> "$LOG"
    BURST_FIELDS=$(jq -cn --arg target "$IPERF_SERVER" --arg bandwidth "$IPERF_BANDWIDTH" \
      --arg duration "$IPERF_DURATION" \
      '{phase:"start",target:$target,protocol:"udp",bandwidth:$bandwidth,duration_seconds:($duration|tonumber)}')
    log_event traffic_burst started "$BURST_FIELDS"
    if iperf3 -c "$IPERF_SERVER" -u -b "$IPERF_BANDWIDTH" -t "$IPERF_DURATION" >> "$LOG" 2>&1; then
      echo "Controlled Traffic Burst: END status=ok" >> "$LOG"
      BURST_FIELDS=$(jq -cn --arg target "$IPERF_SERVER" --arg bandwidth "$IPERF_BANDWIDTH" \
        --arg duration "$IPERF_DURATION" \
        '{phase:"end",target:$target,protocol:"udp",bandwidth:$bandwidth,duration_seconds:($duration|tonumber)}')
      log_event traffic_burst success "$BURST_FIELDS"
    else
      IPERF_RC=$?
      echo "Controlled Traffic Burst: END status=failed exit=$IPERF_RC" >> "$LOG"
      log_event traffic_burst failed "$(jq -cn --arg target "$IPERF_SERVER" --argjson exit_code "$IPERF_RC" '{phase:"end",target:$target,protocol:"udp",exit_code:$exit_code}')"
    fi
  fi
  sleep "$INTERVAL"
done
