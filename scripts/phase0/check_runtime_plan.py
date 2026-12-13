#!/usr/bin/env python3
"""Fail closed on a plan/backend outside the disposable AWS spike boundary.

Reads private Terraform JSON only; never contacts AWS or executes Terraform.
The caller must apply the *same saved binary plan* whose JSON was checked.
"""
import argparse
import json
import re
from pathlib import Path


RESOURCES = {
    "aws_vpc": {"this"},
    "aws_internet_gateway": {"this"},
    "aws_subnet": {"public"},
    "aws_route_table": {"public"},
    "aws_route_table_association": {"public"},
    "aws_security_group": {"nodes", "restore"},
    "aws_vpc_security_group_ingress_rule": {"api_admin", "internal", "restore_api"},
    "aws_vpc_security_group_egress_rule": {"nodes", "restore"},
    "aws_secretsmanager_secret": {"join"},
    "aws_iam_role": {"node"},
    "aws_iam_instance_profile": {"node"},
    "aws_iam_role_policy_attachment": {"ssm"},
    "aws_iam_role_policy": {"bootstrap", "autoscaler"},
    "aws_ebs_volume": {"server_data", "restore"},
    "aws_instance": {"server", "restore"},
    "aws_volume_attachment": {"server_data", "restore"},
    "aws_launch_template": {"spot"},
    "aws_autoscaling_group": {"spot"},
    "aws_ebs_snapshot": {"backup"},
}
ADDRESS = re.compile(r'module\.cluster\.([a-z_]+)\.([a-z_]+)(?:\[(?:[0-9]+|"[^"\n]+")\])?')
REQUIRED_TAGS = {"project": "havcon", "env": "preprod", "owner": "santoshkatageri",
                 "managed-by": "terraform", "purpose": "phase0-validation",
                 "stack": "havcon-preprod-spike"}
UNTAGGABLE = {"aws_route_table_association", "aws_iam_role_policy_attachment",
              "aws_iam_role_policy", "aws_volume_attachment"}


def check_backend(document, account_id):
    if not re.fullmatch(r"[0-9]{12}", account_id):
        raise ValueError("Expected the approved 12-digit account ID")
    backend = document.get("backend", {})
    cfg = backend.get("config", {})
    expected = {"bucket": f"havcon-preprod-tfstate-{account_id}",
                "key": "spikes/aws-k3s.tfstate", "region": "ap-south-2",
                "encrypt": True, "use_lockfile": True}
    if backend.get("type") != "s3" or any(cfg.get(k) != v for k, v in expected.items()):
        raise ValueError("Backend must be the locked, separate spike key; foundation state is forbidden")
    if cfg.get("allowed_account_ids") != [account_id]:
        raise ValueError("Backend must restrict credentials to the approved account")


def check_plan(document, mode):
    if mode not in ("create", "destroy"):
        raise ValueError("Explicit create/destroy mode required")
    if document.get("errored") or document.get("complete") is not True:
        raise ValueError("Only a complete, error-free plan can be checked")
    counts = {"create": 0, "delete": 0, "update": 0}
    for resource in document.get("resource_changes", []):
        if resource.get("mode") == "data":
            continue
        actions = resource.get("change", {}).get("actions", [])
        # Even unchanged managed resources must belong to the spike. This catches
        # mistakenly using foundation state with an otherwise empty destroy plan.
        match = ADDRESS.fullmatch(resource.get("address", ""))
        if not match or match.group(1) != resource.get("type") or match.group(2) not in RESOURCES.get(match.group(1), set()):
            raise ValueError("Plan includes a resource outside the spike allowlist")
        allowed = (["no-op"], ["delete"]) if mode == "destroy" else (["no-op"], ["create"])
        if actions not in allowed:
            raise ValueError("Unexpected update/replacement or wrong lifecycle direction")
        for side in ("before", "after"):
            value = resource.get("change", {}).get(side)
            if value is None or resource["type"] in UNTAGGABLE:
                continue
            if resource["type"] == "aws_autoscaling_group":
                tags = {tag["key"]: tag["value"] for tag in value.get("tag", [])}
            else:
                tags = value.get("tags_all") or value.get("tags") or {}
            if any(tags.get(k) != v for k, v in REQUIRED_TAGS.items()):
                raise ValueError("Managed resource lacks the exact disposable-stack tags")
        for action in actions:
            if action in counts:
                counts[action] += 1
    return {"status": "PASS", "scope": "aws-spike-only", "mode": mode, **counts,
            "limitation": "Scope check only; review permissions, costs and saved-plan hash separately."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan_json", type=Path)
    parser.add_argument("--backend-json", type=Path, required=True)
    parser.add_argument("--account-id", required=True)
    parser.add_argument("--mode", choices=("create", "destroy"), required=True)
    args = parser.parse_args()
    try:
        check_backend(json.loads(args.backend_json.read_text()), args.account_id)
        print(json.dumps(check_plan(json.loads(args.plan_json.read_text()), args.mode)))
    except (ValueError, OSError, KeyError, TypeError) as error:
        raise SystemExit(f"Runtime plan rejected: {error}") from error


if __name__ == "__main__":
    main()
