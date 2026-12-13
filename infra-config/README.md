# Organization / platform guest settings (per fleet)

Each subdirectory is one Fleet's platform config. The Fleet mounts:

| Git path | Guest path |
|----------|------------|
| `…/spire` | `/etc/spire` |
| `…/spiffe-helper` | `/etc/spiffe-helper` |
| `…/vault-agent` | `/etc/vault-agent` |
| `…/tmpfiles.d` | `/etc/tmpfiles.d` |

Platform Quadlets (spire-agent, spiffe-helper, vault-agent, fetchit) are FlightCTL
`applications` on the Fleet. Owner workloads are **not** here — see `owners/*/…/quadlet/`
and FetchIt.
