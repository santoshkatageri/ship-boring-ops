#!/usr/bin/env python3
"""Check a saved NodeList without contacting Kubernetes or a cloud account."""

import argparse
import json
import re
import sys


def check_nodes(document, cloud, expected_count, project=None):
    if cloud not in ("aws", "gcp") or expected_count not in (1, 2, 3):
        raise ValueError("explicit cloud and node count within the 3-node cap are required")
    if document.get("kind") != "NodeList" or document.get("apiVersion") != "v1":
        raise ValueError("expected a v1 NodeList from kubectl get nodes -o json")
    nodes = document.get("items")
    if not isinstance(nodes, list) or len(nodes) != expected_count:
        raise ValueError("node count does not match the explicit expected count")
    if cloud == "gcp" and not project:
        raise ValueError("GCP requires the owner's project ID")
    names, providers, summary = set(), set(), []
    servers = 0
    for node in nodes:
        metadata = node.get("metadata", {})
        name = metadata.get("name", "")
        if not isinstance(name, str) or not re.fullmatch(r"[a-z0-9][a-z0-9.-]*", name):
            raise ValueError("missing or invalid node name")
        provider = node.get("spec", {}).get("providerID", "")
        if not isinstance(provider, str):
            raise ValueError("providerID must be a string")
        if cloud == "aws":
            match = re.fullmatch(r"aws:///(ap-south-2[a-z])/(i-(?:[0-9a-f]{17}|[0-9a-f]{8}))", provider)
        else:
            match = re.fullmatch(r"gce://([^/]+)/(us-central1-[a-z])/([a-z][a-z0-9-]*)", provider)
            if match and match.group(1) != project:
                raise ValueError("GCE providerID belongs to another project")
        if not match:
            raise ValueError("missing providerID, wrong cloud/region, or invalid providerID format")
        if name in names or provider in providers:
            raise ValueError("duplicate node name or providerID")
        names.add(name)
        providers.add(provider)
        labels = metadata.get("labels", {})
        server = "node-role.kubernetes.io/control-plane" in labels
        servers += int(server)
        spot = labels.get("capacity") == "spot"
        if server == spot:
            raise ValueError("expected one permanent server and only capacity=spot workers")
        if spot and not any(
            taint.get("key") == "spot" and taint.get("value") == "true"
            and taint.get("effect") == "NoSchedule"
            for taint in node.get("spec", {}).get("taints", [])
        ):
            raise ValueError("spot worker is missing spot=true:NoSchedule")
        ready = any(condition.get("type") == "Ready" and condition.get("status") == "True"
                    for condition in node.get("status", {}).get("conditions", []))
        if not ready:
            raise ValueError("node is not Ready; collect a stable checkpoint")
        # Deliberately exclude annotations, addresses, pod specs and all credentials.
        summary.append({"name": name, "providerID": provider, "server": server, "ready": ready})
    if servers != 1:
        raise ValueError("expected exactly one permanent control-plane node")
    return {"check": "node-snapshot", "status": "PASS", "cloud": cloud, "nodes": summary,
            "limit": "Snapshot only; bootstrap configuration, cloud membership and autoscaling are not proved."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cloud", choices=("aws", "gcp"), required=True)
    parser.add_argument("--expected-count", type=int, choices=(1, 2, 3), required=True)
    parser.add_argument("--project-id")
    parser.add_argument("nodes_json", help="private evidence file; never commit the raw NodeList")
    args = parser.parse_args()
    try:
        with open(args.nodes_json, encoding="utf-8") as stream:
            result = check_nodes(json.load(stream), args.cloud, args.expected_count, args.project_id)
    except (ValueError, OSError, TypeError, AttributeError) as error:
        # JSON decoder exceptions may include input fragments; do not echo those.
        message = "malformed JSON" if isinstance(error, json.JSONDecodeError) else str(error)
        print(json.dumps({"check": "node-snapshot", "status": "FAIL", "reason": message}))
        return 1
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
