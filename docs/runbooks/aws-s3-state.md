# AWS foundation state: native S3 locking

The AWS foundation root normally uses S3 with `use_lockfile = true`, encryption,
and region `ap-south-2`. The bucket is versioned, blocks public access, denies
unencrypted transport, and has Terraform destruction protection. No DynamoDB
table or DynamoDB permission is required. Terraform 1.10 or later is required;
the tested version is pinned separately by CI.

## State boundaries

| Root | Bucket | State key |
| --- | --- | --- |
| AWS foundations, administrative identity | preprod state bucket | `foundations/aws.tfstate` |
| preprod cluster, preprod CI role | preprod state bucket | `preprod/cluster.tfstate` |
| mgmt cluster, mgmt CI role | mgmt state bucket | `mgmt/cluster.tfstate` |

Each root has its own `<state key>.tflock` object. Each CI role can get/put its
own cluster state and get/put/delete its own lock. It cannot delete state or
read/write foundation state. The approved administrative human identity must
have the equivalent state/lock permissions for `foundations/aws.tfstate`.
The roles in this phase are state-access roles, not EC2/IAM deployment roles.

## First bootstrap, after phase approval

The state bucket cannot hold state before Terraform creates it. Run the initial
bootstrap in a private persistent copy of the root and its relative module tree,
outside Git and synced project directories. Use temporary browser/SSO credentials,
a private directory on an encrypted disk, and `umask 077`. Keep real variables,
saved plans and state there. Inspect the account-backed plan before applying.
Do not use `-lock=false` or create another backend root to work around a lock.

Set `PRIVATE_ROOT` to that copied `terraform/environments/aws-foundations` and
`PRIVATE_STATE_DIR` to a separate private directory. Generate only this local
bootstrap override; neither path may be inside a Git checkout:

```bash
python3 - "$PRIVATE_ROOT" "$PRIVATE_STATE_DIR" <<'PY'
import json, os, sys
from pathlib import Path
os.umask(0o077)
root = Path(sys.argv[1]).resolve(strict=True)
state_dir = Path(sys.argv[2]).resolve()
for path in (root, state_dir):
    if any((p / '.git').exists() for p in (path, *path.parents)):
        raise SystemExit('Use private paths outside any Git checkout')
state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
override = root / 'bootstrap_backend_override.tf.json'
if override.exists():
    raise SystemExit('Review the existing override instead of overwriting it')
override.write_text(json.dumps({'terraform': {'backend': {'local': {
    'path': str(state_dir / 'aws-foundations-bootstrap.tfstate')
}}}}, indent=2))
PY
terraform -chdir="$PRIVATE_ROOT" init -input=false -lockfile=readonly
```

The override replaces the S3 block only for this bootstrap. Run a reviewed
`terraform plan -out=...` and apply that exact approved plan. Do not publish its
variables, state, JSON plan, or unredacted budget notification output.

## Migrate immediately after approved creation

First verify both bucket controls and the budget. Capture the backend output
using the same administrative identity; it has no embedded credentials:

```bash
terraform -chdir="$PRIVATE_ROOT" output -json foundation_backend \
  > "$PRIVATE_STATE_DIR/aws-foundations.s3.tfbackend.json"
```

Check `bucket`, `key=foundations/aws.tfstate`, `region=ap-south-2`,
`allowed_account_ids`, `encrypt=true` and `use_lockfile=true` against the approved
account. Keep an encrypted/private backup of bootstrap state. Remove only the
generated override, retaining the same root and Terraform data directory:

```bash
rm -- "$PRIVATE_ROOT/bootstrap_backend_override.tf.json"
terraform -chdir="$PRIVATE_ROOT" init -migrate-state \
  -backend-config="$PRIVATE_STATE_DIR/aws-foundations.s3.tfbackend.json"
```

Review and answer Terraform's migration prompt; do not use `-force-copy` to hide
a state mismatch. The restored S3 declaration supplies native locking. Never
use `-reconfigure` in place of `-migrate-state` when moving existing local state.
Keep private backups until a pulled remote state has matching lineage, resource
addresses and expected serial, S3 version history confirms the object, and a
fresh plan reports no unintended change. Record migration evidence privately.
An initial local plan is not evidence of remote locking or migration.

Future init uses this root's S3 config. Recreating the local override after
migration would split state and is prohibited. Do not reuse a saved local-backend
plan after migrating; produce a fresh plan with the remote backend initialized.

## Lock acceptance, after provisioning

Exercise contention on a separately reviewed harmless scratch state with two
operators. Keep one operation's lock held and require the other to fail/timeout
on that same key; then release normally and confirm progress. Do not perform
concurrent writes against cluster or administrative state to prove locking.
Do not force-unlock an active operation. Offline tests check the state and IAM
contract; live lock contention remains an explicit acceptance item.

Sources: [S3 backend locking and IAM](https://developer.hashicorp.com/terraform/language/backend/s3),
[backend migration](https://developer.hashicorp.com/terraform/cli/commands/init#backend-initialization),
[documented backend override behavior](https://developer.hashicorp.com/terraform/language/files/override#merging-terraform-blocks).
