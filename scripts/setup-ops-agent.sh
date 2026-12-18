#!/bin/bash
set -e
if ! dpkg -s google-cloud-ops-agent >/dev/null 2>&1; then
    curl -fsSL https://dl.google.com/cloudagents/add-google-cloud-ops-agent-repo.sh -o /tmp/install-ops.sh
    bash /tmp/install-ops.sh --also-install
fi
cp -n /etc/google-cloud-ops-agent/config.yaml /etc/google-cloud-ops-agent/config.yaml.bak
install -m 0644 "$1" /etc/google-cloud-ops-agent/config.yaml
systemctl restart google-cloud-ops-agent
systemctl list-units 'google-cloud-ops-agent*' --no-pager
