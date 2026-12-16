#!/usr/bin/env python3
"""Check rendered Mealie storage/security contracts without a cluster."""
import argparse
import re
from pathlib import Path

import yaml


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check(path, environment):
    documents = list(yaml.safe_load_all(path.read_text()))
    require(len(documents) == 6 and all(isinstance(d, dict) for d in documents), "Expected six Mealie resources")
    by_kind = {d["kind"]: d for d in documents}
    require(set(by_kind) == {"Namespace", "Deployment", "Service", "ConfigMap", "PersistentVolumeClaim", "NetworkPolicy"}, "Unexpected/missing resource kinds")
    namespace = "mealie-" + environment
    require(by_kind["Namespace"]["metadata"]["name"] == namespace, "Wrong namespace")
    require(all(d["metadata"].get("namespace") == namespace for d in documents if d["kind"] != "Namespace"), "Cross-namespace reference")
    require(by_kind["Namespace"]["metadata"]["labels"]["pod-security.kubernetes.io/enforce"] == "restricted", "Namespace must enforce restricted pods")
    for kind in ("Namespace", "PersistentVolumeClaim"):
        options = by_kind[kind]["metadata"]["annotations"].get("argocd.argoproj.io/sync-options", "").split(",")
        require({"Prune=false", "Delete=false"}.issubset(options), "Data/namespace retention required")
    pvc = by_kind["PersistentVolumeClaim"]
    require(pvc["metadata"]["name"] == "mealie-data" and pvc["spec"]["accessModes"] == ["ReadWriteOnce"], "Expected single-writer PVC")
    expected_class = "standard" if environment == "local-dev" else "local-path"
    require(pvc["spec"]["storageClassName"] == expected_class, "Review the environment storage class")
    deployment = by_kind["Deployment"]["spec"]
    require(deployment["replicas"] == 1 and deployment["strategy"] == {"type": "Recreate"}, "SQLite requires one replica and Recreate")
    pod = deployment["template"]["spec"]
    require(not pod["automountServiceAccountToken"] and not pod.get("hostNetwork", False), "No API token or host network")
    context = pod["securityContext"]
    require(context["runAsNonRoot"] and context["runAsUser"] == 911 and context["fsGroup"] == 911, "Expected upstream non-root UID/GID")
    require(context["seccompProfile"]["type"] == "RuntimeDefault", "Seccomp required")
    require(len(pod["containers"]) == 1 and not pod.get("initContainers"), "Unexpected extra container")
    container = pod["containers"][0]
    require(bool(re.fullmatch(r"ghcr.io/mealie-recipes/mealie:v\d+\.\d+\.\d+@sha256:[0-9a-f]{64}", container["image"])), "Pin a stable release and immutable digest")
    security = container["securityContext"]
    require(security["readOnlyRootFilesystem"] and security["allowPrivilegeEscalation"] is False and security["capabilities"]["drop"] == ["ALL"] and not security.get("privileged", False), "Container security regression")
    require(container["resources"]["requests"]["memory"] == "512Mi" and container["resources"]["limits"]["memory"] == "1Gi", "Review sizing changes explicitly")
    claim = next(v for v in pod["volumes"] if v["name"] == "data")["persistentVolumeClaim"]
    require(claim["claimName"] == pvc["metadata"]["name"], "Data must use the retained PVC")
    require(any(m["name"] == "data" and m["mountPath"] == "/app/data" for m in container["volumeMounts"]), "Persist /app/data")
    for probe in ("startupProbe", "readinessProbe", "livenessProbe"):
        require(container[probe]["httpGet"] == {"path": "/api/app/about", "port": "http"}, "Probe must match the upstream health endpoint")
    config = by_kind["ConfigMap"]
    require(container["envFrom"] == [{"configMapRef": {"name": config["metadata"]["name"]}}], "Generated config reference must match")
    require(config["data"]["DB_ENGINE"] == "sqlite" and config["data"]["ALLOW_SIGNUP"] == "false" and config["data"]["HOST_IP"] == "", "Review database/signup/proxy trust changes")
    require(not any("PASSWORD" in key and key != "ALLOW_PASSWORD_LOGIN" or "SECRET" in key for key in config["data"]), "Credentials do not belong in ConfigMaps")
    require(by_kind["Service"]["spec"]["type"] == "ClusterIP", "No public Service by default")
    policy = by_kind["NetworkPolicy"]["spec"]
    require(set(policy["policyTypes"]) == {"Ingress", "Egress"}, "Ingress/egress policy required")
    public = next(rule for rule in policy["egress"] if "ipBlock" in rule.get("to", [{}])[0])
    excluded = public["to"][0]["ipBlock"]["except"]
    require({"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16"}.issubset(excluded), "Public egress must exclude private/metadata addresses")
    if environment == "preprod":
        require(pod["nodeSelector"] == {"capacity": "on-demand"} and not pod.get("tolerations"), "Stateful preprod workload must stay off Spot")
    print(f"PASS: {environment}, 6 resources, storage/security contract")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--environment", choices=("local-dev", "preprod"), required=True)
    args = parser.parse_args()
    try:
        check(args.manifest, args.environment)
    except (ValueError, KeyError, TypeError, StopIteration) as error:
        raise SystemExit(f"Mealie manifest contract failed: {error}") from error


if __name__ == "__main__":
    main()
