#!/bin/bash
# Disposable Phase 0 bootstrap. Never enable shell tracing: token files stay local.
set -euo pipefail
umask 077
cd /opt/havcon-bootstrap
exec 9>/run/havcon-bootstrap.lock
flock -n 9 || exit 0
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq ca-certificates curl unzip python3 openssl

config() { python3 -c 'import json,sys; print(json.load(open("config.json"))[sys.argv[1]])' "$1"; }
role=$(config role)
export AWS_DEFAULT_REGION
AWS_DEFAULT_REGION=$(config region)
export AWS_RETRY_MODE=standard AWS_MAX_ATTEMPTS=10 AWS_PAGER=""
secret_arn=$(config secret_arn)
k3s_version=$(config k3s_version)
aws_version=$(config aws_cli_version)
case "$role" in server|agent|restore) ;; *) exit 1 ;; esac

# All downloaded executables are pinned and checked before execution.
curl --fail --silent --show-error --retry 5 --location \
  "https://awscli.amazonaws.com/awscli-exe-linux-aarch64-${aws_version}.zip" -o /run/havcon-awscli.zip
printf '%s  %s\n' "$(config aws_cli_sha)" /run/havcon-awscli.zip | sha256sum --check --status
rm -rf /run/havcon-awscli
unzip -q /run/havcon-awscli.zip -d /run/havcon-awscli
/run/havcon-awscli/aws/install --update
rm -rf /run/havcon-awscli /run/havcon-awscli.zip
curl --fail --silent --show-error --retry 5 --location \
  "https://github.com/k3s-io/k3s/releases/download/${k3s_version/+/%2B}/k3s-arm64" -o /run/havcon-k3s
printf '%s  %s\n' "$(config k3s_binary_sha)" /run/havcon-k3s | sha256sum --check --status
install -m 0755 /run/havcon-k3s /usr/local/bin/k3s
rm /run/havcon-k3s
curl --fail --silent --show-error --retry 5 --location \
  "https://raw.githubusercontent.com/k3s-io/k3s/${k3s_version/+/%2B}/install.sh" -o /run/havcon-install-k3s.sh
printf '%s  %s\n' "$(config k3s_install_sha)" /run/havcon-install-k3s.sh | sha256sum --check --status

