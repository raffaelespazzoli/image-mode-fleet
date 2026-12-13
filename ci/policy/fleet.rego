package main

# Run: conftest test fleets/ -p ci/policy

deny[msg] {
  input.kind == "Fleet"
  not startswith(input.spec.template.spec.os.image, "quay.io/raffaelespazzoli/image-mode-fleet:")
  msg := sprintf("%s: OS image must come from the organization image repository", [input.metadata.name])
}

deny[msg] {
  input.kind == "Fleet"
  not config_present("org-spire")
  msg := sprintf("%s: platform spire config (org-spire) is missing", [input.metadata.name])
}

deny[msg] {
  input.kind == "Fleet"
  not config_present("fetchit-config")
  msg := sprintf("%s: FetchIt bootstrap config (fetchit-config) is missing", [input.metadata.name])
}

deny[msg] {
  input.kind == "Fleet"
  not app_present("fetchit")
  msg := sprintf("%s: FetchIt application is missing", [input.metadata.name])
}

deny[msg] {
  input.kind == "Fleet"
  config_present("owner-config")
  msg := sprintf("%s: owner-config gitRef is retired; owners use FetchIt quadlet bundles", [input.metadata.name])
}

config_present(name) {
  some i
  input.spec.template.spec.config[i].name == name
}

app_present(name) {
  some i
  input.spec.template.spec.applications[i].name == name
}

deny[msg] {
  input.kind == "Fleet"
  not input.spec.rolloutPolicy.disruptionBudget
  msg := sprintf("%s: rolloutPolicy.disruptionBudget is required", [input.metadata.name])
}
