{{/*
Reusable nginx snippets of the gateway, kept apart from the route list so each route stays short.
*/}}

{{/*
Headers every proxied route forwards, so the backends see the address the browser used.
$http_host keeps the port (localhost:3002), which browsers and the workbench compare with the page origin.
*/}}
{{- define "continuum-quickstart.gateway.proxyHeaders" -}}
proxy_set_header Host $http_host;
proxy_set_header X-Real-IP $remote_addr;
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;
{{- end }}

{{/*
Regular expression (case-insensitive, matched against the whole Host header) of the names the
gateway answers to: this computer's loopback names (what a `kubectl port-forward` is opened
with), the gateway's own Service name in the forms Kubernetes DNS knows (what `helm test`
calls inside the cluster: the short name, <name>.<namespace>, <name>.<namespace>.svc and
<name>.<namespace>.svc.<cluster domain>) and any names listed in gateway.extraAllowedHosts.
A port may follow every name.

The Service-name forms are spelled out one by one and never as "<name>.<anything>": a name
such as continuum-gateway.evil.example would be a valid public DNS name that an attacker can
point at 127.0.0.1 (DNS rebinding), and it must be refused like any other foreign name.
*/}}
{{- define "continuum-quickstart.gateway.allowedHosts" -}}
{{- $service := include "continuum-quickstart.gateway.name" . -}}
{{- $namespace := regexQuoteMeta .Release.Namespace -}}
{{- $domain := regexQuoteMeta .Values.gateway.clusterDomain -}}
{{- $serviceForms := printf "%s(\\.%s(\\.svc(\\.%s)?)?)?" (regexQuoteMeta $service) $namespace $domain -}}
{{- $names := list "localhost" "127\\.0\\.0\\.1" "\\[::1\\]" $serviceForms -}}
{{- range .Values.gateway.extraAllowedHosts -}}
{{- $names = append $names (regexQuoteMeta .) -}}
{{- end -}}
^({{ join "|" $names }})(:[0-9]+)?$
{{- end }}

{{/*
Placed first in every proxied location: a request whose Host is not an expected one is refused
with 421 (Misdirected Request) before anything is forwarded. /healthz has no guard, because
Kubernetes probes the pod by its IP address.
*/}}
{{- define "continuum-quickstart.gateway.hostGuard" -}}
if ($quickstart_host_allowed = 0) {
    return 421 "Unexpected Host header. Open Continuum through http://localhost:<port> (see gateway.extraAllowedHosts).\n";
}
{{- end }}

{{/*
Full in-cluster name and port of an upstream, for the nginx `set $upstream` lines. nginx's resolver
ignores the pod's DNS search domains, so the short Service name is not enough.
Usage: include "continuum-quickstart.gateway.upstream" (dict "context" $ "host" "<service>" "port" 8080)
*/}}
{{- define "continuum-quickstart.gateway.upstream" -}}
{{ .host }}.{{ .context.Release.Namespace }}.svc.{{ .context.Values.gateway.clusterDomain }}:{{ .port }}
{{- end }}

{{/*
Extra directives for a route that carries WebSocket connections: switch to HTTP/1.1, pass the
upgrade handshake, and keep an idle connection open for an hour instead of nginx's 60 s default.
*/}}
{{- define "continuum-quickstart.gateway.websocketHeaders" -}}
proxy_http_version 1.1;
proxy_set_header Upgrade $http_upgrade;
proxy_set_header Connection "upgrade";
proxy_read_timeout 1h;
proxy_send_timeout 1h;
{{- end }}
