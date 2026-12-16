# vault-admin

`JWTOIDCAuthEngineRole` CRs must live in **`vault-admin`** (vault-config-operator
authenticates with `vault-admin/default`).

They are **not** deployed from this directory anymore. Each VM overlay under
`vms/<owner>/<app>/` invokes `.chart/vault-jwt-role` with `namespace: vault-admin`
alongside `std-vm`. Example: [`vms/team-payments/payments-api/kustomization.yaml`](../vms/team-payments/payments-api/kustomization.yaml).

The `fleet-vms` ApplicationSet syncs those manifests; AppProject allows
`namespace: '*'`, so the JWT role stays in `vault-admin` while the VM stays in
`team-*`.

Vault login role name = VM `name` / device label `alias`. Fleet inline
`vault-agent-auth` writes `/etc/vault-agent/conf.d/00-auth.hcl` with that role.
Owner secret templates live under `owners/<owner>/<app>/vault-agent/`.
