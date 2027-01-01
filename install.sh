#!/usr/bin/env bash
set -Eeuo pipefail

REPO_VERSION="1.1.1"
REPO_RAW="https://raw.githubusercontent.com/amiinnoriizade-lang/amin-l2tp-server/main"
WAN_IFACE=""
VPN_NETWORK="192.168.42.0/24"
VPN_POOL_START="192.168.42.10"
VPN_POOL_END="192.168.42.250"
PPP_DNS1="1.1.1.1"
PPP_DNS2="8.8.8.8"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo bash install.sh" >&2
  exit 1
fi
if [[ ! -r /etc/os-release ]]; then echo "Cannot identify operating system." >&2; exit 1; fi
. /etc/os-release
if [[ "${ID:-}" != ubuntu || "${VERSION_ID:-}" != "24.04" ]]; then
  echo "This release currently supports Ubuntu 24.04 only (detected: ${PRETTY_NAME:-unknown})." >&2
  exit 1
fi

WAN_IFACE="$(ip -4 route show default | awk 'NR==1 {print $5}')"
if [[ -z "$WAN_IFACE" ]]; then read -r -p "Internet interface (e.g. ens18): " WAN_IFACE; fi
if ! ip link show "$WAN_IFACE" >/dev/null 2>&1; then echo "Interface not found: $WAN_IFACE" >&2; exit 1; fi

