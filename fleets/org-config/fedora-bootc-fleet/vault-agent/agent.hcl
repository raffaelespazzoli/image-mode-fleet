# Auth + token sink only (no secret templates yet).
vault {
  address = "https://vault.apps.etl7.ocp.rht-labs.com"
}

auto_auth {
  method "jwt" {
    mount_path = "auth/spire-jwt/spire-jwt"
    config = {
      path                     = "/var/run/secrets/spiffe/jwt-svid.token"
      role                     = "spire-vm-role"
      remove_jwt_after_reading = false
    }
  }
  sink "file" {
    config = {
      path = "/var/run/vault/token"
    }
  }
}
