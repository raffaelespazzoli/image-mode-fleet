# Auth + token sink only (no secret templates yet).
vault {
  address = "https://vault.apps.etl7.ocp.rht-labs.com"
  # Platform root CA (public); Vault HCL needs a file path, not inline PEM.
  ca_cert = "/etc/vault-agent/ca.crt"
}

auto_auth {
  method "jwt" {
    mount_path = "auth/spire-jwt/spire-jwt"
    config = {
      path                     = "/run/secrets/spiffe/jwt-svid.token"
      role                     = "spire-vm-role"
      remove_jwt_after_reading = false
    }
  }
  sink "file" {
    config = {
      path = "/run/vault/token"
    }
  }
}
