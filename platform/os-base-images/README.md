# OS base images

Per-distro bootc cattle images. Each subdirectory is one base (today: `fedora/`).

Shipwright `Build` objects under each distro are included via this kustomize tree and applied with `platform/` (Argo / `oc apply -k platform`).
