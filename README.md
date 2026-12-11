# Continuum Helm Charts

This repository contains four Helm charts for deploying Project Continuum on Kubernetes, published as a standard Helm chart repository via GitHub Pages. **New to Continuum and want to try it on your own computer? Start with the [quick start with minikube](#quick-start-with-minikube-first-time-users).**

Feature workers (e.g. `continuum-feature-base`, `continuum-feature-cheminformatics`, `continuum-feature-ai`, `continuum-feature-knime`) are **not** part of this repository — each lives in its own `continuum-feature-*` repo with its own standalone Helm chart, installable as an independent release into the same namespace as `continuum-infra` and `continuum-platform`. See [Feature worker charts](#feature-worker-charts) below.


| Chart                | Description                                                                                                                            | Required |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | -------- |
| `continuum-quickstart` | **Quick start for a laptop or workstation** — the infra and platform charts plus a workbench, a base worker and a one-address gateway, in one release for minikube (demo credentials, local use only) | No      |
| `continuum-infra`    | Core infrastructure services — PostgreSQL, Temporal, Kafka, Schema Registry, Redpanda Console, Mosquitto, MinIO                       | Yes      |
| `continuum-platform` | Application services — API Server, Orchestration Service, Message Bridge, Workbench                                   | Yes      |
| `continuum-sso`      | Optional Single Sign-On — OAuth2 Proxy with Keycloak OIDC                                                                              | No       |

## Helm Repository

This repository is published as a Helm chart repository via GitHub Pages.

### Add the repository

```bash
helm repo add continuum https://projectcontinuum-org.github.io/continuum-charts
helm repo update
```

### Search available charts

```bash
helm search repo continuum
```

### Install from the repository

```bash
# Install infrastructure
helm install continuum-infra continuum/continuum-infra \
  -n continuum --create-namespace \
  --wait --timeout 15m

# Install platform
helm install continuum-platform continuum/continuum-platform \
  -n continuum \
  --wait --timeout 10m
```

### Use as a dependency in another chart

In your chart's `Chart.yaml`:

```yaml
dependencies:
  - name: continuum-infra
    version: ">=0.1.0"
    repository: "https://projectcontinuum-org.github.io/continuum-charts"
```

Then run:

```bash
helm dependency update ./my-chart
```

## Prerequisites

- Kubernetes cluster (v1.26+)
- Helm v3.12+
- `kubectl` configured to target your cluster

## Quick start with minikube (first-time users)

The `continuum-quickstart` chart runs all of Continuum on one computer: infrastructure, platform services, a
workbench (the editor for workflows), a worker for the standard nodes, and a small gateway, so **one address,
`http://localhost:3002`, is all you need**. Three example workflows are already in the workbench.

> [!WARNING]
> **Demo only.** It uses public example passwords and an example encryption key. Use it on your own computer only
> and never put real data or secrets in it.

**You need:** Docker, [minikube](https://minikube.sigs.k8s.io/docs/start/), [kubectl](https://kubernetes.io/docs/tasks/tools/)
and [Helm](https://helm.sh/docs/intro/install/); 4 CPUs, 6 GB of memory for Docker (8 GB recommended), about 20 GB of
disk, and internet for the first start (about 5 GB of images, 15 to 40 minutes). On Windows use WSL 2.

### Start it

```bash
git clone https://github.com/projectcontinuum-org/continuum-charts.git
cd continuum-charts

minikube start --driver=docker --cpus=4 --memory=6144

# the infrastructure chart's dependencies must be built before the quick start's
helm repo add temporal https://go.temporal.io/helm-charts/
helm repo add bitnami https://charts.bitnami.com/bitnami
helm dependency build charts/continuum-infra
helm dependency build charts/continuum-quickstart

helm install continuum charts/continuum-quickstart -n continuum --create-namespace --wait --timeout 45m
```

### Open Continuum

Keep this running in a terminal, then open **http://localhost:3002**. Answer the first question with
**Yes, I trust the authors**.

```bash
kubectl port-forward svc/continuum-gateway 3002:80 -n continuum
```

### Your first workflow

Open `example-workflows/AnomalyDetector.cwf` in the file explorer and press **Run**. It needs no internet.
`RESTNode.cwf` and `SensorDataPipeline.cwf` call a web API through a credential named `credential` (create it at
`http://localhost:3002/credentials-manager/`) and need internet. Check the installation with
`helm test continuum -n continuum`.

The example workflows are saved with `"version": 1` (the workflow file-format version the platform accepts) and have no
workflow-level `id`. A workflow without `version` is refused (HTTP 400), so a `.cwf` file from an older workbench needs
`"version": 1` added, and its workflow-level `id` removed.

### Stop, start, remove

`minikube stop` / `minikube start` keep everything (run the port-forward again afterwards).

> [!WARNING]
> `helm uninstall` deletes the workbench volume with **your own workflows**. Copy them out first:
> `kubectl cp -n continuum -c workbench <workbench-pod>:/home/continuum/workspace ./continuum-workspace-backup`

```bash
helm uninstall continuum -n continuum
kubectl delete pvc -l app.kubernetes.io/instance=continuum -n continuum   # leftover database volumes
minikube delete                                                           # the whole local cluster
```

### Troubleshooting

| Symptom | What to do |
| --- | --- |
| Pods `Pending`, `OOMKilled` or restarting | Too little memory. Give Docker 8 GB, `minikube delete`, start again. |
| `ImagePullBackOff` / `timed out waiting for the condition` | Slow or limited download. Watch `kubectl get pods -n continuum`; run `helm upgrade --install` again with a longer `--timeout`. |
| Blank page | Is the port-forward still running and every pod `Running`? Reload. |
| Empty node palette | `kubectl rollout restart deployment/continuum-feature-base -n continuum` |
| `continuum-infra-mosquitto` crashes with `Permission denied ... libressl.cnf` | Host AppArmor problem, see [below](#mosquitto-crashes-with-permission-denied--libresslcnf). |
| `continuum-infra-schema-registry` crashes with a `NullPointerException` | Host kernel problem, see [below](#schema-registry-crashes-with-a-nullpointerexception). |

#### `mosquitto` crashes with `Permission denied ... libressl.cnf`

Seen on Ubuntu 26.04. Minikube's Docker driver runs the container on your host's kernel, and the host's AppArmor
profile for `/usr/sbin/mosquitto` (`/etc/apparmor.d/mosquitto`) also applies to the container's binary at the same
path. The profile does not allow reading `/etc/ssl/libressl.cnf`, so the broker exits with
`Auto configuration failed ... Permission denied ... fopen('/etc/ssl/libressl.cnf', 'rb')`.

Fix without `sudo` (affects the cluster only). AppArmor is tied to the path, so run the same program from another
path. Apply it once, using your namespace instead of `continuum`:

```bash
cat > /tmp/mq.json <<'EOF'
[
  {"op": "add", "path": "/spec/template/spec/volumes/-", "value": {"name": "mq-bin", "emptyDir": {}}},
  {"op": "add", "path": "/spec/template/spec/containers/0/volumeMounts/-", "value": {"name": "mq-bin", "mountPath": "/tmp/mq-bin"}},
  {"op": "add", "path": "/spec/template/spec/containers/0/command", "value": ["sh", "-c", "cp /usr/sbin/mosquitto /tmp/mq-bin/mosquitto && exec /tmp/mq-bin/mosquitto -c /mosquitto/config/mosquitto.conf"]}
]
EOF
kubectl patch deployment continuum-infra-mosquitto -n continuum --type=json --patch-file /tmp/mq.json
kubectl rollout status deployment/continuum-infra-mosquitto -n continuum
```

Alternative with `sudo`: `sudo apparmor_parser -R /etc/apparmor.d/mosquitto`, then
`kubectl rollout restart deployment/continuum-infra-mosquitto -n continuum`. This lasts only until AppArmor reloads
its profiles (a reboot does it) and removes the protection from any `mosquitto` you run directly on the host.

#### `schema-registry` crashes with a `NullPointerException`

Seen on Linux kernel 7.0. The schema-registry image runs Java 11, which cannot read the container limits on this
kernel, so the JVM management agent fails at start. Confirm it with
`kubectl logs deploy/continuum-infra-schema-registry -n continuum`; the log ends with
`Exception thrown by the agent : java.lang.NullPointerException`. Turn off container detection **and** fix the heap
(otherwise Java sizes its heap from the whole computer and the pod is `OOMKilled`):

```bash
kubectl set env deployment/continuum-infra-schema-registry -n continuum \
  JAVA_TOOL_OPTIONS=-XX:-UseContainerSupport SCHEMA_REGISTRY_HEAP_OPTS=-Xmx256M
```

Schema-registry waits for Kafka, so check that `continuum-infra-kafka-0` is `Running` first.

Both fixes survive `minikube stop` / `minikube start` but are lost on `helm uninstall`; repeat them after a reinstall.
They were found on one computer (Ubuntu 26.04, kernel 7.0) and are not needed on most hosts.

### Settings

Change values with `--set key=value` or `-f my-values.yaml`; `values.yaml` documents every key, and the infrastructure
and platform charts are configurable under `continuum-infra.*` and `continuum-platform.*`. The most useful ones:
`workbench.enabled`, `worker.enabled`, `sampleWorkflows.enabled`, `gateway.service.port`, the image tags
(`global.continuumPlatformVersion`, `workbench.image.tag`, `worker.image.tag`) and `gateway.extraAllowedHosts` (the
gateway answers only `localhost` and its own in-cluster name; other `Host` values get `421`). Resource names are fixed
(`continuum-*`), so a second copy needs its own namespace.

## Advanced: install infra and platform separately (minikube)

The quick start above is the easiest way. If you want to try the individual charts, or the Cluster Manager (which
starts one workbench per user), install them one at a time.

**Prerequisites:** [Minikube](https://minikube.sigs.k8s.io/docs/start/) and [Helm](https://helm.sh/docs/intro/install/) installed.

**Option A — Install from the Helm repository (recommended):**

```bash
# Start minikube (4 CPUs, 8GB RAM recommended)
minikube start --cpus=4 --memory=8192

# Create the namespaces
kubectl create namespace continuum-dev
kubectl create namespace continuum-workbench-dev

# Add the Helm repository
helm repo add continuum https://projectcontinuum-org.github.io/continuum-charts
helm repo update

# Install infrastructure (PostgreSQL, Temporal, Kafka, MinIO, Mosquitto)
helm install continuum-infra continuum/continuum-infra \
  -n continuum-dev \
  --wait --timeout 15m

# Install platform (API Server, Orchestration, Cluster Manager, Credentials Server, Message Bridge)
helm install continuum-platform continuum/continuum-platform \
  -n continuum-dev \
  --wait --timeout 10m

# Verify everything is running
kubectl get pods -n continuum-dev
```

**Option B — Install from source (for development):**

> **Note:** The `values-dev.yaml` files are excluded from packaged charts. To use dev overrides, clone this repository and install from source.

```bash
# Clone the repo
git clone https://github.com/projectcontinuum-org/continuum-charts.git
cd continuum-charts

# Start minikube (4 CPUs, 8GB RAM recommended)
minikube start --cpus=4 --memory=8192

# Create the namespaces
kubectl create namespace continuum-dev
kubectl create namespace continuum-workbench-dev

# Build infra chart dependencies (downloads Temporal subchart)
helm dependency build ./charts/continuum-infra

# Install infrastructure (PostgreSQL, Temporal, Kafka, MinIO, Mosquitto)
helm install continuum-infra ./charts/continuum-infra \
  -n continuum-dev \
  -f charts/continuum-infra/values-dev.yaml \
  --wait --timeout 15m

# Install platform (API Server, Orchestration, Cluster Manager, Credentials Server, Message Bridge)
helm install continuum-platform ./charts/continuum-platform \
  -n continuum-dev \
  -f charts/continuum-platform/values-minikube.yaml \
  --wait --timeout 10m

# Verify everything is running
kubectl get pods -n continuum-dev
```

Once all pods are `Running`, port-forward the Cluster Manager (the chart has no single entry point; each service has its own ClusterIP Service):

```bash
kubectl port-forward svc/continuum-platform-cluster-manager 8082:8080 -n continuum-dev
```

Open the UI in your browser: **http://localhost:8082/ui/**

The API server (`svc/continuum-platform-api-server`) and the credentials server (`svc/continuum-platform-credentials-server`, UI at `/ui/`) are reached the same way. To expose them under one host, put your own ingress or reverse proxy in front of the Services.

## Dev vs Production Temporal Backend

The Temporal persistence backend differs between environments:


| Environment                    | Default Store                | Visibility Store             | Extra Components                    |
| ------------------------------ | ---------------------------- | ---------------------------- | ----------------------------------- |
| **Dev** (`values-dev.yaml`)    | PostgreSQL (shared instance) | PostgreSQL (shared instance) | None                                |
| **Production** (`values.yaml`) | Cassandra (3-node cluster)   | Elasticsearch                | Cassandra + Elasticsearch subcharts |

In dev, Temporal reuses the same PostgreSQL instance deployed for the Continuum application (with separate databases `temporal` and `temporal_visibility`). This significantly reduces resource requirements — no Cassandra or Elasticsearch pods are deployed.

In production, the base `values.yaml` configures Cassandra for high-throughput durable storage and Elasticsearch for advanced workflow search/list/count capabilities.

## Architecture

```
                        ┌─────────────────────────────────────────────────┐
                        │              continuum-platform                  │
                        │                                                 │
                        │  ┌──────────┐  ┌───────────────┐  ┌──────────┐ │
                        │  │Workbench │  │  API Server   │  │ Message  │ │
                        │  │  (UI)    │  │               │  │  Bridge  │ │
                        │  └──────────┘  └───────┬───────┘  └────┬─────┘ │
                        │                        │               │       │
                        │                       ┌┴───────────┐   │       │
                        │                       │Orchestration│   │       │
                        │                       │  Service    │   │       │
                        │                       └──────┬─────┘   │       │
                        └──────────────────────────────┼─────────┼───────┘
                                                         │         │
                        ┌────────────────────────────────────────────────┐
                        │  continuum-feature-* (standalone charts,        │
                        │  installed separately into the same namespace) │
                        │  ┌──────────┐  ┌──────────────┐  ┌──────────┐ │
                        │  │ Feature  │  │   Feature     │  │ Feature  │ │
                        │  │  Base    │  │Cheminformatics│  │ AI/KNIME │ │
                        │  └────┬─────┘  └──────┬───────┘  └────┬─────┘ │
                        └───────┼───────────────┼───────────────┼───────┘
                                │               │               │
                        ┌───────┼───────────────┼───────────────┼───────┐
                        │       ▼     continuum-infra            ▼       │
                        │  ┌──────────────┐  ┌─────────┐  ┌───────────┐ │
                        │  │    Kafka      │  │Temporal │  │ Mosquitto │ │
                        │  │  (3-broker)   │  │(4 svcs) │  │  (MQTT)   │ │
                        │  └──────┬───────┘  └────┬────┘  └───────────┘ │
                        │         │               │                     │
                        │  ┌──────┴───────┐  ┌────┴──────┐              │
                        │  │Schema Registry│  │Cassandra  │  ┌────────┐ │
                        │  └──────────────┘  │(3-node)   │  │ MinIO  │ │
                        │                    └───────────┘  └────────┘ │
                        │  ┌──────────┐  ┌──────────────┐              │
                        │  │Redpanda  │  │Elasticsearch │  ┌────────┐ │
                        │  └──────────┘  └──────────────┘  │PostgreSQL│ │
                        │                                  └────────┘ │
                        └─────────────────────────────────────────────┘
```

## Installation

### Step 1: Create the namespace

```bash
kubectl create namespace continuum
```

### Step 2: Build infrastructure chart dependencies

The `continuum-infra` chart depends on three subcharts (Temporal, Cassandra, Elasticsearch). Download them first:

```bash
helm dependency build ./charts/continuum-infra
```

This downloads the dependency `.tgz` archives into the chart's `charts/` subdirectory.

### Step 3: Configure credentials

**Option A — Dev environment (quick start):**

Use the provided dev overrides which include pre-filled passwords:

```bash
# values-dev.yaml already has dev credentials — no extra steps needed
```

**Option B — Production:**

Create a custom values file with your credentials:

```yaml
# my-values.yaml
postgresql:
  auth:
    postgresPassword: "<strong-password>"
    continuumPassword: "<strong-password>"

cassandra:
  dbUser:
    password: "<strong-password>"

minio:
  auth:
    rootUser: "<access-key>"
    rootPassword: "<secret-key>"
```

Or use existing Kubernetes Secrets (recommended for production):

```yaml
# my-values.yaml
postgresql:
  auth:
    existingSecret: my-postgres-secret   # keys: postgres-password, continuum-password

minio:
  auth:
    existingSecret: my-minio-secret      # keys: root-user, root-password
```

### Step 4: Install the infrastructure chart

```bash
# Development (from source)
helm install continuum-infra ./charts/continuum-infra \
  -n continuum \
  -f charts/continuum-infra/values-dev.yaml \
  --wait --timeout 15m

# Production (from Helm repo)
helm install continuum-infra continuum/continuum-infra \
  -n continuum \
  -f my-values.yaml \
  --wait --timeout 15m
```

The `--wait` flag ensures all pods are ready before returning. Cassandra and Elasticsearch may need several minutes to initialize.

### Step 5: Verify infrastructure is running

```bash
kubectl get pods -n continuum -l app.kubernetes.io/instance=continuum-infra
```

All pods should be in `Running` or `Completed` state. Key things to check:

```bash
# Cassandra nodes ready
kubectl get pods -n continuum -l app.kubernetes.io/component=cassandra

# Elasticsearch nodes ready
kubectl get pods -n continuum -l app.kubernetes.io/component=elasticsearch

# Temporal frontend accepting connections
kubectl get pods -n continuum -l app.kubernetes.io/component=frontend

# PostgreSQL ready
kubectl get pods -n continuum -l app.kubernetes.io/component=postgresql

# Kafka brokers ready
kubectl get pods -n continuum -l app.kubernetes.io/component=kafka
```

### Step 6: Configure platform credentials

The platform chart needs credentials to connect to infrastructure services. These must match what was set in Step 3.

For dev, `charts/continuum-platform/values-minikube.yaml` has matching credentials. For production, create a values file:

```yaml
# platform-values.yaml
secrets:
  postgresql:
    username: continuum_owner
    password: "<same-password-from-step-3>"
  minio:
    rootUser: "<same-access-key>"
    rootPassword: "<same-secret-key>"

  # Or reference existing secrets:
  # existingPostgresqlSecret: my-postgres-secret   # keys: username, password
  # existingMinioSecret: my-minio-secret           # keys: root-user, root-password
```

### Step 7: Install the platform chart

```bash
# Development (from source)
helm install continuum-platform ./charts/continuum-platform \
  -n continuum \
  -f charts/continuum-platform/values-minikube.yaml \
  --wait --timeout 10m

# Production (from Helm repo)
helm install continuum-platform continuum/continuum-platform \
  -n continuum \
  -f platform-values.yaml \
  --wait --timeout 10m
```

### Step 8: Verify platform is running

```bash
kubectl get pods -n continuum -l app.kubernetes.io/instance=continuum-platform
```

All pods should be `Running`. The init containers will wait for their infrastructure dependencies before starting the main containers.

### Step 9: Access the application

**Port-forward (dev):**

```bash
# MQTT Server
kubectl port-forward svc/continuum-infra-mosquitto 31884:1884 -n continuum

# API Server
kubectl port-forward svc/continuum-platform-api-server 8080:8080 -n continuum


# Temporal UI [optional]
kubectl port-forward svc/continuum-infra-temporal-web 8082:8080 -n continuum

# Redpanda Console [optional]
kubectl port-forward svc/continuum-infra-redpanda-console 8083:8080 -n continuum

# MinIO Console [optional]
kubectl port-forward svc/continuum-infra-minio 9001:9001 -n continuum
```
**Open the workbench in your browser**

The platform chart has no workbench Service of its own: the Cluster Manager starts one workbench per user (see the
Cluster Manager above), and the [quick start](#quick-start-with-minikube-first-time-users) ships a single workbench
behind one address, `http://localhost:3002`.

**Ingress (production):**

For external access, configure your own Ingress resources or use an ingress controller.
If you need OAuth2 authentication with Keycloak, deploy the `continuum-sso` chart:

**Step 1: Create the Keycloak database in PostgreSQL**

First, connect to the PostgreSQL pod and create the Keycloak database:

```bash
# Connect to PostgreSQL
kubectl exec -it continuum-infra-postgresql-0 -n continuum-dev -- psql -U postgres

# Run these SQL commands:
CREATE USER keycloak WITH PASSWORD 'dev-keycloak-pass';
CREATE DATABASE keycloak OWNER keycloak;
GRANT ALL PRIVILEGES ON DATABASE keycloak TO keycloak;
\c keycloak
GRANT ALL ON SCHEMA public TO keycloak;
\q
```

**Step 2: Create the required Kubernetes secrets**

```bash
# Create the Keycloak admin credentials secret
kubectl create secret generic keycloak-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password=admin \
  -n continuum-dev

# Create the OAuth2 Proxy cookie secret (32-byte random string)
kubectl create secret generic oauth2-proxy-cookie \
  --from-literal=cookie-secret=$(openssl rand -base64 32 | head -c 32) \
  -n continuum-dev

# Create the Keycloak client credentials secret (placeholder - update after Keycloak setup)
kubectl create secret generic oauth2-proxy-client-creds \
  --from-literal=client-id=REPLACE_WITH_CLIENT_ID \
  --from-literal=client-secret=REPLACE_WITH_CLIENT_SECRET \
  -n continuum-dev
```

**Step 3: Install the SSO chart**

```bash
helm install continuum-sso ./charts/continuum-sso \
  -n continuum-dev \
  -f charts/continuum-sso/values-dev.yaml \
  --wait
```

**Step 4: Configure Keycloak realm and client**

```bash
# Port-forward to Keycloak
kubectl port-forward svc/continuum-sso-keycloak 8080:8080 -n continuum-dev

# Open http://localhost:8080 and login with admin/admin
# 1. Create a realm named "continuum"
# 2. Create a client with:
#    - Client ID: continuum
#    - Client authentication: ON
#    - Valid redirect URIs:
#      - https://auth.192.168.49.2.nip.io/oauth2/callback (OAuth2 Proxy callback)
#      - https://continuum.192.168.49.2.nip.io/auth/keycloak-callback (Landing page callback for direct IdP flows)
#    - Web origins: https://*.192.168.49.2.nip.io
# 3. Copy the client secret from Credentials tab
```

**Step 5: Configure Identity Providers (optional - for SSO buttons)**

To enable "Sign in with Google/GitHub/etc" buttons on the landing page:

1. In Keycloak, go to Identity Providers
2. Add providers (Google, GitHub, etc.) with their respective OAuth credentials
3. Use the provider alias (e.g., `google`, `github`) - the landing page uses these as `kc_idp_hint`

The landing page will redirect directly to Keycloak with `kc_idp_hint` parameter, which skips the Keycloak login page and goes straight to the selected IdP.

**Step 6: Update the oauth2-proxy-client-creds secret with the actual client secret**

```bash
# Delete and recreate with the actual secret
kubectl delete secret oauth2-proxy-client-creds -n continuum-dev
kubectl create secret generic oauth2-proxy-client-creds \
  --from-literal=client-id=continuum \
  --from-literal=client-secret=YOUR_ACTUAL_CLIENT_SECRET \
  -n continuum-dev

# Restart oauth2-proxy to pick up the new secret
kubectl rollout restart deployment continuum-sso-oauth2-proxy -n continuum-dev
```

Then configure your ingress annotations to use oauth2-proxy:

```yaml
# Example ingress with oauth2-proxy authentication
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: my-protected-ingress
  annotations:
    nginx.ingress.kubernetes.io/auth-url: "http://continuum-sso-oauth2-proxy.continuum-dev.svc.cluster.local:4180/oauth2/auth"
    nginx.ingress.kubernetes.io/auth-signin: "https://auth.192.168.49.2.nip.io/oauth2/start?rd=$escaped_request_uri"
spec:
  # ... your ingress spec
```

## Smoke Test

After both charts are installed:

```bash
# Check API Server health
kubectl exec -n continuum deploy/continuum-platform-api-server -- \
  wget -qO- http://localhost:8080/actuator/health

# Check Temporal is reachable
kubectl exec -n continuum deploy/continuum-platform-api-server -- \
  nc -z continuum-infra-temporal-frontend 7233 && echo "Temporal OK"
```

## Upgrading

> [!IMPORTANT]
> **Upgrading to platform 0.0.23 (`continuum-platform` chart `appVersion: 0.0.23`): upgrade the feature workers too.**
> - Workers built against platform 0.0.22 or older fail every node against a 0.0.23 orchestration service. Upgrade each `continuum-feature-*` release to a version built against `continuumPlatformVersion=0.0.23`, **before** upgrading `continuum-platform`.
> - **There is no mixed-version mode.** Every node exports default flow variables from 0.0.23 on, so every workflow carries the `$variable` key. A worker older than 0.0.23 tries to download that key from S3 and fails every node that has an upstream node.
> - **Java 25 images.** The platform service images and the feature worker images are built on `eclipse-temurin:25-jre`; the KNIME worker (`continuum-feature-knime` 0.0.4) is built on the KNIME base image `r-5.12.0-114-jre25-1`, which carries a Java 25 JRE for the worker. These images have no `curl`; the chart's liveness, readiness and startup probes are `httpGet` on `/actuator/health`, so they are unaffected. Custom `exec` probes or Compose healthchecks that call `curl` must change (for example to a `bash` `/dev/tcp` probe). No chart template or chart version changed for this.
> - **Renamed environment variable.** If you override the forwarded-header setting of the api-server or credentials-server with `SERVER_FORWARDHEADERSSTRATEGY` (for example through a container environment override), rename it to `SERVER_REQUEST_HEADER_FORWARDED_STRATEGY` and add `SERVER_REQUEST_HEADER_FORWARDED_USEPREFIX=true`. The charts in this repository do not set either variable.
> - **Feature workers built with the Gradle plugin** need JDK 25 and Gradle 9.x to build against 0.0.23; the platform upgrade notes below carry the migration checklist.
>
> See the [platform 0.0.23 upgrade notes](https://github.com/projectcontinuum-org/continuum-platform-core/blob/main/release_notes/RELEASE_NOTES_v0.0.23.md#upgrade-notes).

```bash
# Update infrastructure (from source)
helm upgrade continuum-infra ./charts/continuum-infra \
  -n continuum \
  -f charts/continuum-infra/values-dev.yaml \
  --wait --timeout 15m

# Update platform (from source)
helm upgrade continuum-platform ./charts/continuum-platform \
  -n continuum \
  -f charts/continuum-platform/values-minikube.yaml \
  --wait --timeout 10m
```

## Uninstalling

Remove in reverse order (platform first, then infrastructure):

```bash
helm uninstall continuum-platform -n continuum
helm uninstall continuum-infra -n continuum
```

**Note:** PersistentVolumeClaims are not deleted by `helm uninstall`. To fully clean up:

```bash
kubectl delete pvc -n continuum -l app.kubernetes.io/instance=continuum-infra
kubectl delete pvc -n continuum -l app.kubernetes.io/instance=continuum-platform
kubectl delete namespace continuum
```

## Customization

### Feature worker charts

Feature workers are standalone Helm charts, each published from its own `continuum-feature-*` repo. Install them as independent releases into the same namespace as `continuum-infra` and `continuum-platform`:

```bash
helm repo add continuum-feature-base https://projectcontinuum-org.github.io/continuum-feature-base
helm repo add continuum-feature-cheminformatics https://projectcontinuum-org.github.io/continuum-feature-cheminformatics
helm repo add continuum-feature-ai https://projectcontinuum-org.github.io/continuum-feature-ai
helm repo add continuum-feature-knime https://projectcontinuum-org.github.io/continuum-feature-knime
helm repo update

helm install continuum-feature-base continuum-feature-base/continuum-feature-base \
  -n continuum \
  --wait --timeout 10m
```

Each chart defaults to pointing at `continuum-infra` and `continuum-platform` installed under their default release names. If either was installed under a different release name, override the feature chart's `continuum.infra.*`, `continuum.apiServer.*`, and `continuum.secrets.existingMinioSecret` values accordingly — see each feature chart's own README/NOTES for details.

### Scaling feature workers

Each standalone feature chart supports horizontal pod autoscaling via its own values:

```yaml
# e.g. continuum-feature-base's values
continuum:
  featureBase:
    autoscaling:
      enabled: true
      minReplicas: 2
      maxReplicas: 20
      targetCPUUtilizationPercentage: 70
```

### Using an external database

To use a managed PostgreSQL (e.g., AWS RDS, GCP Cloud SQL):

```yaml
# continuum-infra values
postgresql:
  enabled: false

# continuum-platform values
infra:
  postgresql:
    host: my-rds-instance.abc123.us-east-1.rds.amazonaws.com
    port: 5432
    database: continuum
```

### Using external object storage

To use AWS S3 instead of MinIO:

```yaml
# continuum-infra values
minio:
  enabled: false

# continuum-platform values
storage:
  type: s3
  bucketName: my-continuum-bucket
  bucketRegion: us-east-1
  bucketBasePath: workflow-data
```

### Connecting to a different infra release name

If the infrastructure chart was installed with a different release name, update the platform chart's `infra` block:

```yaml
infra:
  releaseName: my-custom-infra-release
  postgresql:
    host: my-custom-infra-release-postgresql
  temporal:
    host: my-custom-infra-release-temporal-frontend
  kafka:
    brokerList: "PLAINTEXT://my-custom-infra-release-kafka-0.my-custom-infra-release-kafka-headless:19092"
  schemaRegistry:
    url: "http://my-custom-infra-release-schema-registry:8080"
  mosquitto:
    host: my-custom-infra-release-mosquitto
  minio:
    endpoint: "http://my-custom-infra-release-minio:9000"
```

## Troubleshooting

**Pods stuck in Init:**

Init containers wait for dependencies via TCP checks. Check which dependency is down:

```bash
kubectl describe pod <pod-name> -n continuum
kubectl logs <pod-name> -n continuum -c wait-for-kafka
```

**Temporal schema migration failures:**

The Temporal subchart runs schema migration Jobs automatically. Check their logs:

```bash
kubectl get jobs -n continuum -l app.kubernetes.io/instance=continuum-infra
kubectl logs job/<job-name> -n continuum
```

**Cassandra not starting:**

Cassandra requires sufficient memory. Ensure your nodes have at least 4Gi available (2Gi for dev):

```bash
kubectl describe pod -n continuum -l app.kubernetes.io/component=cassandra
```

**Kafka broker errors:**

For KRaft mode, ensure the `clusterId` has not changed between deployments. Check broker logs:

```bash
kubectl logs -n continuum continuum-infra-kafka-0
```

## License

[Apache 2.0](LICENSE)
