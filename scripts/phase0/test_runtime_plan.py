"""Regression checks for accidental foundation/default-resource destruction."""
import copy
import unittest

from check_runtime_plan import REQUIRED_TAGS, check_backend, check_plan


class RuntimeBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.backend = {"backend": {"type": "s3", "config": {
            "bucket": "havcon-preprod-tfstate-123456789012", "key": "spikes/aws-k3s.tfstate",
            "region": "ap-south-2", "encrypt": True, "use_lockfile": True,
            "allowed_account_ids": ["123456789012"]}}}
        self.plan = {"complete": True, "errored": False, "resource_changes": [{
            "address": "module.cluster.aws_vpc.this", "mode": "managed", "type": "aws_vpc",
            "change": {"actions": ["delete"], "before": {"tags": REQUIRED_TAGS}, "after": None}}]}

    def test_disposable_destroy_accepted(self):
        check_backend(self.backend, "123456789012")
        self.assertEqual(check_plan(self.plan, "destroy")["delete"], 1)

    def test_foundation_and_cluster_keys_rejected(self):
        for key in ("foundations/aws.tfstate", "preprod/cluster.tfstate", "spikes/other.tfstate"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                b = copy.deepcopy(self.backend)
                b["backend"]["config"]["key"] = key
                check_backend(b, "123456789012")

    def test_wrong_account_and_unlocked_backend_rejected(self):
        for field, value in (("bucket", "another-bucket"), ("use_lockfile", False),
                             ("encrypt", False), ("allowed_account_ids", [])):
            with self.subTest(field=field), self.assertRaises(ValueError):
                b = copy.deepcopy(self.backend)
                b["backend"]["config"][field] = value
                check_backend(b, "123456789012")

    def test_foundation_types_and_other_modules_rejected(self):
        for address, kind in (("module.foundation.aws_s3_bucket.state", "aws_s3_bucket"),
                              ("module.cluster.aws_s3_bucket.state", "aws_s3_bucket"),
                              ('module.foundation.aws_iam_role.node["server"]', "aws_iam_role"),
                              ("module.cluster.aws_vpc.default", "aws_vpc")):
            with self.subTest(address=address), self.assertRaises(ValueError):
                p = copy.deepcopy(self.plan)
                p["resource_changes"][0].update(address=address, type=kind)
                check_plan(p, "destroy")

    def test_untagged_or_unrelated_vpc_rejected(self):
        for value in ({}, {**REQUIRED_TAGS, "stack": "production"}):
            with self.subTest(tags=value), self.assertRaises(ValueError):
                p = copy.deepcopy(self.plan)
                p["resource_changes"][0]["change"]["before"]["tags"] = value
                check_plan(p, "destroy")

    def test_partial_plan_and_replacement_rejected(self):
        p = copy.deepcopy(self.plan)
        p["complete"] = False
        with self.assertRaises(ValueError):
            check_plan(p, "destroy")
        p["complete"] = True
        p["resource_changes"][0]["change"]["actions"] = ["delete", "create"]
        with self.assertRaises(ValueError):
            check_plan(p, "destroy")

    def test_missing_tag_field_rejected(self):
        p = copy.deepcopy(self.plan)
        p["resource_changes"][0]["change"]["before"] = {"id": "vpc-unrelated"}
        with self.assertRaises(ValueError):
            check_plan(p, "destroy")

    def test_asg_tags_checked_in_native_schema(self):
        p = copy.deepcopy(self.plan)
        r = p["resource_changes"][0]
        r.update(address="module.cluster.aws_autoscaling_group.spot", type="aws_autoscaling_group")
        r["change"]["before"] = {"tag": [{"key": k, "value": v} for k, v in REQUIRED_TAGS.items()]}
        self.assertEqual(check_plan(p, "destroy")["delete"], 1)
        r["change"]["before"]["tag"] = []
        with self.assertRaises(ValueError):
            check_plan(p, "destroy")


if __name__ == "__main__":
    unittest.main()
