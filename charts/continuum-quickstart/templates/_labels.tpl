{{/*
Common labels for every resource this chart creates itself (gateway, workbench, worker).
Resources of the infrastructure and platform dependencies carry their own labels.
Every resource shares the `app.kubernetes.io/instance` label of the release, which lets a
single selector (`-l app.kubernetes.io/instance=<release>`) find everything for clean-up.
*/}}
{{- define "continuum-quickstart.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: continuum
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}

{{/*
Labels of a resource that belongs to one component of this chart.
Usage: {{ include "continuum-quickstart.componentLabels" (dict "context" $ "component" "gateway") | nindent 4 }}
*/}}
{{- define "continuum-quickstart.componentLabels" -}}
app.kubernetes.io/component: {{ .component }}
{{ include "continuum-quickstart.labels" .context }}
{{- end }}

{{/*
Labels that select the pods of one component. They must never change after the first install
(a Deployment selector is immutable), so they are kept minimal.
Usage: {{ include "continuum-quickstart.selectorLabels" (dict "context" $ "component" "gateway") | nindent 6 }}
*/}}
{{- define "continuum-quickstart.selectorLabels" -}}
app.kubernetes.io/component: {{ .component }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
{{- end }}
