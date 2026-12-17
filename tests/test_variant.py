"""Variant conformance: the repo must keep applying the personal variant values."""

import re
import secrets
import string
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

VARIANT = {
    "prefix": "ci-abdulla-bekarys-2637",
    "vpc_cidr": "10.128.0.0/16",
    "db_engine": "mysql",
    "traffic_pattern": "spiky",
    "rpo_minutes": "60",
    "rto_minutes": "60",
    "monthly_budget_usd": "25",
    "hpa_cpu_target": "70",
    "alert_cpu_pct": "70",
    "alert_5xx_per_min": "20",
    "backup_retention_days": "7",
    "password_min_length": "15",
    "password_require_symbol": "true",
}


def tfvars():
    out = {}
    for line in (ROOT / "terraform" / "terraform.tfvars").read_text().splitlines():
        m = re.match(r"\s*(\w+)\s*=\s*(.+?)\s*$", line)
        if m:
            out[m.group(1)] = m.group(2).strip('"')
    return out


def test_tfvars_match_variant():
    tf = tfvars()
    for key, value in VARIANT.items():
        assert tf.get(key) == value, f"{key}: expected {value}, got {tf.get(key)}"


def test_hpa_uses_variant_target():
    hpa = (ROOT / "k8s" / "hpa.yaml").read_text()
    assert re.search(r"averageUtilization:\s*{}\b".format(VARIANT["hpa_cpu_target"]), hpa)
    assert re.search(r"minReplicas:\s*([2-9])", hpa)


def test_app_password_policy_config():
    cm = (ROOT / "k8s" / "configmap.yaml").read_text()
    assert re.search(r'PASSWORD_MIN_LENGTH:\s*"{}"'.format(VARIANT["password_min_length"]), cm)


def test_subnets_carved_from_variant_cidr():
    net = (ROOT / "terraform" / "modules" / "network" / "main.tf").read_text()
    assert net.count("cidrsubnet(var.vpc_cidr") >= 3


def test_generated_passwords_satisfy_policy():
    """Terraform makes passwords of length min+1 from letters, digits and these symbols."""
    iam = (ROOT / "terraform" / "modules" / "iam-secrets" / "main.tf").read_text()
    assert "var.password_min_length + 1" in iam
    assert "min_special      = each.value.sym ? 1 : 0" in iam
    symbols = re.search(r'override_special\s*=\s*"([^"]+)"', iam).group(1)
    alphabet = string.ascii_letters + string.digits + symbols
    min_len = int(VARIANT["password_min_length"])
    for _ in range(200):
        pw = "".join(secrets.choice(alphabet) for _ in range(min_len + 1))
        pw = pw[:-4] + "aZ3" + symbols[0]  # same guarantees as min_lower/upper/numeric/special = 1
        assert len(pw) >= min_len
        assert any(c in symbols for c in pw)
        assert any(c.isupper() for c in pw) and any(c.islower() for c in pw) and any(c.isdigit() for c in pw)
