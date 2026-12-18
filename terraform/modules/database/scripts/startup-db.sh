#!/bin/bash
# Startup script for MySQL VMs (role = primary | replica). Idempotent: safe on every boot.
set -euo pipefail
exec > >(tee -a /var/log/db-startup.log) 2>&1
echo "=== db startup $(date -u +%FT%TZ) ==="

MD="http://metadata.google.internal/computeMetadata/v1"
meta() { curl -fsS -H "Metadata-Flavor: Google" "$MD/$1"; }
attr() { meta "instance/attributes/$1"; }

ROLE=$(attr db_role); PREFIX=$(attr prefix); PROJECT=$(meta project/project-id)
PRIMARY_IP=$(attr primary_ip); SERVER_ID=$(attr server_id)
REPL_HOST=$(attr repl_host); APP_HOST=$(attr app_host)
BUCKET=$(attr backups_bucket); PW_LEN=$(attr pw_min_length); REQ_SYMBOL=$(attr pw_require_symbol)
MY_IP=$(meta instance/network-interfaces/0/ip)
SPECIAL=0; [ "$REQ_SYMBOL" = "true" ] && SPECIAL=1

export DEBIAN_FRONTEND=noninteractive
command -v jq >/dev/null || { apt-get update -y; apt-get install -y jq unattended-upgrades; }

# Read a secret with the VM's service account (retries: IAM bindings can take a minute to propagate).
secret() {
  local i token val
  for i in $(seq 1 30); do
    token=$(meta instance/service-accounts/default/token | jq -r .access_token)
    if val=$(curl -fsS -H "Authorization: Bearer $token" \
      "https://secretmanager.googleapis.com/v1/projects/${PROJECT}/secrets/${PREFIX}-$1/versions/latest:access" \
      | jq -r .payload.data | base64 -d) && [ -n "$val" ]; then
      printf '%s' "$val"; return 0
    fi
    sleep 10
  done
  echo "cannot read secret $1" >&2; return 1
}

# ---------- 1. Data disk -> /var/lib/mysql ----------
DEV=/dev/disk/by-id/google-mysql-data
for i in $(seq 1 60); do [ -e "$DEV" ] && break; sleep 2; done
[ -e "$DEV" ] || { echo "data disk not found"; exit 1; }
blkid "$DEV" >/dev/null 2>&1 || mkfs.ext4 -m 0 -F "$DEV"
mkdir -p /var/lib/mysql
mountpoint -q /var/lib/mysql || mount -o discard,defaults "$DEV" /var/lib/mysql
UUID=$(blkid -s UUID -o value "$DEV")
grep -q "$UUID" /etc/fstab || echo "UUID=$UUID /var/lib/mysql ext4 discard,defaults,nofail 0 2" >> /etc/fstab
rmdir /var/lib/mysql/lost+found 2>/dev/null || true


# Prepare existing replica data before package configuration.
if [ "$ROLE" = "replica" ] && [ -f /var/lib/mysql/.platform-configured ] && ! dpkg-query -W -f='${Status}' mysql-server 2>/dev/null | grep -qx 'install ok installed'; then
  mkdir -p /etc/mysql/mysql.conf.d
  cat > /etc/mysql/mysql.conf.d/99-platform.cnf <<CNF
[mysqld]
bind-address = 127.0.0.1
server-id = ${SERVER_ID}
gtid_mode = ON
enforce_gtid_consistency = ON
log_replica_updates = ON
persisted_globals_load = OFF
skip_replica_start = ON
CNF
fi

# ---------- 2. Install MySQL ----------
dpkg -s mysql-server >/dev/null 2>&1 || { apt-get update -y; apt-get install -y mysql-server; }

# ---------- 3. Configuration (rewritten on every boot) ----------
cat > /etc/mysql/mysql.conf.d/99-platform.cnf <<CNF
[mysqld]
bind-address = 127.0.0.1,${MY_IP}
server-id = ${SERVER_ID}
gtid_mode = ON
enforce_gtid_consistency = ON
log_replica_updates = ON
binlog_expire_logs_seconds = 604800
CNF
sed -i -E "s/^[[:space:]]*bind-address[[:space:]]*=.*/bind-address = 127.0.0.1,${MY_IP}/" /etc/mysql/mysql.conf.d/mysqld.cnf
systemctl enable mysql
systemctl restart mysql
for i in $(seq 1 30); do mysqladmin ping >/dev/null 2>&1 && break; sleep 2; done

# ---------- 4. First-time initialisation (marker lives on the data disk) ----------
MARK=/var/lib/mysql/.platform-configured
if [ ! -f "$MARK" ]; then
  echo "first-time init as $ROLE"

  # Password policy enforced inside MySQL (variant: min length 15, symbol required). Not replicated.
  mysql -uroot <<SQL
