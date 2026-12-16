# petclinic / app

Aggregated Spring Petclinic REST API + Angular UI on one VM.

- REST: `springcommunity/spring-petclinic-rest` → Postgres via
  `postgres.petclinic.svc.cluster.local`.
- UI: build from
  [spring-petclinic-angular](https://github.com/spring-petclinic/spring-petclinic-angular)
  and push as `quay.io/raffaelespazzoli/spring-petclinic-angular:latest` (no
  official published image). Point the UI at the REST API URL for this VM's
  Service DNS.
