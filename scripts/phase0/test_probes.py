"""Offline regression tests: failed or misdirected probes must not pass security checks."""

import copy
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from check_nodes import check_nodes

ROOT = Path(__file__).resolve().parents[2]
PROBE = ROOT / "platform/spikes/metadata/base/probe-metadata.sh"


def node(name, provider, server=False):
    return {
        "metadata": {"name": name, "labels": {"node-role.kubernetes.io/control-plane": ""}
                     if server else {"capacity": "spot"}, "annotations": {"private": "DO_NOT_OUTPUT"}},
        "spec": {"providerID": provider, "taints": [] if server else [
            {"key": "spot", "value": "true", "effect": "NoSchedule"}]},
        "status": {"conditions": [{"type": "Ready", "status": "True"}]},
    }


class NodeChecks(unittest.TestCase):
    def setUp(self):
        self.document = {"apiVersion": "v1", "kind": "NodeList", "items": [
            node("server", "aws:///ap-south-2a/i-0123456789abcdef0", True),
            node("worker", "aws:///ap-south-2b/i-0123456789abcdef1"),
        ]}

    def test_aws_summary_excludes_annotations(self):
        result = check_nodes(self.document, "aws", 2)
        self.assertEqual(result["status"], "PASS")
        self.assertNotIn("DO_NOT_OUTPUT", json.dumps(result))

    def test_empty_snapshot_cannot_pass(self):
        self.document["items"] = []
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 1)

    def test_server_cannot_keep_k3s_id(self):
        self.document["items"][0]["spec"]["providerID"] = "k3s://server"
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 2)

    def test_wrong_region_cannot_pass(self):
        self.document["items"][0]["spec"]["providerID"] = "aws:///ap-south-1a/i-0123456789abcdef0"
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 2)

    def test_missing_taint_cannot_pass(self):
        self.document["items"][1]["spec"]["taints"] = []
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 2)

    def test_duplicate_provider_cannot_pass(self):
        self.document["items"][1]["spec"]["providerID"] = self.document["items"][0]["spec"]["providerID"]
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 2)

    def test_not_ready_cannot_pass(self):
        self.document["items"][1]["status"]["conditions"][0]["status"] = "False"
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 2)

    def test_missing_server_cannot_pass(self):
        self.document["items"] = [self.document["items"][1]]
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 1)

    def test_wrong_expected_count_cannot_pass(self):
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 1)

    def test_node_cap_cannot_be_bypassed(self):
        with self.assertRaises(ValueError):
            check_nodes(self.document, "aws", 4)

    def test_gcp_requires_same_explicit_project(self):
        document = copy.deepcopy(self.document)
        for item in document["items"]:
            item["spec"]["providerID"] = "gce://spike-project/us-central1-a/" + item["metadata"]["name"]
        self.assertEqual(check_nodes(document, "gcp", 2, "spike-project")["status"], "PASS")
        for project in [None, "another-project"]:
            with self.assertRaises(ValueError):
                check_nodes(document, "gcp", 2, project)


class MetadataChecks(unittest.TestCase):
    def probe(self, rc, status, cloud="aws", control_rc=0, control_status="200", expectation="blocked"):
        with tempfile.TemporaryDirectory() as directory:
            # No network calls: model curl outcomes, including the positive control.
            curl = Path(directory) / "curl"
            curl.write_text("""#!/bin/sh
case "$*" in
  *https://example.com*) printf '%s' "$CONTROL_STATUS"; exit "$CONTROL_RC" ;;
  *)
    case "$*" in
      *'--output /dev/null'*) ;;
      *) echo 'SECRET_BODY_MUST_NOT_BE_PRINTED'; exit 99 ;;
    esac
    printf '%s' "$METADATA_STATUS"; exit "$METADATA_RC" ;;
esac
""")
            curl.chmod(0o755)
            env = {**os.environ, "PATH": directory + os.pathsep + os.environ["PATH"],
                   "CONTROL_RC": str(control_rc), "CONTROL_STATUS": control_status,
                   "METADATA_RC": str(rc), "METADATA_STATUS": status}
            result = subprocess.run(["/bin/sh", str(PROBE), cloud, expectation], env=env,
                                    text=True, capture_output=True, check=False)
            self.assertNotIn("SECRET_BODY", result.stdout + result.stderr)
            return result

    def test_blocked_metadata_with_working_egress_passes(self):
        for cloud in ["aws", "gcp"]:
            for code in [7, 28]:
                with self.subTest(cloud=cloud, code=code):
                    self.assertEqual(self.probe(code, "000", cloud).returncode, 0)

    def test_http_errors_are_not_isolation(self):
        for status in ["200", "301", "401", "403", "404", "500"]:
            with self.subTest(status=status):
                self.assertEqual(self.probe(0, status).returncode, 1)

    def test_dns_or_tool_failures_cannot_pass(self):
        for code in [1, 3, 6, 22, 35, 60, 127]:
            with self.subTest(code=code):
                self.assertEqual(self.probe(code, "000").returncode, 1)

    def test_broken_positive_control_is_inconclusive(self):
        self.assertEqual(self.probe(28, "000", control_rc=6).returncode, 2)
        self.assertEqual(self.probe(28, "000", control_status="503").returncode, 2)

    def test_host_positive_control(self):
        self.assertEqual(self.probe(0, "200", expectation="reachable").returncode, 0)
        self.assertEqual(self.probe(28, "000", expectation="reachable").returncode, 2)

    def test_wrong_cloud_is_rejected(self):
        self.assertEqual(self.probe(0, "200", cloud="typo").returncode, 2)


if __name__ == "__main__":
    unittest.main()
