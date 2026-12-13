# Infrastructure guest settings (per fleet)

Layout: `infra-config/<fleet-name>/<configuration-fragment>/`

Kept **outside** `fleets/` so ResourceSync (`path: /fleets`, `type: fleet`) only
parses Fleet CRDs. Fragments are delivered by Fleet `gitRef`s.

| Fragment | Guest path |
|----------|------------|
| `spire` | `/etc/spire` |
| `spiffe-helper` | `/etc/spiffe-helper` |
| `vault-agent` | `/etc/vault-agent` |
| `tmpfiles.d` | `/etc/tmpfiles.d` |
| `otelcol` | `/etc/otelcol/config.d/00-infra` |

Platform Quadlets (spire-agent, spiffe-helper, vault-agent, node-exporter, otelcol,
fetchit) are FlightCTL `applications` on the Fleet. Owner workloads and owner OTel
fragments live under `owners/<owner>/<app>/`.