echo "=== AMIN L2TP Server installer $REPO_VERSION ==="
echo "WAN interface: $WAN_IFACE"
echo "Configuration profile: based on the verified AMIN L2TP server setup"
read -r -p "First VPN username [vpnuser]: " VPN_USER
VPN_USER="${VPN_USER:-vpnuser}"
if [[ ! "$VPN_USER" =~ ^[a-zA-Z0-9_.-]{2,32}$ ]]; then echo "Invalid username." >&2; exit 1; fi
read -r -s -p "Password for $VPN_USER (leave empty to generate): " VPN_PASS
echo
if [[ -z "$VPN_PASS" ]]; then VPN_PASS="$(od -An -N24 -tx1 /dev/urandom | tr -d '[:space:]')"; fi
if [[ "$VPN_PASS" =~ [[:space:]] ]]; then echo "Password cannot contain whitespace." >&2; exit 1; fi
read -r -s -p "IPsec PSK (leave empty to generate a strong random key): " VPN_PSK
echo
if [[ -z "$VPN_PSK" ]]; then VPN_PSK="$(od -An -N32 -tx1 /dev/urandom | tr -d '[:space:]')"; fi
if [[ ! "$VPN_PSK" =~ ^[A-Za-z0-9._!@#%+=:-]{1,128}$ ]]; then echo "PSK must be 1-128 characters using letters, numbers, or . _ ! @ # % + = : -" >&2; exit 1; fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y strongswan strongswan-starter xl2tpd ppp iptables iptables-persistent openssl curl

install -d -m 700 /etc/ppp /etc/xl2tpd /run/l2tp-online
install -d -m 755 /etc/ppp/ip-up.d /etc/ppp/ip-down.d

# Match the working server's IKEv1/L2TP transport-mode proposal set.
# %defaultroute replaces the old server's literal public IP so this works on a new VPS.
cat > /etc/ipsec.conf <<'IPSEC'
config setup
    uniqueids=no

conn L2TP-PSK
    type=transport
    keyexchange=ikev1
    authby=psk

    left=%defaultroute
    leftprotoport=17/1701

    right=%any
    rightprotoport=17/%any

    ike=aes128-sha1-modp2048,aes128-sha1-modp1024
    esp=aes256-sha1-modp1024,aes192-sha1-modp1024,aes128-sha1-modp1024,aes256-sha1,aes192-sha1,aes128-sha1

    auto=add
IPSEC

cat > /etc/ipsec.secrets <<IPSECRETS
%any %any : PSK "$VPN_PSK"
IPSECRETS
chmod 600 /etc/ipsec.secrets

cat > /etc/xl2tpd/xl2tpd.conf <<'XL2TP'
[global]
port = 1701
# Permit remote L2TP peers; PPP/MS-CHAPv2 authentication remains required.
access control = no

[lns default]
ip range = 192.168.42.10-192.168.42.250
local ip = 192.168.42.1
require authentication = yes
require chap = yes
refuse pap = no
name = l2tp-server
pppoptfile = /etc/ppp/options.xl2tpd
length bit = yes
XL2TP

cat > /etc/ppp/options.xl2tpd <<PPP
name l2tp-server
require-mschap-v2
refuse-eap
mtu 1400
mru 1400
lcp-echo-interval 30
lcp-echo-failure 4
auth
lock
noccp
proxyarp
ms-dns $PPP_DNS1
ms-dns $PPP_DNS2
PPP
chmod 600 /etc/ppp/options.xl2tpd

touch /etc/ppp/chap-secrets
chmod 600 /etc/ppp/chap-secrets
if grep -qE "^$VPN_USER[[:space:]]" /etc/ppp/chap-secrets; then echo "User already exists; refusing to overwrite." >&2; exit 1; fi
printf '%s\t%s\t%s\t*\n' "$VPN_USER" "l2tp-server" "$VPN_PASS" >> /etc/ppp/chap-secrets

# Same persistent IPv4 forwarding setting as the working server.
cat > /etc/sysctl.d/99-l2tp.conf <<'SYSCTL'
net.ipv4.ip_forward=1
SYSCTL
sysctl --system >/dev/null

# Same VPN forwarding and NAT rules as the working server. Do not change
# default INPUT/FORWARD policies, so existing host firewall policy is preserved.
iptables -C FORWARD -s "$VPN_NETWORK" -o "$WAN_IFACE" -j ACCEPT 2>/dev/null ||
  iptables -I FORWARD 1 -s "$VPN_NETWORK" -o "$WAN_IFACE" -j ACCEPT
iptables -C FORWARD -d "$VPN_NETWORK" -i "$WAN_IFACE" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null ||
  iptables -I FORWARD 1 -d "$VPN_NETWORK" -i "$WAN_IFACE" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
iptables -t nat -C POSTROUTING -s "$VPN_NETWORK" -o "$WAN_IFACE" -j MASQUERADE 2>/dev/null ||
  iptables -t nat -A POSTROUTING -s "$VPN_NETWORK" -o "$WAN_IFACE" -j MASQUERADE

install -d -m 755 /etc/tmpfiles.d
cat > /etc/tmpfiles.d/l2tp-online.conf <<'TMPFILES'
d /run/l2tp-online 0700 root root -
TMPFILES
systemd-tmpfiles --create /etc/tmpfiles.d/l2tp-online.conf

# Preserve both online-account hooks found on the working server.
cat > /etc/ppp/ip-up.d/99-l2tp-online <<'IPUP'
#!/bin/sh
[ -n "$PPP_IFACE" ] || exit 0
install -d -m 700 /run/l2tp-online
[ -n "$PEERNAME" ] || PEERNAME="UNKNOWN"
echo "$PEERNAME ${PPP_REMOTE:-unknown} $PPP_IFACE" > "/run/l2tp-online/$PPP_IFACE"
IPUP
cat > /etc/ppp/ip-up.d/zz-l2tp-user-status <<'IPUP2'
#!/bin/sh
[ -n "$PPP_IFACE" ] || exit 0
install -d -m 700 /run/l2tp-online
umask 077
USER_NAME="${PEERNAME:-UNKNOWN}"
REMOTE="${PPP_REMOTE:-unknown}"
printf '%s\t%s\t%s\t%s\n' "$USER_NAME" "$REMOTE" "$PPP_IFACE" "$(date '+%F %T')" > "/run/l2tp-online/$PPP_IFACE"
IPUP2
cat > /etc/ppp/ip-down.d/99-l2tp-online <<'IPDOWN'
#!/bin/sh
[ -n "$PPP_IFACE" ] || exit 0
rm -f "/run/l2tp-online/$PPP_IFACE"
IPDOWN
cat > /etc/ppp/ip-down.d/zz-l2tp-user-status <<'IPDOWN2'
#!/bin/sh
[ -n "$PPP_IFACE" ] || exit 0
rm -f "/run/l2tp-online/$PPP_IFACE"
IPDOWN2
chmod 755 /etc/ppp/ip-up.d/99-l2tp-online /etc/ppp/ip-up.d/zz-l2tp-user-status \
  /etc/ppp/ip-down.d/99-l2tp-online /etc/ppp/ip-down.d/zz-l2tp-user-status

curl -fsSL "$REPO_RAW/l2tp-manager.sh" -o /usr/local/sbin/l2tp
chmod 755 /usr/local/sbin/l2tp
cat > /etc/amin-l2tp.conf <<CONF
WAN_IFACE="$WAN_IFACE"
VPN_NETWORK="$VPN_NETWORK"
CONF
chmod 600 /etc/amin-l2tp.conf

# Persist exactly the configured IPv4 forwarding/NAT rules.
netfilter-persistent save

systemctl enable strongswan-starter xl2tpd netfilter-persistent
systemctl restart strongswan-starter
systemctl enable --now xl2tpd

PUBLIC_IP="$(curl -4fsS --max-time 8 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')"
echo
echo "=================================================="
echo " AMIN L2TP SERVER INSTALLED"
echo "=================================================="
echo "Public IP : $PUBLIC_IP"
echo "Username  : $VPN_USER"
echo "Password  : $VPN_PASS"
echo "IPsec PSK : $VPN_PSK"
echo "VPN range : $VPN_POOL_START - $VPN_POOL_END"
echo "WAN       : $WAN_IFACE"
echo
echo "Manage users: l2tp help"
echo "Check status: l2tp status"
echo "IMPORTANT: Save these credentials securely. They are not stored in GitHub."
