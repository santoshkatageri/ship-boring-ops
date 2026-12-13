# Phase 0 AWS K3s provenance

This is the disposable AWS spike, not the hardened preprod deployment or GCP hub.
Terraform owns cloud resource lifecycle. A self-contained first-boot script is
used for this experiment; the shared Ansible implementation remains later-phase work.

Pinned sources checked on 2026-12-12:

| Component | Version | Source |
| --- | --- | --- |
| K3s / Kubernetes | v1.36.7+k3s1 | https://github.com/k3s-io/k3s/releases/tag/v1.36.7%2Bk3s1 |
| Cluster Autoscaler | v1.36.2 | https://github.com/kubernetes/autoscaler/tree/cluster-autoscaler-1.36.2/cluster-autoscaler |
| Node Termination Handler | v1.25.7 | https://github.com/aws/aws-node-termination-handler/releases/tag/v1.25.7 |
| AWS CLI, Linux ARM64 | 2.37.9 | https://awscli.amazonaws.com/awscli-exe-linux-aarch64-2.37.9.zip |
| Ubuntu ARM64 | 24.04, Canonical current SSM image | https://ubuntu.com/aws/docs/aws-how-to/instances/find-ubuntu-images/ |

`controllers.yaml` adapts these Apache-2.0 upstream manifests:

- CA: `cluster-autoscaler-1.36.2/cluster-autoscaler/cloudprovider/aws/examples/cluster-autoscaler-autodiscover.yaml`
  in kubernetes/autoscaler. Its example image was still v1.32.1; explicitly updated
  to v1.36.2 to match the Kubernetes minor. Ubuntu CA bundle path corrected.
- NTH: release asset `v1.25.7/all-resources.yaml`, SHA256
  `d0d2ecfb4addd075649427479772fe75b904818a59a6d8b2cb78035bbaaa2378`.
  Windows DaemonSet omitted; Linux handler restricted to Spot workers.

Copyright The Kubernetes Authors and Amazon.com, Inc. or its affiliates.
Both projects use [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0).
The complete license is included in `LICENSE.upstream`.

Additional changes: CA capped at three total nodes, runs only on the permanent
server, and uses short scale-down timers **for the spike**. NTH emits Kubernetes
events. Both controllers use host networking to access IMDSv2 through hop limit 1.
These infrastructure pods are explicit exceptions to ordinary-pod metadata
isolation. CA gets the server instance profile; NTH needs no ASG mutation policy.
No claim of live compatibility or metadata isolation follows from this manifest.

Binary and installer hashes are embedded in `main.tf` and verified before use.
The AWS CLI archive hash was calculated from the official HTTPS download. K3s
binary hash was checked against the release's ARM64 checksum asset. The K3s
installer is fetched from the exact release tag and separately checked.
The AMI is resolved by Canonical's public SSM parameter at plan time and pinned
in the saved plan; provider validation also requires Canonical ownership/ARM64.

Spot alternatives are t4g.medium, c6g.large and c7g.large: each must report
2 vCPUs, 4096 MiB and ARM64 in the live EC2 API. Each gets its own launch template
so only burstable T instances receive `cpu_credits=standard`.
