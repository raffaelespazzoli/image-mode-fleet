# Owner Vault Agent templates (payments-api).
# Auth lives in /etc/vault-agent/conf.d/00-auth.hcl (Fleet infra).
# Comment-only / empty is valid — vault-agent starts with no templates.
#
# Example (uncomment when the Vault path exists and the JWT role can read it):
#
# template {
#   contents    = "{{ with secret \"secret/data/experiment/demo\" }}{{ .Data.data.message }}{{ end }}\n"
#   destination = "/run/secrets/app/demo.message"
#   perms       = "0640"
# }
