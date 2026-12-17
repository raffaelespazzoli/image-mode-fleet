# superheroes / characters

Heroes + villains Postgres databases and REST APIs (co-located with their DBs).

Same-VM DB URLs use sibling container names on `app.network` (`heroes-db:5432`,
`villains-db:5432`). Cross-VM callers use
`characters.superheroes.svc.cluster.local` ports 8083 (heroes) / 8084 (villains).