imds_token=$(curl --fail --silent --show-error --max-time 10 -X PUT \
  -H 'X-aws-ec2-metadata-token-ttl-seconds: 300' http://169.254.169.254/latest/api/token)
metadata() { curl --fail --silent --show-error --max-time 10 \
  -H "X-aws-ec2-metadata-token: $imds_token" "http://169.254.169.254/latest/$1"; }
metadata dynamic/instance-identity/document > /run/havcon-identity.json
private_ip=$(metadata meta-data/local-ipv4)
public_ip=$(metadata meta-data/public-ipv4)
instance_id=$(python3 -c 'import json; print(json.load(open("/run/havcon-identity.json"))["instanceId"])')
zone=$(python3 -c 'import json; print(json.load(open("/run/havcon-identity.json"))["availabilityZone"])')
unset imds_token
export HAVCON_ROLE="$role" HAVCON_INSTANCE_ID="$instance_id" HAVCON_PRIVATE_IP="$private_ip"
export HAVCON_PUBLIC_IP="$public_ip" HAVCON_ZONE="$zone"

if [ "$role" != agent ]; then
  # Match the *specific* Nitro volume serial; never guess /dev/nvme1n1.
  volume_id=$(config data_volume_id)
  serial=${volume_id//-/}
  data_device=""
  for ((attempt=0; attempt<120; attempt++)); do
    data_device=$(lsblk --json --nodeps --output PATH,SERIAL | python3 -c \
      'import json,sys; print(next((d["path"] for d in json.load(sys.stdin)["blockdevices"] if (d.get("serial") or "").strip()==sys.argv[1]), ""))' "$serial")
    [ -n "$data_device" ] && break
    sleep 5
  done
  [ -b "$data_device" ] || { echo 'Expected data volume did not attach' >&2; exit 1; }
  fs_type=$(blkid -s TYPE -o value "$data_device" || true)
  if [ -z "$fs_type" ] && [ "$role" = server ]; then
    # Wipefs must report no signatures before a fresh volume can be formatted.
    [ -z "$(wipefs --noheadings --output TYPE "$data_device")" ] || exit 1
    mkfs.ext4 -q "$data_device"
    fs_type=ext4
  fi
  [ "$fs_type" = ext4 ] || { echo 'Refusing to format a restore or unexpected filesystem' >&2; exit 1; }
  install -d -m 0700 /var/lib/rancher/k3s
  uuid=$(blkid -s UUID -o value "$data_device")
  if ! mountpoint -q /var/lib/rancher/k3s; then
    mount "$data_device" /var/lib/rancher/k3s
  fi
  [ "$(findmnt -n -o UUID /var/lib/rancher/k3s)" = "$uuid" ] || exit 1
  install -d -m 0755 /etc/systemd/system/k3s.service.d
  printf '[Unit]\nRequiresMountsFor=/var/lib/rancher/k3s\n' > /etc/systemd/system/k3s.service.d/data.conf
  if ! grep -q "^UUID=$uuid " /etc/fstab; then
    printf 'UUID=%s /var/lib/rancher/k3s ext4 defaults 0 2\n' "$uuid" >> /etc/fstab
  fi
fi

install -d -m 0700 /etc/rancher/k3s /run/havcon-private
trap 'rm -rf /run/havcon-private /run/havcon-install-k3s.sh' EXIT
if [ "$role" = server ]; then
  # Agent-only credentials cannot bootstrap another server. Terraform never
  # reads these values, and shell/SSM output never includes them.
  if [ -s /var/lib/rancher/k3s/server/token ]; then
    cp /var/lib/rancher/k3s/server/token /etc/rancher/k3s/server-token
  elif [ ! -s /etc/rancher/k3s/server-token ]; then
    openssl rand -hex 32 > /etc/rancher/k3s/server-token
  fi
  if [ ! -s /etc/rancher/k3s/agent-token ]; then
    openssl rand -hex 32 > /etc/rancher/k3s/agent-token
  fi
elif [ "$role" = restore ]; then
  # The snapshot includes SQLite, encryption state and the original server token.
  test -s /var/lib/rancher/k3s/server/token
  test -s /var/lib/rancher/k3s/server/db/state.db
  cp /var/lib/rancher/k3s/server/token /etc/rancher/k3s/server-token
else
  joined=false
  for ((attempt=0; attempt<120; attempt++)); do
    if aws secretsmanager get-secret-value --secret-id "$secret_arn" --query SecretString --output text \
      > /run/havcon-private/join.json 2>/dev/null && \
      python3 -c 'import json; d=json.load(open("/run/havcon-private/join.json")); assert d["ready"] is True and d["token"].startswith("K10") and d["server_url"].startswith("https://")' 2>/dev/null; then
      joined=true
      break
    fi
    sleep 10
  done
  [ "$joined" = true ] || { echo 'Ready agent bootstrap value unavailable' >&2; exit 1; }
  python3 -c 'import json; from pathlib import Path; d=json.load(open("/run/havcon-private/join.json")); Path("/etc/rancher/k3s/agent-token").write_text(d["token"]+"\n")'
fi

python3 <<'PY'
import json
import os
from pathlib import Path
r = os.environ["HAVCON_ROLE"]
ip = os.environ["HAVCON_PRIVATE_IP"]
cfg = {
    "node-name": os.environ["HAVCON_INSTANCE_ID"],
    "node-ip": ip,
    "kubelet-arg": ["provider-id=aws:///{}/{}".format(os.environ["HAVCON_ZONE"], os.environ["HAVCON_INSTANCE_ID"])],
    "node-label": ["capacity=" + ("spot" if r == "agent" else "on-demand")],
}
if r == "agent":
    cfg.update({"server": json.load(open("/run/havcon-private/join.json"))["server_url"],
                "token-file": "/etc/rancher/k3s/agent-token", "node-taint": ["spot=true:NoSchedule"]})
else:
    cfg.update({"token-file": "/etc/rancher/k3s/server-token", "secrets-encryption": True,
                "disable-cloud-controller": True, "disable": ["servicelb", "traefik"],
                "tls-san": [ip, os.environ["HAVCON_PUBLIC_IP"]], "write-kubeconfig-mode": "0600"})
    if r == "server":
        cfg["agent-token-file"] = "/etc/rancher/k3s/agent-token"
# JSON is a YAML subset. No shell interpolation or credentials in argv.
Path("/etc/rancher/k3s/config.yaml").write_text(json.dumps(cfg, indent=2) + "\n")
PY
chmod 0600 /etc/rancher/k3s/*
INSTALL_K3S_SKIP_DOWNLOAD=true INSTALL_K3S_EXEC="$([ "$role" = agent ] && echo agent || echo server)" \
  sh /run/havcon-install-k3s.sh
if [ "$role" != agent ]; then
  ready=false
  for ((attempt=0; attempt<120; attempt++)); do
    if k3s kubectl get --raw=/readyz >/dev/null 2>&1; then ready=true; break; fi
    sleep 5
  done
  [ "$ready" = true ] || { echo 'K3s API did not become ready' >&2; exit 1; }
  if [ "$role" = server ]; then
    k3s kubectl apply -f controllers.yaml
    python3 <<'PY'
import json
import os
from pathlib import Path
d = {"ready": True, "server_url": "https://"+os.environ["HAVCON_PRIVATE_IP"]+":6443",
     "token": Path("/var/lib/rancher/k3s/server/agent-token").read_text().strip()}
assert d["token"].startswith("K10")
Path("/run/havcon-private/join-publish.json").write_text(json.dumps(d))
PY
    aws secretsmanager put-secret-value --secret-id "$secret_arn" \
      --secret-string file:///run/havcon-private/join-publish.json --output json > /dev/null
  else
    # Backup procedure disables CA before snapshot. Keep restored CA disabled;
    # restore instance role also has no ASG mutation permission.
    k3s kubectl -n kube-system scale deployment/cluster-autoscaler --replicas=0
  fi
fi
touch /opt/havcon-bootstrap/complete
echo "Havcon $role bootstrap completed"
