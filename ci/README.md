CI steps for every PR:

1. `ci/check-layout.sh`
2. `conftest test fleets/ -p ci/policy`
3. `kustomize build --enable-helm --load-restrictor LoadRestrictionsNone vms/<team>/<app>` for each VM directory.

