#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

# Jenkins agent settings. Edit these values when installing another agent.
JENKINS_URL="http://10.88.95.1:8080/"
AGENT_NAME="edm-g-8mp_w_edm-g-wb"
AGENT_USER="CHANGE_ME_RIG_USER"
SERVICE_NAME="jenkins-agent.service"
JAVA_PACKAGE="openjdk-17-jre-headless"

log() {
    printf '[jenkins-agent] %s\n' "$*"
}

die() {
    printf '[jenkins-agent] ERROR: %s\n' "$*" >&2
    exit 1
}

if [[ ${EUID} -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "This installer requires root privileges and sudo is not installed."
    log "Requesting sudo privileges..."
    exec sudo -- "$0" "$@"
fi

[[ -d /run/systemd/system ]] || die "systemd is not running on this host."
command -v apt-get >/dev/null 2>&1 || die "This installer supports Ubuntu/Debian systems with apt-get."
id "$AGENT_USER" >/dev/null 2>&1 || die "Linux user '$AGENT_USER' does not exist."

AGENT_GROUP="$(id -gn "$AGENT_USER")"
AGENT_HOME="$(getent passwd "$AGENT_USER" | awk -F: '{print $6}')"
[[ -n "$AGENT_HOME" && -d "$AGENT_HOME" ]] || die "Cannot determine the home directory for '$AGENT_USER'."

WORK_DIR="${AGENT_HOME}/Jenkins"
AGENT_JAR="${WORK_DIR}/agent.jar"
SECRET_FILE="${WORK_DIR}/secret"
UNIT_FILE="/etc/systemd/system/${SERVICE_NAME}"
AGENT_JAR_URL="${JENKINS_URL%/}/jnlpJars/agent.jar"

tmp_dir="$(mktemp -d /tmp/jenkins-agent-install.XXXXXX)"
cleanup() {
    unset AGENT_SECRET 2>/dev/null || true
    if [[ -n ${tmp_dir:-} && -d "$tmp_dir" && "$tmp_dir" == /tmp/jenkins-agent-install.* ]]; then
        rm -rf -- "$tmp_dir"
    fi
}
trap cleanup EXIT INT TERM

log "Installing curl, CA certificates, and Java runtime..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y curl ca-certificates "$JAVA_PACKAGE"

JAVA_BIN="$(command -v java)"
[[ -x "$JAVA_BIN" ]] || die "Java was installed but no java executable was found."

log "Creating ${WORK_DIR}..."
install -d -o "$AGENT_USER" -g "$AGENT_GROUP" -m 0750 "$WORK_DIR"

log "Downloading agent.jar from ${AGENT_JAR_URL}..."
curl --fail --location --silent --show-error --retry 3 \
    --output "${tmp_dir}/agent.jar" \
    "$AGENT_JAR_URL"
[[ -s "${tmp_dir}/agent.jar" ]] || die "Downloaded agent.jar is empty."
install -o "$AGENT_USER" -g "$AGENT_GROUP" -m 0644 \
    "${tmp_dir}/agent.jar" "$AGENT_JAR"

if [[ ! -t 0 ]]; then
    die "Secret input requires an interactive terminal. Run this script directly in a terminal."
fi

printf '\n'
log "Open the Jenkins node page for '${AGENT_NAME}' and copy its inbound agent secret."
log "Paste only the secret below. Your input will not be displayed."
IFS= read -r -s -p "Enter the Jenkins agent secret: " AGENT_SECRET
printf '\n'

[[ -n "$AGENT_SECRET" ]] || die "The secret cannot be empty."
if [[ ! "$AGENT_SECRET" =~ ^[[:xdigit:]]{64}$ ]]; then
    die "The secret must be the 64-character hexadecimal value shown by Jenkins."
fi

printf '%s\n' "$AGENT_SECRET" > "${tmp_dir}/secret"
install -o "$AGENT_USER" -g "$AGENT_GROUP" -m 0600 \
    "${tmp_dir}/secret" "$SECRET_FILE"
unset AGENT_SECRET
log "Created protected secret file: ${SECRET_FILE}"

cat > "${tmp_dir}/${SERVICE_NAME}" <<EOF
[Unit]
Description=Jenkins Inbound Agent - ${AGENT_NAME}
Wants=network-online.target
After=network-online.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=${AGENT_USER}
Group=${AGENT_GROUP}
WorkingDirectory=${WORK_DIR}
Environment="HOME=${AGENT_HOME}"
Environment="PATH=${AGENT_HOME}/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
ExecStart=${JAVA_BIN} -jar ${AGENT_JAR} -url ${JENKINS_URL} -secret @${SECRET_FILE} -name ${AGENT_NAME} -webSocket -workDir ${WORK_DIR}
Restart=always
RestartSec=10
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF

install -o root -g root -m 0644 "${tmp_dir}/${SERVICE_NAME}" "$UNIT_FILE"

log "Enabling and starting ${SERVICE_NAME}..."
systemctl daemon-reload
systemctl enable "$SERVICE_NAME"
if ! systemctl restart "$SERVICE_NAME"; then
    systemctl status "$SERVICE_NAME" --no-pager --full || true
    die "The service could not be started. Review the status output above."
fi

if systemctl is-active --quiet "$SERVICE_NAME"; then
    log "Installation complete. ${SERVICE_NAME} is active."
    log "Check Jenkins to confirm that '${AGENT_NAME}' is online."
    log "View logs with: sudo journalctl -u ${SERVICE_NAME} -f"
else
    systemctl status "$SERVICE_NAME" --no-pager --full || true
    die "The service did not start successfully. Review the status output above."
fi
