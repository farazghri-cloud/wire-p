#!/usr/bin/env bash
# ==============================================================================
#  WG_Panel (wire-p) — One-Line Automated Installer for Ubuntu / Debian
#  Repository: https://github.com/farazghri-cloud/wire-p
#  Based on Azumi67/WG_Panel (Apache-2.0 License)
# ==============================================================================
set -euo pipefail

# ----------------------------- Defaults ---------------------------------------
REPO_URL="${WG_REPO_URL:-https://github.com/farazghri-cloud/wire-p.git}"
REPO_BRANCH="${WG_REPO_BRANCH:-main}"

ROLE=""                  # panel | node
ACTION="install"         # install | update | uninstall
INSTALL_DIR=""
PORT=""
DOMAIN=""
EMAIL=""
WITH_WG=""               # yes | no | ""
WG_IFACE="wg0"
WG_PORT="51820"
WG_SUBNET="10.66.66.1/24"
INSTALL_WORKERS="yes"
NON_INTERACTIVE="no"

PG_DB="wgpanel"
PG_USER="wgpanel"
PG_PASS=""

# ----------------------------- Colors & Logging -------------------------------
if [[ -t 1 ]]; then
  C_RESET='\033[0m'
  C_BOLD='\033[1m'
  C_DIM='\033[2m'
  C_RED='\033[0;31m'
  C_GRN='\033[0;32m'
  C_YEL='\033[1;33m'
  C_BLU='\033[0;34m'
  C_CYN='\033[0;36m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GRN='' C_YEL='' C_BLU='' C_CYN=''
fi

info() { printf "${C_CYN}[INFO]${C_RESET} %s\n" "$*"; }
ok()   { printf "${C_GRN}[ OK ]${C_RESET} %s\n" "$*"; }
warn() { printf "${C_YEL}[WARN]${C_RESET} %s\n" "$*" >&2; }
err()  { printf "${C_RED}[ERR ]${C_RESET} %s\n" "$*" >&2; }
die()  { err "$*"; exit 1; }
step() { printf "\n${C_BOLD}${C_BLU}==> %s${C_RESET}\n" "$*"; }

