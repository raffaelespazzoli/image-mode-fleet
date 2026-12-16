# superheroes / characters

Heroes + villains Postgres databases and REST APIs (co-located with their DBs).

Same-VM DB URLs use `127.0.0.1`. Cross-VM callers use
`characters.superheroes.svc.cluster.local` ports 8083 (heroes) / 8084 (villains).
