#!/bin/bash
# DataImportCron-style loop for the bootc-volume-populator (CDI's DataImportCron only
# supports its own registry importer): one golden PVC per image digest, DataSource
# repointed once the PVC is populated, older PVCs garbage-collected.
set -euo pipefail

: "${NAMESPACE:?}" "${IMAGE_REPO:?}" "${IMAGE_TAG:?}" "${NAME_PREFIX:?}" "${DATASOURCE:?}"
: "${STORAGE_CLASS:?}" "${STORAGE_SIZE:?}" "${KEEP:?}"
LABEL="image-mode-fleet.io/golden-image=${NAME_PREFIX}"

REGISTRY="${IMAGE_REPO%%/*}"
REPO="${IMAGE_REPO#*/}"
DIGEST="$(curl -fsSI \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
  "https://${REGISTRY}/v2/${REPO}/manifests/${IMAGE_TAG}" \
  | tr -d '\r' | awk -F': ' 'tolower($1)=="docker-content-digest"{print $2}')"
if [[ "$DIGEST" != sha256:* ]]; then
  echo "ERROR: could not resolve digest of ${IMAGE_REPO}:${IMAGE_TAG}" >&2
  exit 1
fi
SHORT="${DIGEST#sha256:}"
NAME="${NAME_PREFIX}-${SHORT:0:12}"
echo "${IMAGE_REPO}:${IMAGE_TAG} -> ${DIGEST} (golden PVC ${NAME})"

if ! oc -n "$NAMESPACE" get pvc "$NAME" >/dev/null 2>&1; then
  echo "Creating BootcImage + PVC ${NAME}"
  oc -n "$NAMESPACE" apply -f - <<EOF
apiVersion: bootc-volume-populator.redhat-cop.com/v1alpha1
kind: BootcImage
metadata:
  name: ${NAME}
  labels:
    ${LABEL/=/: }
  annotations:
    image-mode-fleet.io/source-image: ${IMAGE_REPO}@${DIGEST}
spec:
  image: ${IMAGE_REPO}@${DIGEST}
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: ${NAME}
  labels:
    ${LABEL/=/: }
  annotations:
    image-mode-fleet.io/source-image: ${IMAGE_REPO}@${DIGEST}
spec:
  storageClassName: ${STORAGE_CLASS}
  volumeMode: Block
  accessModes: [ReadWriteMany]
  resources:
    requests:
      storage: ${STORAGE_SIZE}
  dataSourceRef:
    apiGroup: bootc-volume-populator.redhat-cop.com
    kind: BootcImage
    name: ${NAME}
EOF
fi

# Populator PVCs only bind once population has finished.
PHASE="$(oc -n "$NAMESPACE" get pvc "$NAME" -o jsonpath='{.status.phase}')"
if [[ "$PHASE" != "Bound" ]]; then
  echo "PVC ${NAME} is ${PHASE:-unknown}; leaving DataSource unchanged until populated"
  exit 0
fi

CURRENT="$(oc -n "$NAMESPACE" get datasource "$DATASOURCE" -o jsonpath='{.spec.source.pvc.name}')"
if [[ "$CURRENT" != "$NAME" ]]; then
  echo "Repointing DataSource/${DATASOURCE}: ${CURRENT:-<none>} -> ${NAME}"
  oc -n "$NAMESPACE" patch datasource "$DATASOURCE" --type merge \
    -p "{\"spec\":{\"source\":{\"pvc\":{\"name\":\"${NAME}\",\"namespace\":\"${NAMESPACE}\"}}}}"
fi

# Keep the newest $KEEP golden PVCs (never the one the DataSource points at).
mapfile -t ALL < <(oc -n "$NAMESPACE" get pvc -l "$LABEL" \
  --sort-by=.metadata.creationTimestamp -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
for (( i = 0; i < ${#ALL[@]} - KEEP; i++ )); do
  OLD="${ALL[$i]}"
  [[ "$OLD" == "$NAME" ]] && continue
  echo "Garbage-collecting ${OLD}"
  oc -n "$NAMESPACE" delete pvc "$OLD" --ignore-not-found --wait=false
  oc -n "$NAMESPACE" delete bootcimage "$OLD" --ignore-not-found --wait=false
done
