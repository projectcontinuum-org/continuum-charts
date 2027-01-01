{{/*
Single source of every in-cluster name and address used by this chart's own templates.

The quick start gives the infrastructure chart, the platform chart and the Temporal subchart fixed
`fullnameOverride` values (see values.yaml), so the Service names do not depend on the Helm release
name. These helpers read exactly those overrides and build every address from them; no template
writes a Service name by hand. All helpers take the root context (`.` or `$`).
*/}}

{{/* ======================== Base names ======================== */}}

{{/* Name prefix of the infrastructure chart's resources (e.g. continuum-infra). */}}
{{- define "continuum-quickstart.infra.name" -}}
{{- required "continuum-infra.fullnameOverride must be set: the quick start relies on fixed names" (index .Values "continuum-infra" "fullnameOverride") -}}
{{- end }}

{{/* Name prefix of the platform chart's resources (e.g. continuum-platform). */}}
{{- define "continuum-quickstart.platform.name" -}}
{{- required "continuum-platform.fullnameOverride must be set: the quick start relies on fixed names" (index .Values "continuum-platform" "fullnameOverride") -}}
{{- end }}

{{/* Name prefix of the Temporal subchart's resources (e.g. continuum-infra-temporal). */}}
{{- define "continuum-quickstart.temporal.name" -}}
{{- required "continuum-infra.temporal.fullnameOverride must be set: the quick start relies on fixed names" (index .Values "continuum-infra" "temporal" "fullnameOverride") -}}
{{- end }}

{{/* ======================== Names of this chart's own resources ======================== */}}

{{- define "continuum-quickstart.gateway.name" -}}
continuum-gateway
{{- end }}

{{- define "continuum-quickstart.workbench.name" -}}
continuum-workbench
{{- end }}

{{- define "continuum-quickstart.worker.name" -}}
continuum-feature-base
{{- end }}

{{/* ======================== Service host names ======================== */}}

{{- define "continuum-quickstart.host.apiServer" -}}
{{ include "continuum-quickstart.platform.name" . }}-api-server
{{- end }}

{{- define "continuum-quickstart.host.credentialsServer" -}}
{{ include "continuum-quickstart.platform.name" . }}-credentials-server
{{- end }}

{{- define "continuum-quickstart.host.temporalFrontend" -}}
{{ include "continuum-quickstart.temporal.name" . }}-frontend
{{- end }}

{{- define "continuum-quickstart.host.schemaRegistry" -}}
{{ include "continuum-quickstart.infra.name" . }}-schema-registry
{{- end }}

{{- define "continuum-quickstart.host.minio" -}}
{{ include "continuum-quickstart.infra.name" . }}-minio
{{- end }}

{{- define "continuum-quickstart.host.mosquitto" -}}
{{ include "continuum-quickstart.infra.name" . }}-mosquitto
{{- end }}

{{/* ======================== host:port addresses ======================== */}}

{{/* api-server, host:port (the workbench's MCP URL and the gateway upstream build on it). */}}
{{- define "continuum-quickstart.address.apiServer" -}}
{{ include "continuum-quickstart.host.apiServer" . }}:8080
{{- end }}

{{/* credentials-server, host:port. */}}
{{- define "continuum-quickstart.address.credentials" -}}
{{ include "continuum-quickstart.host.credentialsServer" . }}:8080
{{- end }}

{{/* Temporal frontend, host:port (the worker's TEMPORAL_SERVER_ADDRESS). */}}
{{- define "continuum-quickstart.address.temporal" -}}
{{ include "continuum-quickstart.host.temporalFrontend" . }}:7233
{{- end }}

{{/* Schema registry base URL. */}}
{{- define "continuum-quickstart.address.schemaRegistry" -}}
http://{{ include "continuum-quickstart.host.schemaRegistry" . }}:8080
{{- end }}

{{/* MinIO (S3), host:port (used for readiness checks). */}}
{{- define "continuum-quickstart.address.minioHostPort" -}}
{{ include "continuum-quickstart.host.minio" . }}:9000
{{- end }}

{{/* MinIO (S3) endpoint URL. */}}
{{- define "continuum-quickstart.address.minio" -}}
http://{{ include "continuum-quickstart.address.minioHostPort" . }}
{{- end }}

{{/* Mosquitto's MQTT-over-WebSocket listener, host:port (the gateway's /mqtt upstream). */}}
{{- define "continuum-quickstart.address.mosquittoWs" -}}
{{ include "continuum-quickstart.host.mosquitto" . }}:1884
{{- end }}

{{/* The gateway as host:port inside the cluster (what the test pod calls). */}}
{{- define "continuum-quickstart.address.gateway" -}}
{{ include "continuum-quickstart.gateway.name" . }}:{{ .Values.gateway.service.port }}
{{- end }}

{{/*
Kafka broker host:port of broker <index>; broker pods are addressed through the headless Service.
Usage: include "continuum-quickstart.address.kafkaBroker" (dict "context" $ "index" 0)
*/}}
{{- define "continuum-quickstart.address.kafkaBroker" -}}
{{- $kafka := printf "%s-kafka" (include "continuum-quickstart.infra.name" .context) -}}
{{ $kafka }}-{{ .index }}.{{ $kafka }}-headless:19092
{{- end }}

{{/*
Comma separated Kafka bootstrap list for every broker the infrastructure chart starts
(PLAINTEXT://host:port,...), the format the Continuum workers expect.
*/}}
{{- define "continuum-quickstart.address.kafkaBrokerList" -}}
{{- $replicas := int (index .Values "continuum-infra" "continuum" "kafka" "replicas" | default 1) -}}
{{- $brokers := list -}}
{{- range $index := until $replicas -}}
{{- $brokers = append $brokers (printf "PLAINTEXT://%s" (include "continuum-quickstart.address.kafkaBroker" (dict "context" $ "index" $index))) -}}
{{- end -}}
{{- join "," $brokers -}}
{{- end }}

{{/* ======================== Secrets ======================== */}}

{{/* Secret the platform chart creates with the MinIO root user/password (keys root-user, root-password). */}}
{{- define "continuum-quickstart.secret.minio" -}}
{{ include "continuum-quickstart.platform.name" . }}-minio-secret
{{- end }}
