# FRR Talos system extension.
FROM quay.io/frrouting/frr:10.7.1@sha256:e995beaa50fdc9edb35eadcfefa29b7f062cc06f2b812613789b68fa541554d2 AS frr
# nftables: host-link filter for VM-VTEP attachments
RUN apk add --no-cache nftables
FROM scratch
COPY manifest.yaml /manifest.yaml
COPY rootfs/ /rootfs/
COPY --from=frr / /rootfs/usr/local/lib/containers/frr/
COPY files/frr-start files/frr-zebra-wrap files/vxlan-watchdog /rootfs/usr/local/lib/containers/frr/usr/local/sbin/
