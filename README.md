# talos-frr-extension

A [Talos Linux](https://www.talos.dev) system extension that runs
[FRRouting](https://frrouting.org) (watchfrr, zebra, bgpd, bfdd, staticd) as an
extension service, together with a small `vxlan-watchdog` service for EVPN
L3VNI hosts.

The FRR userland is copied unchanged from the upstream
`quay.io/frrouting/frr` image (pinned by digest in the `Containerfile`).

## Images

| Image | Contents |
|---|---|
| `ghcr.io/sonix-network/talos-frr-extension:<frr-version>` | The system extension. Built by CI from this repository. |
| `ghcr.io/sonix-network/talos-installer-frr:<talos>-frr<frr>-testsb` | **TEST ONLY.** A Talos Secure Boot installer with this extension and `siderolabs/lldpd`, signed with a throwaway *test* key. It boots only on machines that enrolled that test key. Do not use it anywhere else. |

## Services

### `frr`

Entrypoint `frr-start`, which checks the config, optionally loads an
nftables ruleset, waits for the VXLAN devices listed in `WAIT_VXLAN_MASTER`
to be enslaved, and runs `watchfrr`.

Configure it with an `ExtensionServiceConfig` named `frr` that mounts:

- `/etc/frr/frr.conf`
- `/etc/frr/daemons` (may set `WAIT_VXLAN_MASTER`, `WAIT_VXLAN_TIMEOUT`, `FRR_STRICT_CONFIG=1`)
- `/etc/frr/vtysh.conf`
- optionally `/etc/frr/nftables.conf` (a ruleset that manages its own table only)

All mount sources live under `/run`: the `network` dependency can be ready
before `/var` is mounted.

Host settings FRR needs from the machine config:

- No other BGP speaker on the host (Talos `BGPInstanceConfig`): it holds TCP 179 and the BFD ports.
- `net.ipv6.conf.<link>.accept_ra_defrtr: "0"` (and `default`) on the BGP unnumbered links.
  Unnumbered peers send router advertisements; with `accept_ra=2` the kernel installs RA
  default routes, which zebra treats as kernel routes that outrank BGP, and IPv6 sticks to one
  default router, possibly the wrong link.
- Any Talos-owned route for a prefix that BGP also carries (e.g. a static fallback default)
  likewise outranks the BGP route in zebra.

### `vxlan-watchdog`

Detects a stalled VXLAN transmit path on an L3VNI and repairs it (device
bounce, then an EVPN session reset if zebra's and the kernel's FDB disagree).
Optionally, with `FLUSH_AFTER` > 0, it removes FRR's routes from the kernel
when FRR has had no Established BGP session for that many seconds, so a dead
FRR does not leave stale routes behind. Off by default.

Configure it with an `ExtensionServiceConfig` named `vxlan-watchdog` that
mounts `/config/vxlan-watchdog.conf` (shell variables: `VXLAN_DEV`, `VRF`,
`TARGETS`, `INTERVAL`, `FAILS`, `HOLDDOWN`, `FLUSH_AFTER`).

Every extension service waits for its config: a node that carries the
extension needs an `ExtensionServiceConfig` for **both** services, or the
machine stays in the "booting" stage.

## Building locally

```sh
podman build -t talos-frr-extension -f Containerfile .
```

## License

The scripts and manifests in this repository are MIT licensed (see
`LICENSE`). FRRouting is GPL-2.0-or-later; see the upstream project.
