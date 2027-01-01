{{/*
One "wait until a TCP port answers" init container, so the worker starts only after what it
needs is up. Defined once and reused for every dependency instead of a copy of the same block each.
Usage: {{ include "continuum-quickstart.worker.waitFor" (dict "context" $ "name" "kafka" "address" "host:port") | nindent 8 }}
  context  the root context (for the init container image and pull policy)
  name     short name of what is awaited; becomes the container name `wait-for-<name>`
  address  host:port to probe
*/}}
{{- define "continuum-quickstart.worker.waitFor" -}}
- name: wait-for-{{ .name }}
  image: "{{ .context.Values.global.initContainer.image.repository }}:{{ .context.Values.global.initContainer.image.tag }}"
  imagePullPolicy: {{ .context.Values.global.imagePullPolicy | default "IfNotPresent" }}
  env:
    - name: WAIT_ADDRESS
      value: {{ .address | quote }}
  command:
    - sh
    - -c
    - |
      # Split host:port and retry until the port accepts a connection.
      until nc -z "${WAIT_ADDRESS%%:*}" "${WAIT_ADDRESS##*:}"; do
        echo "Waiting for {{ .name }} ($WAIT_ADDRESS)..."; sleep 5;
      done
  securityContext:
    allowPrivilegeEscalation: false
    capabilities:
      drop:
        - ALL
{{- end }}
