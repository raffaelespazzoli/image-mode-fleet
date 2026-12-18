# superheroes / messaging

Redpanda (Kafka-compatible broker) + Apicurio Registry (event fabric). Broker
data on `/var/mnt/kafka`.

Cross-VM clients use `messaging.superheroes.svc.cluster.local:9092` (Kafka over
TLS) and `:8086` (Apicurio over HTTPS), validating against `/run/secrets/spiffe/bundle.crt.pem`.