banner() {
  printf "${C_CYN}${C_BOLD}"
  cat <<'EOF'
 __        ______      ____                  _
 \ \      / / ___|    |  _ \ __ _ _ __   ___| |
  \ \ /\ / / |  _     | |_) / _` | '_ \ / _ \ |
   \ V  V /| |_| |    |  __/ (_| | | | |  __/ |
    \_/\_/  \____|____|_|   \__,_|_| |_|\___|_|
                |_____|  One-Line Installer
EOF
  printf "${C_RESET}\n"
}

usage() {
  cat <<'EOF'
WG_Panel (wire-p) One-Line Installer

Usage:
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) [OPTIONS]

Modes:
  --panel                 Install the full Web Panel + PostgreSQL + Workers (default)
  --node                  Install the remote Node Agent only (no PostgreSQL)
  --update                Safely update an existing Panel or Node installation
  --uninstall             Stop and remove WG_Panel services (interactive confirmation)

Options:
  --port <PORT>           Web Panel port (default: 8000 HTTP / 443 HTTPS)
                          or Node Agent port (default: 9898 HTTP / 8443 HTTPS)
  --domain <DOMAIN>       Enable automatic HTTPS via Let's Encrypt (Certbot)
  --email <EMAIL>         Email for Let's Encrypt notices (default: admin@<DOMAIN>)
  --dir <PATH>            Installation directory
                          (default: /usr/local/bin/WG_Panel for panel,
                                    /usr/local/bin/wg_panel for node)
  --with-wg               Create and start initial WireGuard interface (wg0)
  --no-wg                 Skip creating initial WireGuard interface
  --wg-port <PORT>        UDP port for initial wg0 interface (default: 51820)
  --wg-subnet <CIDR>      IPv4 address/CIDR for wg0 (default: 10.66.66.1/24)
  --no-workers            Skip installing the 4 reseller background worker services
  --repo <URL>            Override Git repository URL
  --branch <BRANCH>       Override Git branch (default: main)
  -y, --yes               Non-interactive mode (accept defaults for unspecified options)
  -h, --help              Show this help message

Examples:
  # Interactive 1-line install (asks 2-3 quick questions):
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh)

  # Fully unattended HTTP panel on port 8000 + WireGuard wg0:
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) --panel --port 8000 --with-wg --yes

  # Fully unattended HTTPS panel with Let's Encrypt:
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) --panel --domain panel.example.com --email admin@example.com --yes

  # Remote Node Agent install:
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) --node --yes

  # Update existing installation:
  bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) --update
EOF
}

# ----------------------------- Argument Parsing -------------------------------
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --panel)      ROLE="panel"; shift ;;
      --node)       ROLE="node"; shift ;;
      --update)     ACTION="update"; shift ;;
      --uninstall)  ACTION="uninstall"; shift ;;
      --port)       [[ $# -ge 2 ]] || die "--port requires a value"; PORT="$2"; shift 2 ;;
      --domain)     [[ $# -ge 2 ]] || die "--domain requires a value"; DOMAIN="$2"; shift 2 ;;
      --email)      [[ $# -ge 2 ]] || die "--email requires a value"; EMAIL="$2"; shift 2 ;;
      --dir)        [[ $# -ge 2 ]] || die "--dir requires a value"; INSTALL_DIR="$2"; shift 2 ;;
      --with-wg)    WITH_WG="yes"; shift ;;
      --no-wg)      WITH_WG="no"; shift ;;
      --wg-port)    [[ $# -ge 2 ]] || die "--wg-port requires a value"; WG_PORT="$2"; shift 2 ;;
      --wg-subnet)  [[ $# -ge 2 ]] || die "--wg-subnet requires a value"; WG_SUBNET="$2"; shift 2 ;;
      --no-workers) INSTALL_WORKERS="no"; shift ;;
      --repo)       [[ $# -ge 2 ]] || die "--repo requires a value"; REPO_URL="$2"; shift 2 ;;
      --branch)     [[ $# -ge 2 ]] || die "--branch requires a value"; REPO_BRANCH="$2"; shift 2 ;;
      -y|--yes)     NON_INTERACTIVE="yes"; shift ;;
      -h|--help)    usage; exit 0 ;;
      *)            die "Unknown option: $1 (use --help for usage)" ;;
    esac
  done
}

# ----------------------------- Helpers ----------------------------------------
has_tty() {
  # Only prompt interactively when stdin (fd 0) is a real TTY.
  # When invoked via `curl ... | sudo bash`, sudo (with use_pty on Ubuntu 24+/26+)
  # creates an inner /dev/tty that never receives keyboard input from the outer terminal.
  [[ "$NON_INTERACTIVE" == "no" ]] && [[ -t 0 ]]
}

prompt_input() {
  local label="$1"
  local default_val="${2:-}"
  local reply=""
  if ! has_tty; then
    printf '%s' "$default_val"
    return 0
  fi
  if [[ -n "$default_val" ]]; then
    printf "${C_BOLD}%s${C_RESET} [%s]: " "$label" "$default_val" >&2
  else
    printf "${C_BOLD}%s${C_RESET}: " "$label" >&2
  fi
  IFS= read -r reply || reply=""
  reply="${reply#"${reply%%[![:space:]]*}"}"
  reply="${reply%"${reply##*[![:space:]]}"}"
  if [[ -z "$reply" ]]; then
    printf '%s' "$default_val"
  else
    printf '%s' "$reply"
  fi
}

prompt_confirm() {
  local label="$1"
  local default_yes="${2:-yes}"
  local hint="Y/n"
  [[ "$default_yes" == "no" ]] && hint="y/N"
  if ! has_tty; then
    [[ "$default_yes" == "yes" ]] && return 0 || return 1
  fi
  local reply=""
  printf "${C_BOLD}%s${C_RESET} [%s]: " "$label" "$hint" >&2
  IFS= read -r reply || reply=""
  reply="${reply,,}"
  if [[ -z "$reply" ]]; then
    [[ "$default_yes" == "yes" ]] && return 0 || return 1
  fi
  [[ "$reply" == "y" || "$reply" == "yes" ]]
}

valid_port() {
  local p="$1"
  [[ "$p" =~ ^[0-9]+$ ]] && (( p >= 1 && p <= 65535 ))
}

require_root_and_os() {
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    die "Please run this installer as root (e.g. sudo bash install.sh)."
  fi
  if ! command -v apt-get >/dev/null 2>&1; then
    die "Unsupported OS: apt-get not found. This installer supports Ubuntu and Debian."
  fi
  if ! command -v systemctl >/dev/null 2>&1 || [[ ! -d /run/systemd/system ]]; then
    die "systemd is required to run WG_Panel services."
  fi
}

detect_public_ip() {
  local ip=""
  for url in "https://api.ipify.org" "https://ifconfig.me/ip" "https://icanhazip.com"; do
    ip="$(curl -4 -fsS --max-time 4 "$url" 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
      printf '%s' "$ip"
      return 0
    fi
  done
  ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}' || true)"
  printf '%s' "${ip:-YOUR_SERVER_IP}"
}

apt_install_pkgs() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -o Acquire::Retries=3
  apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    "$@"
}

open_ufw_port() {
  local port="$1"
  local proto="${2:-tcp}"
  if command -v ufw >/dev/null 2>&1; then
    if ufw status 2>/dev/null | grep -qi "^Status: active"; then
      ufw allow "${port}/${proto}" >/dev/null 2>&1 && ok "Opened UFW port ${port}/${proto}" || warn "Could not open UFW port ${port}/${proto}"
    fi
  fi
}

# ----------------------------- Source Sync ------------------------------------
sync_source_repo() {
  local target="$1"
  step "Downloading WG_Panel source into ${target}"

  if [[ -d "${target}/.git" ]]; then
    info "Existing Git repository found at ${target}; updating code safely..."
    git config --global --add safe.directory "$target" >/dev/null 2>&1 || true
    git -C "$target" remote set-url origin "$REPO_URL" >/dev/null 2>&1 || true
    git -C "$target" fetch --depth 1 origin "$REPO_BRANCH"
    git -C "$target" checkout -B "$REPO_BRANCH" "origin/${REPO_BRANCH}"
    ok "Source updated to latest ${REPO_BRANCH}"
  elif [[ -d "$target" && -n "$(ls -A "$target" 2>/dev/null || true)" ]]; then
    if [[ -f "${target}/app.py" && -f "${target}/requirements.txt" ]]; then
      info "Existing WG_Panel installation detected at ${target}; overlaying fresh code while preserving runtime data..."
      local tmp_clone rc=0
      tmp_clone="$(mktemp -d /tmp/wgpanel-src-XXXXXX)"
      git clone --depth 1 --branch "$REPO_BRANCH" "$REPO_URL" "$tmp_clone"
      python3 - "$tmp_clone" "$target" <<'PY' || rc=$?
import os, shutil, sys
from pathlib import Path

src = Path(sys.argv[1])
dst = Path(sys.argv[2])
PROTECTED = {
    ".git", ".env", "instance", "venv", ".venv", "backups",
    "restore_snapshots", "node_modules", "__pycache__",
    ".panel-update-backups", "update_backups", "db",
}
for root, dirs, files in os.walk(src):
    rel_root = Path(root).relative_to(src)
    dirs[:] = [d for d in dirs if d not in PROTECTED and not (rel_root == Path("agent") and d in ("venv", ".venv"))]
    for name in files:
        if name in PROTECTED or name == ".env" or name.endswith((".db", ".sqlite", ".sqlite3", ".log", ".pem", ".key")):
            continue
        s = Path(root) / name
        t = dst / rel_root / name
        t.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(s, t)
PY
      rm -rf "$tmp_clone"
      [[ $rc -eq 0 ]] || die "Failed to overlay updated source files."
      ok "Code updated safely (existing .env, instance/, and venv/ preserved)"
    else
      die "Directory ${target} already exists and is not a WG_Panel installation. Choose another path with --dir."
    fi
  else
    mkdir -p "$(dirname "$target")"
    git clone --depth 1 --branch "$REPO_BRANCH" "$REPO_URL" "$target"
    git config --global --add safe.directory "$target" >/dev/null 2>&1 || true
    ok "Source cloned to ${target}"
  fi
}

# ----------------------------- PostgreSQL Setup -------------------------------
ensure_modern_pg_client() {
  local max_ver=0
  local d ver
  if [[ -d /usr/lib/postgresql ]]; then
    for d in /usr/lib/postgresql/*; do
      ver="$(basename "$d")"
      if [[ "$ver" =~ ^[0-9]+$ && -x "${d}/bin/pg_restore" ]]; then
        if (( ver > max_ver )); then
          max_ver="$ver"
        fi
      fi
    done
  fi
  if (( max_ver == 0 )) && command -v pg_restore >/dev/null 2>&1; then
    ver="$(pg_restore --version 2>/dev/null | grep -oE '[0-9]+' | head -n1 || echo 0)"
    if [[ "$ver" =~ ^[0-9]+$ ]]; then
      max_ver="$ver"
    fi
  fi
  if (( max_ver >= 18 )); then
    ok "PostgreSQL client tools (v${max_ver}) ready for cross-version backup restore"
    return 0
  fi

  step "Installing postgresql-client-18 for cross-version Ubuntu 22/24/26 backup compatibility"
  if ! command -v apt-get >/dev/null 2>&1; then
    return 0
  fi
  export DEBIAN_FRONTEND=noninteractive
  if ! apt_install_pkgs postgresql-common ca-certificates curl; then
    warn "Could not install postgresql-common; continuing with OS default PostgreSQL client (v${max_ver})."
    return 0
  fi
  if [[ ! -f /etc/apt/sources.list.d/pgdg.sources && ! -f /etc/apt/sources.list.d/pgdg.list ]]; then
    if [[ -x /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh ]]; then
      if ! /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y; then
        warn "Could not enable PostgreSQL PGDG repo; continuing with OS default client (v${max_ver})."
        return 0
      fi
    else
      warn "PGDG helper script not found; continuing with OS default client (v${max_ver})."
      return 0
    fi
  fi
  if apt-get install -y --no-install-recommends \
      -o Dpkg::Options::="--force-confdef" \
      -o Dpkg::Options::="--force-confold" \
      postgresql-client-18; then
    ok "postgresql-client-18 installed (supports restoring backups from Ubuntu 22/24/26)"
  else
    warn "Could not install postgresql-client-18; continuing with OS default client (v${max_ver})."
  fi
}

setup_postgresql() {
  local env_file="$1"
  step "Setting up PostgreSQL database"

  # Preserve existing valid DATABASE_URL if already configured
  if [[ -f "$env_file" ]]; then
    local existing_url
    existing_url="$(grep -E '^DATABASE_URL=' "$env_file" | head -n1 | cut -d'=' -f2- | tr -d '\r' || true)"
    if [[ -n "$existing_url" && "$existing_url" != *"CHANGE_ME"* && "$existing_url" == postgresql* ]]; then
      info "Existing PostgreSQL DATABASE_URL detected in .env — preserving current database configuration."
      systemctl enable --now postgresql >/dev/null 2>&1 || true
      return 0
    fi
  fi

  systemctl enable --now postgresql

  local tries=0
  until runuser -u postgres -- pg_isready -q 2>/dev/null; do
    tries=$((tries + 1))
    [[ $tries -lt 20 ]] || die "PostgreSQL did not become ready in time."
    sleep 1
  done

  # Hex password is 100% URL-safe (no manual URL-encoding needed)
  PG_PASS="$(openssl rand -hex 24)"

  local role_exists
  role_exists="$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='${PG_USER}'" 2>/dev/null | tr -d '[:space:]')"
  if [[ "$role_exists" == "1" ]]; then
    info "PostgreSQL user '${PG_USER}' already exists; updating password for fresh .env..."
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "ALTER ROLE \"${PG_USER}\" WITH LOGIN PASSWORD '${PG_PASS}';" >/dev/null
  else
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "CREATE ROLE \"${PG_USER}\" WITH LOGIN PASSWORD '${PG_PASS}';" >/dev/null
    ok "Created PostgreSQL user '${PG_USER}'"
  fi

  local db_exists
  db_exists="$(runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${PG_DB}'" 2>/dev/null | tr -d '[:space:]')"
  if [[ "$db_exists" != "1" ]]; then
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${PG_DB}\" OWNER \"${PG_USER}\";" >/dev/null
    ok "Created PostgreSQL database '${PG_DB}'"
  else
    info "PostgreSQL database '${PG_DB}' already exists; ensuring ownership..."
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "ALTER DATABASE \"${PG_DB}\" OWNER TO \"${PG_USER}\";" >/dev/null
  fi

  runuser -u postgres -- psql -d "${PG_DB}" -v ON_ERROR_STOP=1 -c "GRANT ALL PRIVILEGES ON SCHEMA public TO \"${PG_USER}\";" >/dev/null 2>&1 || true

  # Verify TCP password login on 127.0.0.1:5432
  if ! PGPASSWORD="$PG_PASS" psql -h 127.0.0.1 -U "$PG_USER" -d "$PG_DB" -c "SELECT 1;" >/dev/null 2>&1; then
    die "PostgreSQL connection test failed for ${PG_USER}@127.0.0.1:5432/${PG_DB}."
  fi
  ok "PostgreSQL ready and verified on 127.0.0.1:5432/${PG_DB}"
}

# ----------------------------- TLS (Certbot) ----------------------------------
obtain_tls_cert() {
  local domain="$1"
  local email="$2"
  local cert="/etc/letsencrypt/live/${domain}/fullchain.pem"
  local key="/etc/letsencrypt/live/${domain}/privkey.pem"

  if [[ -f "$cert" && -f "$key" ]]; then
    ok "Existing Let's Encrypt certificate found for ${domain}"
    return 0
  fi

  step "Obtaining Let's Encrypt TLS certificate for ${domain}"
  if ! command -v certbot >/dev/null 2>&1; then
    apt_install_pkgs certbot
  fi
  open_ufw_port 80 tcp

  if certbot certonly --standalone --non-interactive --agree-tos \
      --email "$email" -d "$domain"; then
    ok "TLS certificate obtained for ${domain}"
    return 0
  else
    warn "Could not obtain Let's Encrypt certificate for ${domain} (check DNS A record & port 80)."
    warn "Falling back to HTTP for now. You can enable TLS anytime later via: sudo wgpanel"
    return 1
  fi
}

# ----------------------------- WireGuard wg0 Setup ----------------------------
setup_wireguard_interface() {
  local iface="$1"
  local subnet="$2"
  local wg_port="$3"
  local conf_file="/etc/wireguard/${iface}.conf"

  step "Configuring initial WireGuard interface (${iface})"

  mkdir -p /etc/wireguard
  chmod 700 /etc/wireguard

  # Enable IPv4 forwarding persistently
  cat >/etc/sysctl.d/99-wgpanel.conf <<'EOF'
net.ipv4.ip_forward=1
EOF
  sysctl -p /etc/sysctl.d/99-wgpanel.conf >/dev/null 2>&1 || sysctl -w net.ipv4.ip_forward=1 >/dev/null

  if [[ -f "$conf_file" ]]; then
    info "${conf_file} already exists — skipping creation to preserve existing peers."
    systemctl enable --now "wg-quick@${iface}" >/dev/null 2>&1 || true
    return 0
  fi

  local wan_iface
  wan_iface="$(ip -4 route show default 2>/dev/null | awk '/default/ {print $5; exit}' || true)"
  if [[ -z "$wan_iface" ]]; then
    warn "Could not detect default WAN network interface; skipping automatic wg0 creation."
    return 0
  fi

  local wg_network
  wg_network="$(python3 - "$subnet" <<'PY'
import ipaddress, sys
print(ipaddress.ip_interface(sys.argv[1]).network)
PY
)"

  local priv_key
  priv_key="$(wg genkey)"

  umask 077
  cat >"$conf_file" <<EOF
[Interface]
Address = ${subnet}
ListenPort = ${wg_port}
PrivateKey = ${priv_key}
PostUp = iptables -t nat -A POSTROUTING -s ${wg_network} -o ${wan_iface} -j MASQUERADE; iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -s ${wg_network} -o ${wan_iface} -j MASQUERADE; iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
EOF
  chmod 600 "$conf_file"

  systemctl enable --now "wg-quick@${iface}"
  open_ufw_port "$wg_port" udp
  ok "WireGuard interface ${iface} is active (${subnet}, UDP ${wg_port}, WAN=${wan_iface})"
}

# ----------------------------- Panel Installation -----------------------------
install_panel() {
  INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin/WG_Panel}"

  # Minimal interactive questions (only if not provided via flags and TTY exists)
  if has_tty; then
    if [[ -z "$DOMAIN" ]]; then
      DOMAIN="$(prompt_input "Domain for automatic HTTPS (leave blank for HTTP via IP)" "")"
    fi
    if [[ -n "$DOMAIN" && -z "$EMAIL" ]]; then
      EMAIL="$(prompt_input "Email for Let's Encrypt TLS certificate" "admin@${DOMAIN}")"
    fi
    if [[ -z "$PORT" ]]; then
      local default_port="8000"
      [[ -n "$DOMAIN" ]] && default_port="443"
      PORT="$(prompt_input "Web Panel port" "$default_port")"
    fi
    if [[ -z "$WITH_WG" && ! -f "/etc/wireguard/${WG_IFACE}.conf" ]]; then
      if prompt_confirm "Create an initial WireGuard interface (${WG_IFACE} on UDP ${WG_PORT}) now?" "yes"; then
        WITH_WG="yes"
      else
        WITH_WG="no"
      fi
    fi
  fi

  if [[ -n "$DOMAIN" && -z "$EMAIL" ]]; then
    EMAIL="admin@${DOMAIN}"
  fi
  if [[ -z "$PORT" ]]; then
    [[ -n "$DOMAIN" ]] && PORT="443" || PORT="8000"
  fi
  if [[ -z "$WITH_WG" ]] && ! ls /etc/wireguard/*.conf >/dev/null 2>&1; then
    WITH_WG="yes"
  fi
  valid_port "$PORT" || die "Invalid port: ${PORT}"
  valid_port "$WG_PORT" || die "Invalid WireGuard port: ${WG_PORT}"

  # 1. System packages
  step "Installing system dependencies & PostgreSQL"
  apt_install_pkgs \
    ca-certificates curl git jq openssl \
    python3 python3-venv python3-pip python3-dev \
    build-essential libffi-dev libssl-dev \
    wireguard wireguard-tools iptables nftables iproute2 \
    postgresql postgresql-client
  ok "System packages installed"
  ensure_modern_pg_client

  # 2. Clone / update source
  sync_source_repo "$INSTALL_DIR"

  # 3. Python virtualenv & dependencies
  step "Creating Python virtual environment & installing dependencies"
  local venv_dir="${INSTALL_DIR}/venv"
  local vpy="${venv_dir}/bin/python"
  if [[ ! -x "$vpy" ]]; then
    python3 -m venv "$venv_dir"
  fi
  "$vpy" -m pip install --upgrade --quiet pip wheel
  if ! "$vpy" -m pip install --require-hashes -r "${INSTALL_DIR}/requirements.txt"; then
    warn "Pinned hash install failed on this Python/architecture; falling back to requirements.in..."
    "$vpy" -m pip install -r "${INSTALL_DIR}/requirements.in"
  fi
  if [[ -f "${INSTALL_DIR}/requirements-postgres.txt" ]]; then
    "$vpy" -m pip install -r "${INSTALL_DIR}/requirements-postgres.txt"
  fi
  "$vpy" -m pip check || true
  ok "Python dependencies installed and verified"

  # 4. PostgreSQL setup
  local env_file="${INSTALL_DIR}/.env"
  setup_postgresql "$env_file"

  # 5. TLS (if domain requested)
  local tls_enabled="false"
  local cert_path=""
  local key_path=""
  if [[ -n "$DOMAIN" ]]; then
    if obtain_tls_cert "$DOMAIN" "$EMAIL"; then
      tls_enabled="true"
      cert_path="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
      key_path="/etc/letsencrypt/live/${DOMAIN}/privkey.pem"
    else
      DOMAIN=""
      [[ "$PORT" == "443" ]] && PORT="8000"
    fi
  fi

  # 6. Write .env, panel_settings.json, runtime.json
  step "Configuring Panel environment and runtime files"
  mkdir -p "${INSTALL_DIR}/instance"
  chmod 700 "${INSTALL_DIR}/instance"

  "$vpy" - "$INSTALL_DIR" "$PG_USER" "$PG_PASS" "$PG_DB" "$tls_enabled" "$DOMAIN" "$PORT" "$cert_path" "$key_path" <<'PY'
import base64
import json
import os
import secrets
import sys
from pathlib import Path

root = Path(sys.argv[1])
pg_user, pg_pass, pg_db = sys.argv[2], sys.argv[3], sys.argv[4]
tls_enabled = sys.argv[5] == "true"
domain = sys.argv[6]
port = int(sys.argv[7])
cert_path = sys.argv[8]
key_path = sys.argv[9]

env_path = root / ".env"
existing = {}
if env_path.is_file():
    for line in env_path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        existing[k.strip()] = v.strip()

def gen_fernet():
    return base64.urlsafe_b64encode(secrets.token_bytes(32)).decode("ascii")

vals = dict(existing)
vals["FLASK_SECRET_KEY"] = existing.get("FLASK_SECRET_KEY") or secrets.token_urlsafe(48)
vals["FERNET_KEY"] = existing.get("FERNET_KEY") or gen_fernet()
vals["WG_RESELLER_ENCRYPTION_KEY"] = existing.get("WG_RESELLER_ENCRYPTION_KEY") or gen_fernet()
vals["WG_BACKUP_ENCRYPTION_KEY"] = existing.get("WG_BACKUP_ENCRYPTION_KEY") or gen_fernet()
vals["API_KEY"] = existing.get("API_KEY") or secrets.token_urlsafe(32)

existing_db = existing.get("DATABASE_URL", "")
if existing_db and "CHANGE_ME" not in existing_db and existing_db.startswith("postgresql"):
    vals["DATABASE_URL"] = existing_db
else:
    vals["DATABASE_URL"] = f"postgresql+psycopg://{pg_user}:{pg_pass}@127.0.0.1:5432/{pg_db}"

vals.setdefault("WG_AUTO_UPGRADE", "1")
vals.setdefault("PG_POOL_SIZE", "5")
vals.setdefault("PG_MAX_OVERFLOW", "5")
vals.setdefault("PG_POOL_TIMEOUT", "10")
vals.setdefault("LOG_LEVEL", "INFO")
vals["SECURE_COOKIES"] = "1" if tls_enabled else "0"
vals.setdefault("WG_TRUSTED_PROXY_NETWORKS", "127.0.0.1/32,::1/128")
vals.setdefault("WG_TRUSTED_HOSTS", "")
vals.setdefault("WIREGUARD_CONF_PATH", "/etc/wireguard")
vals.setdefault("SETUP_TOKEN", "")
vals.setdefault("TG_HEARTBEAT_SEC", "60")
vals.setdefault("WG_ONLINE_PROBE_FIRST", "1")
vals.setdefault("WG_ONLINE_HANDSHAKE_FALLBACK", "0")
vals.setdefault("WG_ONLINE_HANDSHAKE_WINDOW", "45")

ordered = [
    "FLASK_SECRET_KEY", "FERNET_KEY", "WG_RESELLER_ENCRYPTION_KEY",
    "WG_BACKUP_ENCRYPTION_KEY", "API_KEY", "DATABASE_URL",
    "WG_AUTO_UPGRADE", "PG_POOL_SIZE", "PG_MAX_OVERFLOW", "PG_POOL_TIMEOUT",
    "LOG_LEVEL", "SECURE_COOKIES", "WG_TRUSTED_PROXY_NETWORKS",
    "WG_TRUSTED_HOSTS", "WIREGUARD_CONF_PATH", "SETUP_TOKEN",
    "TG_HEARTBEAT_SEC", "WG_ONLINE_PROBE_FIRST",
    "WG_ONLINE_HANDSHAKE_FALLBACK", "WG_ONLINE_HANDSHAKE_WINDOW",
]
lines = [f"{k}={vals[k]}" for k in ordered]
written = set(ordered)
for k, v in vals.items():
    if k not in written:
        lines.append(f"{k}={v}")

tmp_env = env_path.with_suffix(".env.tmp")
tmp_env.write_text("\n".join(lines) + "\n", encoding="utf-8")
os.chmod(tmp_env, 0o600)
os.replace(tmp_env, env_path)

ps_path = root / "instance" / "panel_settings.json"
ps = {
    "tls_enabled": tls_enabled,
    "domain": domain if tls_enabled else "",
    "force_https_redirect": tls_enabled,
    "hsts": False,
    "http_port": 80 if tls_enabled else port,
    "https_port": port if tls_enabled else 443,
    "tls_cert_path": cert_path if tls_enabled else "",
    "tls_key_path": key_path if tls_enabled else "",
}
ps_path.write_text(json.dumps(ps, indent=2) + "\n", encoding="utf-8")
os.chmod(ps_path, 0o600)

rt_path = root / "instance" / "runtime.json"
rt = {
    "bind": f"0.0.0.0:{port}",
    "port": port,
    "workers": 0,
    "threads": 4,
    "timeout": 60,
    "graceful_timeout": 30,
    "loglevel": "info",
}
rt_path.write_text(json.dumps(rt, indent=2) + "\n", encoding="utf-8")
os.chmod(rt_path, 0o600)

# Write root marker for `sudo wgpanel`
marker = Path.home() / ".wg_panel_root.json"
marker.write_text(json.dumps({"root": str(root.resolve())}, indent=2) + "\n", encoding="utf-8")
PY
  ok "Configuration saved (.env, panel_settings.json, runtime.json)"

  # 7. Optional WireGuard initial interface
  if [[ "$WITH_WG" == "yes" ]]; then
    setup_wireguard_interface "$WG_IFACE" "$WG_SUBNET" "$WG_PORT"
  fi

  # 8. Install wg-panel.service
  step "Installing and starting wg-panel.service"
  cat >/etc/systemd/system/wg-panel.service <<EOF
[Unit]
Description=WG Panel (app.py launcher)
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
EnvironmentFile=${INSTALL_DIR}/.env
ExecStart=${vpy} ${INSTALL_DIR}/app.py
Restart=always
RestartSec=5
TimeoutStopSec=60
User=root
Group=root
LimitNOFILE=1048576
UMask=0077
CPUAccounting=yes
MemoryAccounting=yes
TasksAccounting=yes
IOAccounting=yes

[Install]
WantedBy=multi-user.target
EOF
  chmod 644 /etc/systemd/system/wg-panel.service
  systemctl daemon-reload
  systemctl enable wg-panel.service
  systemctl restart wg-panel.service

  info "Waiting for Web Panel to bootstrap PostgreSQL schema and listen on port ${PORT}..."
  if ! "$vpy" - "$PORT" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
deadline = time.monotonic() + 60
while time.monotonic() < deadline:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=1.5):
            sys.exit(0)
    except OSError:
        time.sleep(1.0)
sys.exit(1)
PY
  then
    err "wg-panel.service did not start listening on port ${PORT} within 60 seconds."
    journalctl -u wg-panel.service -n 40 --no-pager >&2 || true
    exit 1
  fi
  ok "wg-panel.service is active and listening on port ${PORT}"

  # 9. Install 4 background worker services + watchdog
  if [[ "$INSTALL_WORKERS" == "yes" && -f "${INSTALL_DIR}/reseller_portal/install_worker.py" ]]; then
    step "Installing background worker services (reseller / provision / monitor / shop)"
    "$vpy" "${INSTALL_DIR}/reseller_portal/install_worker.py" --install --watchdog --python "$vpy"
    ok "Background worker services and watchdog timer are active"
  fi

  # 10. Install /usr/local/bin/wgpanel CLI shortcut
  cat >/usr/local/bin/wgpanel <<EOF
#!/usr/bin/env bash
set -euo pipefail
VENV_PY="${vpy}"
SCRIPT="${INSTALL_DIR}/wg.py"
if [[ -x "\$VENV_PY" ]]; then
  exec "\$VENV_PY" "\$SCRIPT" "\$@"
fi
exec python3 "\$SCRIPT" "\$@"
EOF
  chmod 755 /usr/local/bin/wgpanel
  ok "CLI shortcut installed: sudo wgpanel"

  # 11. Open UFW port if active
  open_ufw_port "$PORT" tcp

  # 12. Final summary
  local pub_ip scheme url_host panel_url api_key
  pub_ip="$(detect_public_ip)"
  if [[ "$tls_enabled" == "true" ]]; then
    scheme="https"
    url_host="$DOMAIN"
  else
    scheme="http"
    url_host="$pub_ip"
  fi
  if [[ ( "$scheme" == "http" && "$PORT" == "80" ) || ( "$scheme" == "https" && "$PORT" == "443" ) ]]; then
    panel_url="${scheme}://${url_host}"
  else
    panel_url="${scheme}://${url_host}:${PORT}"
  fi
  api_key="$(grep -E '^API_KEY=' "${INSTALL_DIR}/.env" | head -n1 | cut -d'=' -f2- || true)"

  printf "\n${C_GRN}${C_BOLD}======================================================================${C_RESET}\n"
  printf "${C_GRN}${C_BOLD}  WG_Panel installation completed successfully!${C_RESET}\n"
  printf "${C_GRN}${C_BOLD}======================================================================${C_RESET}\n"
  printf "  ${C_BOLD}Panel URL:${C_RESET}       %s\n" "$panel_url"
  printf "  ${C_BOLD}First Setup:${C_RESET}     Open the URL above to create your Admin account\n"
  printf "  ${C_BOLD}Install Path:${C_RESET}    %s\n" "$INSTALL_DIR"
  printf "  ${C_BOLD}Env File:${C_RESET}        %s/.env\n" "$INSTALL_DIR"
  printf "  ${C_BOLD}API Key:${C_RESET}         %s\n" "$api_key"
  if [[ "$WITH_WG" == "yes" ]]; then
    printf "  ${C_BOLD}WireGuard:${C_RESET}       %s (%s, UDP %s)\n" "$WG_IFACE" "$WG_SUBNET" "$WG_PORT"
  fi
  printf "\n  ${C_BOLD}Useful Commands:${C_RESET}\n"
  printf "    sudo wgpanel                         # Full management menu (TLS, AWG, Bot, Reset pass)\n"
  printf "    sudo systemctl status wg-panel       # Check web panel status\n"
  printf "    sudo journalctl -u wg-panel -f       # Follow live logs\n"
  printf "    bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh) --update\n"
  printf "${C_GRN}${C_BOLD}======================================================================${C_RESET}\n\n"
}

# ----------------------------- Node Installation ------------------------------
install_node() {
  INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin/wg_panel}"

  if has_tty; then
    if [[ -z "$DOMAIN" ]]; then
      DOMAIN="$(prompt_input "Domain for Node HTTPS (leave blank for HTTP via IP)" "")"
    fi
    if [[ -n "$DOMAIN" && -z "$EMAIL" ]]; then
      EMAIL="$(prompt_input "Email for Let's Encrypt TLS certificate" "admin@${DOMAIN}")"
    fi
    if [[ -z "$PORT" ]]; then
      local default_port="9898"
      [[ -n "$DOMAIN" ]] && default_port="8443"
      PORT="$(prompt_input "Node Agent port" "$default_port")"
    fi
    if [[ -z "$WITH_WG" && ! -f "/etc/wireguard/${WG_IFACE}.conf" ]]; then
      if prompt_confirm "Create an initial WireGuard interface (${WG_IFACE} on UDP ${WG_PORT}) now?" "yes"; then
        WITH_WG="yes"
      else
        WITH_WG="no"
      fi
    fi
  fi

  if [[ -n "$DOMAIN" && -z "$EMAIL" ]]; then
    EMAIL="admin@${DOMAIN}"
  fi
  if [[ -z "$PORT" ]]; then
    [[ -n "$DOMAIN" ]] && PORT="8443" || PORT="9898"
  fi
  valid_port "$PORT" || die "Invalid port: ${PORT}"
  valid_port "$WG_PORT" || die "Invalid WireGuard port: ${WG_PORT}"

  step "Installing Node system dependencies"
  apt_install_pkgs \
    ca-certificates curl git openssl \
    python3 python3-venv python3-pip \
    wireguard wireguard-tools iptables nftables iproute2
  ok "Node packages installed"

  sync_source_repo "$INSTALL_DIR"

  step "Creating Node Agent virtual environment & installing dependencies"
  local agent_dir="${INSTALL_DIR}/agent"
  local venv_dir="${agent_dir}/venv"
  local vpy="${venv_dir}/bin/python"
  if [[ ! -x "$vpy" ]]; then
    python3 -m venv "$venv_dir"
  fi
  "$vpy" -m pip install --upgrade --quiet pip wheel
  if ! "$vpy" -m pip install --require-hashes -r "${agent_dir}/requirements.txt"; then
    warn "Pinned hash install failed on this Python/architecture; falling back to agent/requirements.in..."
    "$vpy" -m pip install -r "${agent_dir}/requirements.in"
  fi
  ok "Node Agent dependencies installed"

  local tls_enabled="false"
  local cert_path=""
  local key_path=""
  if [[ -n "$DOMAIN" ]]; then
    if obtain_tls_cert "$DOMAIN" "$EMAIL"; then
      tls_enabled="true"
      cert_path="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
      key_path="/etc/letsencrypt/live/${DOMAIN}/privkey.pem"
    else
      DOMAIN=""
      [[ "$PORT" == "8443" ]] && PORT="9898"
    fi
  fi

  step "Configuring Node Agent environment (${agent_dir}/.env)"
  "$vpy" - "$INSTALL_DIR" "$PORT" "$tls_enabled" "$cert_path" "$key_path" <<'PY'
import base64
import json
import os
import sys
from pathlib import Path

root = Path(sys.argv[1])
port = int(sys.argv[2])
tls_enabled = sys.argv[3] == "true"
cert_path = sys.argv[4]
key_path = sys.argv[5]

agent_dir = root / "agent"
env_path = agent_dir / ".env"

existing = {}
if env_path.is_file():
    for line in env_path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        existing[k.strip()] = v.strip()

vals = dict(existing)
vals["API_KEY"] = existing.get("API_KEY") or base64.urlsafe_b64encode(os.urandom(32)).decode("ascii").rstrip("=")
vals["WIREGUARD_CONF_PATH"] = existing.get("WIREGUARD_CONF_PATH") or "/etc/wireguard"
vals["BIND"] = f"0.0.0.0:{port}"
vals["AGENT_SSL_CERT"] = cert_path if tls_enabled else ""
vals["AGENT_SSL_KEY"] = key_path if tls_enabled else ""
vals.setdefault("AGENT_SSL_CA", "")
vals.setdefault("WORKERS", "2")
vals.setdefault("THREADS", "4")
vals.setdefault("TIMEOUT", "60")
vals.setdefault("GRACEFUL_TIMEOUT", "30")
vals.setdefault("LOGLEVEL", "info")
vals.setdefault("WG_ONLINE_PROBE_FIRST", "1")
vals.setdefault("WG_ONLINE_HANDSHAKE_FALLBACK", "0")
vals.setdefault("WG_ONLINE_HANDSHAKE_WINDOW", "45")

order = [
    "API_KEY", "WIREGUARD_CONF_PATH", "BIND",
    "AGENT_SSL_CERT", "AGENT_SSL_KEY", "AGENT_SSL_CA",
    "WORKERS", "THREADS", "TIMEOUT", "GRACEFUL_TIMEOUT", "LOGLEVEL",
    "WG_ONLINE_PROBE_FIRST", "WG_ONLINE_HANDSHAKE_FALLBACK", "WG_ONLINE_HANDSHAKE_WINDOW",
]
lines = [f"{k}={vals.get(k, '')}" for k in order]
tmp = env_path.with_suffix(".env.tmp")
tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
os.chmod(tmp, 0o600)
os.replace(tmp, env_path)

marker = Path.home() / ".wg_node_root.json"
marker.write_text(json.dumps({"root": str(root.resolve())}, indent=2) + "\n", encoding="utf-8")
PY
  ok "Node environment saved"

  if [[ "$WITH_WG" == "yes" ]]; then
    setup_wireguard_interface "$WG_IFACE" "$WG_SUBNET" "$WG_PORT"
  fi

  step "Installing and starting wg-node-agent.service"
  cat >/etc/systemd/system/wg-node-agent.service <<EOF
[Unit]
Description=WG Node Agent
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${agent_dir}
EnvironmentFile=${agent_dir}/.env
ExecStart=${vpy} ${agent_dir}/node_agent.py
Restart=always
RestartSec=5
TimeoutStopSec=60
KillMode=mixed
UMask=0077
User=root
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
EOF
  chmod 644 /etc/systemd/system/wg-node-agent.service
  systemctl daemon-reload
  systemctl enable wg-node-agent.service
  systemctl restart wg-node-agent.service

  if ! "$vpy" - "$PORT" <<'PY'
import socket, sys, time
port = int(sys.argv[1])
deadline = time.monotonic() + 30
while time.monotonic() < deadline:
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=1.5):
            sys.exit(0)
    except OSError:
        time.sleep(1.0)
sys.exit(1)
PY
  then
    err "wg-node-agent.service did not start listening on port ${PORT}."
    journalctl -u wg-node-agent.service -n 40 --no-pager >&2 || true
    exit 1
  fi
  ok "wg-node-agent.service is active and listening on port ${PORT}"

  cat >/usr/local/bin/wgnode <<EOF
#!/usr/bin/env bash
# WG_PANEL_NODE_LAUNCHER
exec "${vpy}" "${agent_dir}/node.py" "\$@"
EOF
  chmod 755 /usr/local/bin/wgnode
  ok "CLI shortcut installed: sudo wgnode"

  open_ufw_port "$PORT" tcp

  local pub_ip scheme node_host node_url api_key
  pub_ip="$(detect_public_ip)"
  if [[ "$tls_enabled" == "true" ]]; then
    scheme="https"
    node_host="$DOMAIN"
  else
    scheme="http"
    node_host="$pub_ip"
  fi
  node_url="${scheme}://${node_host}:${PORT}"
  api_key="$(grep -E '^API_KEY=' "${agent_dir}/.env" | head -n1 | cut -d'=' -f2- || true)"

  printf "\n${C_GRN}${C_BOLD}======================================================================${C_RESET}\n"
  printf "${C_GRN}${C_BOLD}  WG_Panel Node Agent installed successfully!${C_RESET}\n"
  printf "${C_GRN}${C_BOLD}======================================================================${C_RESET}\n"
  printf "  ${C_BOLD}Node Base URL:${C_RESET}   %s\n" "$node_url"
  printf "  ${C_BOLD}Node API Key:${C_RESET}    %s\n" "$api_key"
  printf "  ${C_BOLD}Install Path:${C_RESET}    %s\n" "$INSTALL_DIR"
  printf "\n  Add this Node in your main Panel under ${C_BOLD}Nodes → Add Node${C_RESET}.\n"
  printf "  Management CLI:  ${C_BOLD}sudo wgnode${C_RESET}\n"
  printf "${C_GRN}${C_BOLD}======================================================================${C_RESET}\n\n"
}

# ----------------------------- Safe Update ------------------------------------
update_installation() {
  local panel_units=(wg-panel.service wg-reseller-worker.service wg-plan-shop.service wg-provision.service wg-monitor.service wg-panel-bot.service)
  local active_units=()
  local target_dir=""
  local detected_role="$ROLE"

  if [[ -z "$detected_role" ]]; then
    if systemctl cat wg-panel.service >/dev/null 2>&1; then
      detected_role="panel"
    elif systemctl cat wg-node-agent.service >/dev/null 2>&1; then
      detected_role="node"
    else
      die "No existing WG_Panel or Node Agent systemd service found. Run without --update for fresh install."
    fi
  fi

  if [[ "$detected_role" == "panel" ]]; then
    target_dir="${INSTALL_DIR:-$(systemctl show -p WorkingDirectory --value wg-panel.service 2>/dev/null || true)}"
    target_dir="${target_dir:-/usr/local/bin/WG_Panel}"
    [[ -d "$target_dir" ]] || die "Panel directory not found: ${target_dir}"

    step "Stopping active panel services before update"
    systemctl stop wg-reseller-watchdog.timer >/dev/null 2>&1 || true
    for u in "${panel_units[@]}"; do
      if systemctl is-active --quiet "$u" 2>/dev/null; then
        active_units+=("$u")
        systemctl stop "$u"
      fi
    done

    sync_source_repo "$target_dir"
    ensure_modern_pg_client

    step "Updating Python dependencies"
    local vpy="${target_dir}/venv/bin/python"
    [[ -x "$vpy" ]] || python3 -m venv "${target_dir}/venv"
    if ! "$vpy" -m pip install --require-hashes -r "${target_dir}/requirements.txt"; then
      warn "Pinned hash install failed; falling back to requirements.in..."
      "$vpy" -m pip install -r "${target_dir}/requirements.in"
    fi
    if [[ -f "${target_dir}/requirements-postgres.txt" ]]; then
      "$vpy" -m pip install -r "${target_dir}/requirements-postgres.txt"
    fi

    step "Restarting panel services"
    systemctl daemon-reload
    if [[ ${#active_units[@]} -eq 0 ]]; then
      systemctl start wg-panel.service
    else
      systemctl start wg-panel.service
      for u in "${active_units[@]}"; do
        [[ "$u" == "wg-panel.service" ]] && continue
        systemctl start "$u"
      done
    fi
    systemctl is-enabled --quiet wg-reseller-watchdog.timer 2>/dev/null && systemctl start wg-reseller-watchdog.timer || true
    ok "WG_Panel updated and restarted successfully!"
  else
    target_dir="${INSTALL_DIR:-$(dirname "$(systemctl show -p WorkingDirectory --value wg-node-agent.service 2>/dev/null || echo /usr/local/bin/wg_panel/agent)")}"
    [[ -d "$target_dir" ]] || die "Node directory not found: ${target_dir}"

    step "Stopping wg-node-agent.service"
    systemctl stop wg-node-agent.service || true

    sync_source_repo "$target_dir"

    step "Updating Node Agent dependencies"
    local vpy="${target_dir}/agent/venv/bin/python"
    [[ -x "$vpy" ]] || python3 -m venv "${target_dir}/agent/venv"
    if ! "$vpy" -m pip install --require-hashes -r "${target_dir}/agent/requirements.txt"; then
      warn "Pinned hash install failed; falling back to agent/requirements.in..."
      "$vpy" -m pip install -r "${target_dir}/agent/requirements.in"
    fi

    step "Restarting wg-node-agent.service"
    systemctl daemon-reload
    systemctl start wg-node-agent.service
    ok "Node Agent updated and restarted successfully!"
  fi
}

# ----------------------------- Uninstall --------------------------------------
uninstall_installation() {
  step "Uninstalling WG_Panel services"
  if ! prompt_confirm "Stop and remove WG_Panel / Node Agent systemd services?" "no"; then
    warn "Uninstall canceled."
    exit 0
  fi

  local units=(
    wg-reseller-watchdog.timer
    wg-reseller-watchdog.service
    wg-reseller-worker.service
    wg-plan-shop.service
    wg-provision.service
    wg-monitor.service
    wg-panel-bot.service
    wg-panel.service
    wg-node-agent.service
  )
  for u in "${units[@]}"; do
    systemctl stop "$u" >/dev/null 2>&1 || true
    systemctl disable "$u" >/dev/null 2>&1 || true
    rm -f "/etc/systemd/system/${u}"
  done
  systemctl daemon-reload
  rm -f /usr/local/bin/wgpanel /usr/local/bin/wgnode
  ok "Systemd services and CLI launchers removed."

  if [[ -d /usr/local/bin/WG_Panel ]] && prompt_confirm "Delete /usr/local/bin/WG_Panel directory (including .env & instance/)?" "no"; then
    rm -rf /usr/local/bin/WG_Panel
    ok "Removed /usr/local/bin/WG_Panel"
  fi
  if [[ -d /usr/local/bin/wg_panel ]] && prompt_confirm "Delete /usr/local/bin/wg_panel directory?" "no"; then
    rm -rf /usr/local/bin/wg_panel
    ok "Removed /usr/local/bin/wg_panel"
  fi
  warn "PostgreSQL databases and /etc/wireguard configs were NOT deleted automatically for safety."
}

# ----------------------------- Main -------------------------------------------
main() {
  parse_args "$@"
  banner
  require_root_and_os

  case "$ACTION" in
    update)
      update_installation
      exit 0
      ;;
    uninstall)
      uninstall_installation
      exit 0
      ;;
  esac

  if [[ -z "$ROLE" ]]; then
    if has_tty; then
      printf "Select installation mode:\n" >&2
      printf "  ${C_GRN}1)${C_RESET} Panel  — Full Web Panel + PostgreSQL + Background Workers (default)\n" >&2
      printf "  ${C_CYN}2)${C_RESET} Node   — Remote Node Agent only (connects to an existing Panel)\n" >&2
      local choice
      choice="$(prompt_input "Enter choice (1 or 2)" "1")"
      case "$choice" in
        2|node|Node) ROLE="node" ;;
        *)           ROLE="panel" ;;
      esac
    else
      if [[ "$NON_INTERACTIVE" == "no" ]]; then
        info "Piped stdin detected — running automated Panel installation with smart defaults."
        info "Tip: for interactive prompts, run: bash <(curl -fsSL https://raw.githubusercontent.com/farazghri-cloud/wire-p/main/install.sh)"
      fi
      ROLE="panel"
    fi
  fi

  if [[ "$ROLE" == "node" ]]; then
    install_node
  else
    install_panel
  fi
}

main "$@"
