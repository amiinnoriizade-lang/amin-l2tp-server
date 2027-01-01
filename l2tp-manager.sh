#!/usr/bin/env bash
set -Eeuo pipefail
CONFIG=/etc/amin-l2tp.conf
SECRETS=/etc/ppp/chap-secrets
ONLINE_DIR=/run/l2tp-online

if [[ $EUID -ne 0 ]]; then echo "Run as root." >&2; exit 1; fi
if [[ -r "$CONFIG" ]]; then . "$CONFIG"; fi

usage() {
  cat <<'HELP'
AMIN L2TP user manager
  l2tp add USER [PASSWORD]   Add a VPN user (prompts securely if password omitted)
  l2tp delete USER           Delete credentials for a user
  l2tp disable USER          Disable new logins for a user
  l2tp enable USER           Re-enable a disabled user
  l2tp users                 List enabled and disabled users
  l2tp online                List sessions reported by PPP hooks
  l2tp status                Show service, forwarding and NAT status
  l2tp help                  Show this help
HELP
}
valid_user() { [[ "${1:-}" =~ ^[a-zA-Z0-9_.-]{2,32}$ ]]; }
ensure_files() { [[ -f "$SECRETS" ]] || { echo "Missing $SECRETS; is L2TP installed?" >&2; exit 1; }; }

case "${1:-help}" in
  add)
    ensure_files
    USERNAME="${2:-}"
    if ! valid_user "$USERNAME"; then echo "Usage: l2tp add USER [PASSWORD]" >&2; exit 1; fi
    if grep -qE "^#?DISABLED[[:space:]]+$USERNAME[[:space:]]|^$USERNAME[[:space:]]" "$SECRETS"; then
      echo "User already exists (enabled or disabled)." >&2; exit 1
    fi
    PASSWORD="${3:-}"
    if [[ -z "$PASSWORD" ]]; then read -r -s -p "Password for $USERNAME: " PASSWORD; echo; fi
    if [[ -z "$PASSWORD" || "$PASSWORD" =~ [[:space:]] ]]; then echo "Password must be non-empty and contain no whitespace." >&2; exit 1; fi
    printf '%s\t%s\t%s\t*\n' "$USERNAME" "l2tp-server" "$PASSWORD" >> "$SECRETS"
    chmod 600 "$SECRETS"
    echo "Added user: $USERNAME"
    ;;
  delete)
    ensure_files
    USERNAME="${2:-}"
    if ! valid_user "$USERNAME"; then echo "Usage: l2tp delete USER" >&2; exit 1; fi
    cp -a "$SECRETS" "$SECRETS.bak.$(date +%Y%m%d%H%M%S)"
    sed -i -E "/^#?DISABLED[[:space:]]+$USERNAME[[:space:]]|^$USERNAME[[:space:]]/d" "$SECRETS"
    echo "Deleted credentials for: $USERNAME (an already connected session may remain until disconnected)."
    ;;
  disable)
    ensure_files
    USERNAME="${2:-}"
    if ! valid_user "$USERNAME"; then echo "Usage: l2tp disable USER" >&2; exit 1; fi
    if grep -qE "^$USERNAME[[:space:]]" "$SECRETS"; then
      sed -i -E "s/^($USERNAME[[:space:]])/#DISABLED \1/" "$SECRETS"
      echo "Disabled new logins for: $USERNAME"
    else
      echo "Enabled account not found: $USERNAME" >&2; exit 1
    fi
    ;;
  enable)
    ensure_files
    USERNAME="${2:-}"
    if ! valid_user "$USERNAME"; then echo "Usage: l2tp enable USER" >&2; exit 1; fi
    if grep -qE "^#DISABLED[[:space:]]+$USERNAME[[:space:]]" "$SECRETS"; then
      sed -i -E "s/^#DISABLED[[:space:]]+($USERNAME[[:space:]])/\1/" "$SECRETS"
      echo "Enabled: $USERNAME"
    else
      echo "Disabled account not found: $USERNAME" >&2; exit 1
    fi
    ;;
  users)
    ensure_files
    printf '%-24s %s\n' USER STATUS
    awk 'NF>=3 && $1 !~ /^#/ {printf "%-24s ENABLED\n",$1} /^#DISABLED[[:space:]]/ {u=$2; printf "%-24s DISABLED\n",u}' "$SECRETS"
    ;;
  online)
    if [[ ! -d "$ONLINE_DIR" ]] || ! compgen -G "$ONLINE_DIR/*" >/dev/null; then
      echo "No PPP sessions recorded yet. Existing sessions started before installation of the PPP hooks may not appear until they reconnect."
      exit 0
    fi
    printf '%-24s %-18s %s\n' USER REMOTE_IP INTERFACE
    for f in "$ONLINE_DIR"/*; do
      [[ -f "$f" ]] || continue
      read -r user remote iface < "$f" || true
      [[ -n "${iface:-}" ]] || continue
      if ip link show "$iface" >/dev/null 2>&1; then
        printf '%-24s %-18s %s\n' "$user" "$remote" "$iface"
      else
        rm -f "$f"
      fi
    done
    ;;
  status)
    echo "=== Services ==="
    systemctl is-active strongswan-starter xl2tpd netfilter-persistent || true
    echo "=== IPv4 forwarding ==="
    sysctl -n net.ipv4.ip_forward
    echo "=== NAT ==="
    iptables -t nat -C POSTROUTING -s "${VPN_NETWORK:-192.168.42.0/24}" -o "${WAN_IFACE:-ens18}" -j MASQUERADE 2>/dev/null && echo "MASQUERADE OK" || echo "MASQUERADE MISSING"
    echo "=== Online sessions ==="
    "$0" online
    ;;
  help|-h|--help) usage ;;
  *) usage; exit 2 ;;
esac
