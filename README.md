# AMIN L2TP Server

Standalone one-command L2TP/IPsec installer for **Ubuntu 24.04 LTS**.

## Configuration source

The installer profile is reconstructed from the configuration files and live service state of the user's working AMIN L2TP server. It preserves the observed:
- strongSwan IKEv1 transport-mode connection named `L2TP-PSK`;
- IKE and ESP proposal lists;
- xl2tpd pool `192.168.42.10-192.168.42.250`, local address `192.168.42.1`, service name `l2tp-server`, and `access control = no` for remote L2TP peers;
- PPP MSCHAPv2, MTU/MRU 1400, LCP echo settings, proxy ARP, and DNS servers;
- IPv4 forwarding, VPN forwarding/NAT rules, and PPP online/offline hooks.

The old server's literal public IP is intentionally replaced with `left=%defaultroute`, so the configuration adapts to the new VPS network interface/address. User accounts and the IPsec PSK are always newly created; no old credentials are copied.

This is a reconstruction of the verified running configuration, not recovery of the original installer (the original installation script was not present in the inspected paths).

## One-command install

Run as root on a **new, fresh Ubuntu 24.04 VPS only**:

```bash
apt-get update && apt-get install -y curl && bash <(curl -fsSL https://raw.githubusercontent.com/amiinnoriizade-lang/amin-l2tp-server/main/install.sh)
```

The installer:
- detects the default outbound network interface;
- installs StrongSwan, xl2tpd, PPP and persistent iptables support;
- prompts for a new VPN username, password and IPsec PSK (blank password/PSK prompts generate random values);
- writes the L2TP/IPsec, PPP, forwarding, NAT and online-account hook configuration;
- configures xl2tpd with `access control = no`, preventing the `Denied connection to unauthorized peer` rejection seen with remote/NATed clients. This does **not** disable PPP username/password authentication: `require authentication = yes` and `require-mschap-v2` remain enabled;
- installs the `l2tp` user-management command;
- persists the IPv4 firewall/NAT rules without changing default INPUT/FORWARD policies.

## Client settings

Use the values printed at the end of installation:

- Server: public IPv4 address of the new VPS
- VPN type: L2TP/IPsec PSK
- Username: newly created account
- Password: newly created account password
- Pre-shared key: newly generated or supplied IPsec PSK

The VPS provider firewall/security group must allow inbound UDP 500, UDP 4500, UDP 1701 and IP protocol ESP (50). The host firewall must also permit these packets. The installer deliberately does not change default firewall policies; if the VPS has UFW or another restrictive firewall enabled, configure its rules separately before testing.

## User management

```bash
l2tp add USERNAME
l2tp add USERNAME PASSWORD
l2tp disable USERNAME
l2tp enable USERNAME
l2tp delete USERNAME
l2tp users
l2tp online
l2tp status
l2tp help
```

Passwords must not contain whitespace. Deleting or disabling credentials prevents future authentication; an already-established PPP session may remain until it disconnects.

Online username reporting is written by PPP ip-up/ip-down hooks. Sessions that existed before installation of the hooks may not appear until they reconnect. If PPP does not provide the authenticated peer name in its environment, the entry is shown as `UNKNOWN`.

## Important security notes

- Treat the installation output as secret. It contains the IPsec PSK and VPN password.
- Short or numeric-only PSKs are accepted for convenience but are substantially weaker and easier to guess. Prefer pressing Enter to generate a strong random PSK, or use a long, unique PSK.
- Credentials are stored locally in `/etc/ipsec.secrets` and `/etc/ppp/chap-secrets`; they are not committed to this repository.
- This project currently targets Ubuntu 24.04 only. The peer-access-control setting was verified against a live MikroTik-to-VPS connection, but a complete fresh-VPS installation test is still required before production use.

## Uninstall

There is no automatic destructive uninstaller. Remove services and configuration manually only after confirming that no other service depends on StrongSwan, xl2tpd, PPP, or the firewall rules.

## License

MIT
