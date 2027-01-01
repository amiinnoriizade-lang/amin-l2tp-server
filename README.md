# AMIN L2TP Server

One-command, standalone L2TP/IPsec server installer for **Ubuntu 24.04 LTS**.

Each installation creates its own IPsec PSK and first VPN user. No credentials or configuration are copied from any other server.

## One-command install

Run as root on a fresh Ubuntu 24.04 VPS:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/amiinnoriizade-lang/amin-l2tp-server/main/install.sh)
```

The installer:
- Detects the default outbound network interface.
- Installs StrongSwan, xl2tpd and PPP.
- Prompts for the first VPN username and password.
- Prompts for an IPsec PSK; empty answers generate a strong random key. Custom PSKs may be 1–128 characters (letters, numbers, and the documented punctuation set).
- Configures L2TP/IPsec, PPP, IPv4 forwarding, NAT and persistent iptables rules.
- Adds allow rules for the current SSH port and L2TP/IPsec traffic without changing the existing default firewall policy.
- Installs the `l2tp` user-management command.

## Client settings

Use the values printed at the end of installation:

- Server: public IPv4 address of the VPS
- VPN type: L2TP/IPsec PSK
- Username: first account created during installation
- Password: first account password
- Pre-shared key: generated or supplied IPsec PSK

The VPS provider firewall/security group must also allow inbound UDP 500, UDP 4500, UDP 1701 and IP protocol ESP (50). Some providers require enabling IPsec/NAT-T support.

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

Online username reporting is written by PPP ip-up/ip-down hooks. Sessions that existed before the hooks were installed may not appear until they reconnect. If PPP does not provide the authenticated peer name in its environment, the entry is shown as `UNKNOWN`.

## Important security notes

- Treat the installation output as secret. It contains the IPsec PSK and VPN password.
- Short or numeric-only PSKs are accepted for convenience but are substantially weaker and easier to guess. Prefer pressing Enter to generate a strong random PSK, or use a long, unique PSK.
- Credentials are stored locally in `/etc/ipsec.secrets` and `/etc/ppp/chap-secrets`; they are not committed to this repository.
- The installer does not set INPUT/FORWARD default policies to DROP, so it does not unexpectedly lock out remote access. Review and harden your host firewall and provider firewall separately.
- This project currently targets Ubuntu 24.04 only. Test on a new VPS before production use.

## Uninstall

There is no automatic destructive uninstaller in the first release. Remove services and configuration manually only after confirming that no other service depends on StrongSwan, xl2tpd, PPP, or the firewall rules.

## License

MIT