SET sql_log_bin = 0;
INSTALL COMPONENT 'file://component_validate_password';
SET PERSIST validate_password.length = ${PW_LEN};
SET PERSIST validate_password.policy = 'MEDIUM';
SET PERSIST validate_password.mixed_case_count = 1;
SET PERSIST validate_password.number_count = 1;
SET PERSIST validate_password.special_char_count = ${SPECIAL};
SQL

  if [ "$ROLE" = "primary" ]; then
    ADMIN_PW=$(secret db-admin); RW_PW=$(secret db-app-rw)
    RO_PW=$(secret db-app-ro);   REPL_PW=$(secret db-replication)
    # These statements are binary-logged, so the replica receives users and schema through replication.
    mysql -uroot <<SQL
CREATE DATABASE IF NOT EXISTS campus;
CREATE TABLE IF NOT EXISTS campus.items (id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, title VARCHAR(200) NOT NULL, description TEXT NOT NULL, created_at DATETIME NOT NULL, attachment_key VARCHAR(300), attachment_name VARCHAR(200), attachment_type VARCHAR(100));
CREATE USER IF NOT EXISTS 'admin'@'localhost' IDENTIFIED BY '${ADMIN_PW}';
GRANT ALL PRIVILEGES ON campus.* TO 'admin'@'localhost';
CREATE USER IF NOT EXISTS 'app_rw'@'${APP_HOST}' IDENTIFIED BY '${RW_PW}';
GRANT SELECT, INSERT, UPDATE, DELETE ON campus.* TO 'app_rw'@'${APP_HOST}';
CREATE USER IF NOT EXISTS 'app_ro'@'${APP_HOST}' IDENTIFIED BY '${RO_PW}';
GRANT SELECT ON campus.* TO 'app_ro'@'${APP_HOST}';
CREATE USER IF NOT EXISTS 'repl'@'${REPL_HOST}' IDENTIFIED BY '${REPL_PW}';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'${REPL_HOST}';
SQL
  else
    REPL_PW=$(secret db-replication)
    echo "waiting for primary ${PRIMARY_IP} ..."
    for i in $(seq 1 240); do
      MYSQL_PWD="$REPL_PW" mysql -h "$PRIMARY_IP" -urepl --ssl-mode=REQUIRED -e 'SELECT 1' >/dev/null 2>&1 && break
      sleep 10
    done
    mysql -uroot <<SQL
CHANGE REPLICATION SOURCE TO SOURCE_HOST='${PRIMARY_IP}', SOURCE_USER='repl',
  SOURCE_PASSWORD='${REPL_PW}', SOURCE_AUTO_POSITION=1, SOURCE_SSL=1;
START REPLICA;
SQL
    for i in $(seq 1 60); do
      S=$(mysql -uroot -e 'SHOW REPLICA STATUS\G')
      echo "$S" | grep -q 'Replica_IO_Running: Yes' && echo "$S" | grep -q 'Replica_SQL_Running: Yes' && break
      sleep 5
    done
    # Replica never accepts application writes.
    mysql -uroot -e "SET PERSIST super_read_only = ON; SET PERSIST read_only = ON;"
  fi
  touch "$MARK"
fi

# ---------- 5. Hourly logical backup to the bucket (only on the writable node) ----------
mkdir -p /etc/mysql-platform
printf 'BUCKET=%s\n' "$BUCKET" > /etc/mysql-platform/env
chmod 0400 /etc/mysql-platform/env

cat > /usr/local/sbin/mysql-backup.sh <<'BK'
#!/bin/bash
set -euo pipefail
. /etc/mysql-platform/env
[ "$(mysql -N -uroot -e 'SELECT @@super_read_only')" = "0" ] || { echo "read-only node, skip"; exit 0; }
F=/var/tmp/campus-$(date -u +%Y%m%dT%H%M%SZ).sql.gz
mysqldump -uroot --single-transaction --routines --triggers --set-gtid-purged=OFF --databases campus | gzip > "$F"
TOKEN=$(curl -fsS -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token | jq -r .access_token)
curl -fsS -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/gzip" \
  --data-binary @"$F" "https://storage.googleapis.com/upload/storage/v1/b/${BUCKET}/o?uploadType=media&name=mysql%2F$(basename "$F")" >/dev/null
rm -f "$F"
echo "backup uploaded: $(basename "$F")"
BK
chmod 0750 /usr/local/sbin/mysql-backup.sh

cat > /etc/systemd/system/mysql-backup.service <<'UNIT'
[Unit]
Description=Hourly logical MySQL backup to GCS
After=mysql.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/mysql-backup.sh
UNIT
cat > /etc/systemd/system/mysql-backup.timer <<'UNIT'
[Unit]
Description=Hourly MySQL backup (RPO 1h)
[Timer]
OnCalendar=hourly
Persistent=true
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now mysql-backup.timer
echo "=== db startup done ==="
