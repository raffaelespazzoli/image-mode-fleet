# petclinic / postgres

PostgreSQL for Spring Petclinic REST. Data lives on the infra-provisioned disk at
`/var/mnt/pgdata` (see `vms/petclinic/postgres` `dataDisks`).

- `quadlet/`: FetchIt (rootless) deploys every `*.container` / supporting file.
- `otel/`, `vault-agent/`: optional owner fragments (Fleet gitRef).
