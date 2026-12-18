# Infrastructure guest settings (per fleet)

Layout: `infra-config/<fleet-name>/etc/<…>` — paths under `etc/` are written to the
guest as `/etc/…`. Kept **outside** `fleets/` so ResourceSync only parses Fleet CRDs.

Do **not** rely on `gitRef.mountPath` with this RHEM/FlightCTL version: it is dropped
when the Fleet template is rendered onto Devices, so files would land on read-only `/`.

| Fragment | Guest path |
|----------|------------|
| `etc/spire` | `/etc/spire` |
| `etc/spiffe-helper` | `/etc/spiffe-helper` |
| `etc/vault-agent/ca.crt` | `/etc/vault-agent/ca.crt` |
| (Fleet inline) | `/etc/vault-agent/conf.d/00-auth.hcl` |
| `owners/…/vault-agent/etc/…` | `/etc/vault-agent/conf.d/50-owner.hcl` (see [vault-agent.README.md](vault-agent.README.md)) |
| `etc/otelcol/config.d/00-infra.yaml` | `/etc/otelcol/config.d/00-infra.yaml` |
| `etc/imf/data-disks.sh`, `etc/systemd/system/imf-data-disks*.service`, `etc/udev/rules.d/90-imf-data-disks.rules` | Infra secondary data-disk formatting, mounting, and hot-plug/unplug handling (boot + udev) |
| `etc/imf/spiffe-derived.sh`, `etc/systemd/system/imf-spiffe-derived.{service,path}` | Builds derived TLS artifacts (`svid-bundle.p12`, `svid-1050.key.pem`) in place inside `/run/secrets/spiffe` and signals `SIGHUP` to Postgres on SVID rotation |
| `etc/NetworkManager/dispatcher.d/10-cluster-local-dns` | Routes `*.cluster.local` DNS queries to the DHCP-provided cluster DNS via `resolvectl` |
| `etc/flightctl/hooks.d/afterupdating/` | Post-update hooks (`tmpfiles`, `imf-data-disks`, `imf-spiffe-derived`, `cluster-local-dns`) |

Virtiofs TLS mounts (std-vm cloud-init): `/var/lib/secret/flightctl`, `/var/lib/secret/spire`
(baked empty in the OS image). FlightCTL agent identity stays at `/var/lib/flightctl/certs`
(writable). App `/run` dirs come from Quadlet `RuntimeDirectory=`.

Owner OTel: `owners/<owner>/<app>/otel/etc/otelcol/config.d/50-owner.yaml`.
