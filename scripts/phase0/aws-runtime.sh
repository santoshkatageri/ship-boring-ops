#!/usr/bin/env bash
# Fixed runtime root + checked backend/plan; never runs foundation Terraform.
set -euo pipefail
umask 077
repo=$(cd "$(dirname "$0")/../.." && pwd -P)
root="$repo/terraform/environments/aws-spike"
if [ "$#" -lt 2 ]; then
  echo 'Usage: aws-runtime.sh plan-up|plan-down|apply-up|apply-down PRIVATE_PLAN_PATH [REVIEWED_SHA256]' >&2
  exit 2
fi
action=$1
plan=$2
case "$action" in plan-up|apply-up) mode=create ;; plan-down|apply-down) mode=destroy ;; *) exit 2 ;; esac
: "${TF_VAR_account_id:?Supply the approved account ID privately}"
# Prevent inherited generic CLI options from silently disabling locking or
# selecting a different plan target. Credentials/profile remain caller-owned.
unset TF_CLI_ARGS TF_CLI_ARGS_plan TF_CLI_ARGS_apply
if [ "$(terraform -chdir="$root" workspace show)" != default ]; then
  echo 'Only the default workspace at the dedicated spike key is supported' >&2
  exit 1
fi
data_dir=${TF_DATA_DIR:-$root/.terraform}
backend="$data_dir/terraform.tfstate"
python3 - "$repo" "$plan" "$backend" "$TF_VAR_account_id" <<'PY'
import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "scripts/phase0"))
from check_runtime_plan import check_backend
if not Path(sys.argv[2]).is_absolute():
    raise SystemExit("Saved plan path must be absolute")
repo, plan = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
if plan.is_relative_to(repo):
    raise SystemExit("Saved plans must be outside Git, in a private directory")
check_backend(json.loads(Path(sys.argv[3]).read_text()), sys.argv[4])
PY
case "$action" in
  plan-*)
    mkdir -p "$(dirname "$plan")"
    if [ -e "$plan" ]; then echo 'Refusing to overwrite an existing saved plan' >&2; exit 1; fi
    if [ "$mode" = destroy ]; then
      terraform -chdir="$root" plan -destroy -input=false -lock-timeout=5m -out="$plan"
    else
      terraform -chdir="$root" plan -input=false -lock-timeout=5m -out="$plan"
    fi
    ;;
  apply-*)
    [ "$#" -eq 3 ] || { echo 'Supply the exact reviewed plan SHA256' >&2; exit 2; }
    python3 - "$plan" "$3" <<'PY'
import hashlib
import re
import sys
from pathlib import Path
expected = sys.argv[2]
if not re.fullmatch(r"[0-9a-f]{64}", expected) or hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest() != expected:
    raise SystemExit("Saved plan differs from its reviewed SHA256")
PY
    ;;
esac
terraform -chdir="$root" show -json "$plan" > "$plan.json"
python3 "$repo/scripts/phase0/check_runtime_plan.py" "$plan.json" \
  --backend-json "$backend" --account-id "$TF_VAR_account_id" --mode "$mode"
if [[ "$action" = apply-* ]]; then
  terraform -chdir="$root" apply -input=false -lock-timeout=5m "$plan"
else
  python3 - "$plan" <<'PY'
import hashlib
import sys
from pathlib import Path
print("Review this saved plan before applying. SHA256="+hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest())
PY
fi
