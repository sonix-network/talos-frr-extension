# FRR Talos system extension.
FROM quay.io/frrouting/frr:10.7.1@sha256:e995beaa50fdc9edb35eadcfefa29b7f062cc06f2b812613789b68fa541554d2 AS frr
# nftables: host-link filter for VM-VTEP attachments
RUN apk add --no-cache nftables
# Mount points of the vxlan-watchdog container (its binaries are bind-mounted from the frr
# rootfs). Git does not keep empty directories, so create them here.
RUN mkdir -p /wd/bin /wd/sbin /wd/lib /wd/usr /wd/etc /wd/config /wd/tmp /wd/var/run
FROM scratch
COPY manifest.yaml /manifest.yaml
COPY rootfs/ /rootfs/
COPY --from=frr /wd/ /rootfs/usr/local/lib/containers/vxlan-watchdog/
COPY --from=frr / /rootfs/usr/local/lib/containers/frr/
COPY files/frr-start files/vxlan-watchdog /rootfs/usr/local/lib/containers/frr/usr/local/sbin/
