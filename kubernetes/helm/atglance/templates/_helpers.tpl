{{/* AtGlance image: include "atglance.image" (dict "root" $ "name" "app") */}}
{{- define "atglance.image" -}}
{{- $o := index (.root.Values.image.overrides | default dict) .name | default dict -}}
{{- $repo := $o.repository | default (printf "%s/ce-atglance-%s" .root.Values.image.registry .name) -}}
{{- printf "%s:%s" $repo (($o.tag | default .root.Values.image.tag) | toString) -}}
{{- end -}}

{{- define "atglance.pullPolicy" -}}
{{- $o := index (.root.Values.image.overrides | default dict) .name | default dict -}}
{{- $o.pullPolicy | default .root.Values.image.pullPolicy -}}
{{- end -}}

{{/* Replicas of a workload the controller scales: keep the current value on upgrades. */}}
{{- define "atglance.replicas" -}}
{{- $cur := lookup "apps/v1" .kind .root.Release.Namespace .name -}}
{{- if and $cur $cur.spec -}}{{ $cur.spec.replicas | default 0 }}{{- else -}}{{ .default }}{{- end -}}
{{- end -}}

{{- define "atglance.secretName" -}}{{ .Values.secrets.existingSecret | default "atglance-secrets" }}{{- end -}}
{{- define "atglance.rootSecretName" -}}{{ .Values.secrets.existingRootSecret | default "atglance-db-root" }}{{- end -}}

{{- define "atglance.labels" -}}
app.kubernetes.io/part-of: atglance
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end -}}

{{/* Pull secrets, node selector and tolerations for every pod. */}}
{{- define "atglance.podSpec" -}}
{{- with .Values.image.pullSecrets }}
imagePullSecrets: {{ toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.nodeSelector }}
nodeSelector: {{ toYaml . | nindent 2 }}
{{- end }}
{{- with .Values.tolerations }}
tolerations: {{ toYaml . | nindent 2 }}
{{- end }}
{{- end -}}
