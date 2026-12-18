# talos-frr-extension

A [Talos Linux](https://www.talos.dev) system extension that runs
[FRRouting](https://frrouting.org) (watchfrr, zebra, bgpd, bfdd, staticd) as an
extension service. One service, `frr`, owns FRR's whole lifecycle: crashes,
hangs, restarts, the routes FRR leaves in the kernel, and an optional VXLAN
watchdog for EVPN L3VNI hosts.

The FRR userland is copied unchanged from the upstream
`quay.io/frrouting/frr` image (pinned by digest in the `Containerfile`).

## Images

| Image | Contents |
|---|---|
| `ghcr.io/sonix-network/talos-frr-extension:<frr-version>` | The system extension. Built by CI from this repository. |
| `ghcr.io/sonix-network/talos-installer-frr:<talos>-frr<frr>-testsb` | **TEST ONLY.** A Talos Secure Boot installer with this extension and `siderolabs/lldpd`, signed with a throwaway *test* key. It boots only on machines that enrolled that test key. Do not use it anywhere else. |

## Service `frr`

Configure it with an `ExtensionServiceConfig` named `frr` that mounts:

- `/etc/frr/frr.conf`
- `/etc/frr/daemons` (may set `WAIT_VXLAN_MASTER`, `WAIT_VXLAN_TIMEOUT`, `FRR_STRICT_CONFIG=1`)
- `/etc/frr/vtysh.conf`
- optionally `/etc/frr/nftables.conf` (a ruleset that manages its own table only)
- optionally `/etc/frr/vxlan-watchdog.conf` (see below)

All mount sources live under `/run`: the `network` dependency can be ready
before `/var` is mounted.

### Lifecycle

| Layer | Does |
|---|---|
| Talos (`restart: always`) | Restarts the service whenever `frr-start` exits. |
| `frr-start` (PID 1) | Checks the config, runs `watchfrr` as a child, checks health every 5 s, exits (so Talos restarts everything) if `watchfrr` dies or stops answering. On SIGTERM it stops the daemons. |
| `watchfrr` | Restarts a dead or hung daemon; a zebra failure restarts all daemons. |

Routes across failures, with the recommended settings
(`zebra_options="... -K120 -r"` and `bgp graceful-restart` in `frr.conf`).
zebra's `-K` takes an optional argument, so plain zebra reads `-K 120` (with a
space) as the 500 s default; `frr-start` accepts either form and always passes
the attached form:

| Event | Kernel routes |
|---|---|
| bgpd crash | Kept by zebra (BGP graceful restart); refreshed when bgpd is back. |
| zebra crash, or the whole service restarts | Kept in the kernel (`-r`); the next zebra adopts them and removes what was not re-learnt within its `-K` time. |
| Crash loop | `frr-start` treats `-K` as a budget for the whole outage: zebra starts with `-K max(0, K − time since FRR was last healthy)`, so stale routes go away at most K seconds after FRR was last healthy. If the budget is spent while zebra is down (watchfrr backing off), `frr-start` exits and the restarted zebra sweeps at once. |
| Service never starts again (broken image, mount failure) | Nothing in the extension runs: old routes stay until reboot. Boot-test every image. |

"Healthy" means zebra and bgpd answer and bgpd has at least one Established
session (or no neighbours). State lives in `/run/frr/lifecycle` on the host:
kept across service restarts, gone after a reboot.

Keep K below the peers' graceful-restart restart-time, and keep
`bgp graceful-restart select-defer-time` well below K. Route reflectors that are
reachable only through routes this node learns from BGP cannot send End-of-RIB
until those routes are installed, so without a short deferral time a restart
waits for the whole deferral timer (120 s by default).

Two FRR behaviours make this worse:

- When the EVPN address family lives in a non-default VRF, bgpd defers IPv4/IPv6
  unicast selection in that VRF until EVPN graceful restart has completed there.
  If the EVPN route reflectors are reached through that same VRF, the wait is
  circular. Configure `neighbor <RR> graceful-restart-disable` towards those
  route reflectors in that instance.
- A configured direct peer that never comes up holds selection for the whole
  deferral timer, which `select-defer-time` bounds (30 s works well).

### Host settings FRR needs from the machine config

- No other BGP speaker on the host (Talos `BGPInstanceConfig`): it holds TCP 179 and the BFD ports.
- `net.ipv6.conf.<link>.accept_ra_defrtr: "0"` (and `default`) on the BGP unnumbered links.
  Unnumbered peers send router advertisements; with `accept_ra=2` the kernel installs RA
  default routes, which zebra treats as kernel routes that outrank BGP, and IPv6 sticks to one
  default router, possibly the wrong link.
- Any Talos-owned route for a prefix that BGP also carries (e.g. a static fallback default)
  likewise outranks the BGP route in zebra.
- An unnumbered BGP session over a Talos veth needs a link-local address on the veth (Talos
  creates veths without one).

### VXLAN watchdog (optional)

Detects a stalled VXLAN transmit path on an L3VNI and repairs it (device
bounce, then an EVPN session reset if zebra's and the kernel's FDB disagree).
It runs as a child of `frr-start` when `/etc/frr/vxlan-watchdog.conf` exists
and sets `TARGETS` (shell variables: `VXLAN_DEV`, `VRF`, `TARGETS`,
`INTERVAL`, `FAILS`, `HOLDDOWN`).

## Building locally

```sh
podman build -t talos-frr-extension -f Containerfile .
```

## License

The scripts and manifests in this repository are MIT licensed (see
`LICENSE`). FRRouting is GPL-2.0-or-later; see the upstream project.
