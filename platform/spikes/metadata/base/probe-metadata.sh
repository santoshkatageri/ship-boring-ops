#!/bin/sh
# Run in a normal pod AFTER Phase 0 approval. Never print response bodies.
# Exit 0: expected result; 1: security failure; 2: inconclusive/probe failure.
set -eu
cloud=${1:-}
expect=${2:-blocked}
case "$cloud:$expect" in
  aws:blocked|aws:reachable|gcp:blocked|gcp:reachable) ;;
  *) echo 'usage: probe-metadata.sh aws|gcp blocked|reachable' >&2; exit 2 ;;
esac
command -v curl >/dev/null 2>&1 || { echo 'INCONCLUSIVE: curl missing'; exit 2; }
# Disable environment proxies and user curl configuration, including verbose output.
# Positive egress control prevents an offline/broken pod from passing isolation.
control=$(curl -q --noproxy '*' --silent --output /dev/null --write-out '%{http_code}' \
  --connect-timeout 3 --max-time 10 https://example.com) || {
  echo 'INCONCLUSIVE: positive HTTPS egress control failed'; exit 2;
}
case "$control" in
  200|301|302) ;;
  *) echo 'INCONCLUSIVE: unexpected positive-control HTTP status'; exit 2 ;;
esac
set -- --noproxy '*' --silent --output /dev/null --write-out '%{http_code}' \
  --connect-timeout 3 --max-time 5
if [ "$cloud" = aws ]; then
  # A tokenless IMDS GET returning 401 does not prove isolation. Test IMDSv2 PUT.
  set -- "$@" --request PUT --header 'X-aws-ec2-metadata-token-ttl-seconds: 60' \
    http://169.254.169.254/latest/api/token
else
  set -- "$@" --header 'Metadata-Flavor: Google' \
    http://169.254.169.254/computeMetadata/v1/instance/service-accounts/default/token
fi
rc=0
status=$(curl -q "$@") || rc=$?
if [ "$expect" = reachable ]; then
  if [ "$rc" -eq 0 ] && [ "$status" = 200 ]; then
    echo 'CONTROL PASS: host metadata endpoint returned HTTP 200; body discarded'
    exit 0
  fi
  echo 'INCONCLUSIVE: host metadata positive control failed'
  exit 2
fi
# Accept only connection refusal or timeout with no HTTP response. A 401/403/404,
# HTTP 200, missing curl, DNS failure or unexpected curl failure can never pass.
if [ "$status" = 000 ] && { [ "$rc" -eq 7 ] || [ "$rc" -eq 28 ]; }; then
  echo 'PROBE PASS: metadata connection blocked; require host control and node-settings evidence for S6'
  exit 0
fi
echo 'FAIL: metadata responded or probe failed unexpectedly; no response body saved'
exit 1
