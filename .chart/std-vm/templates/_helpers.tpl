{{- define "std-vm.name" -}}
{{- required "values.name is required" .Values.name -}}
{{- end -}}

{{- define "std-vm.owner" -}}
{{- required "values.owner is required" .Values.owner -}}
{{- end -}}

{{- define "std-vm.app" -}}
{{- required "values.app is required" .Values.app -}}
{{- end -}}

{{- define "std-vm.fleet" -}}
{{- required "values.fleet is required" .Values.fleet -}}
{{- end -}}

{{- define "std-vm.labels" -}}
app.kubernetes.io/name: std-vm
app.kubernetes.io/instance: {{ include "std-vm.name" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
fleet: {{ include "std-vm.fleet" . | quote }}
owner: {{ include "std-vm.owner" . | quote }}
app: {{ include "std-vm.app" . | quote }}
{{- end -}}

{{- define "std-vm.spireSecretName" -}}
{{- if .Values.spire.secretName -}}
{{- .Values.spire.secretName -}}
{{- else -}}
{{- printf "%s-spire-bootstrap" (include "std-vm.name" .) -}}
{{- end -}}
{{- end -}}

{{- define "std-vm.spireCommonName" -}}
{{- if .Values.spire.commonName -}}
{{- .Values.spire.commonName -}}
{{- else -}}
{{- printf "%s.%s" (include "std-vm.name" .) (include "std-vm.owner" .) -}}
{{- end -}}
{{- end -}}

{{- define "std-vm.flightctlSecretName" -}}
{{- if .Values.flightctl.secretName -}}
{{- .Values.flightctl.secretName -}}
{{- else -}}
{{- printf "%s-flightctl-enrollment" (include "std-vm.name" .) -}}
{{- end -}}
{{- end -}}

{{- define "std-vm.serviceName" -}}
{{- if .Values.service.name -}}
{{- .Values.service.name -}}
{{- else -}}
{{- include "std-vm.app" . -}}
{{- end -}}
{{- end -}}
