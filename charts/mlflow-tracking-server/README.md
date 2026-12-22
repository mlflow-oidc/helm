# MLflow Tracking Server Helm Chart

[![Artifact Hub](https://img.shields.io/endpoint?url=https://artifacthub.io/badge/repository/mlflow-tracking-server)](https://artifacthub.io/packages/search?repo=mlflow-tracking-server)

Deploy MLflow Tracking Server with OIDC authentication using [mlflow-oidc-auth](https://github.com/mlflow-oidc/mlflow-oidc-auth).

## Features

- **OIDC Authentication** - Secure access with any OpenID Connect provider
- **Flexible Secrets Management** - External secrets with multiple injection methods
- **Secret Refs** - Inject individual env vars from external secrets via `secretKeyRef` lookups
- **Kubernetes Secrets Provider** - Native support for mounted K8s secrets
- **Cloud Provider Support** - AWS Secrets Manager, Azure Key Vault, HashiCorp Vault
- **Workspace / Multi-Tenancy** - Workspace-scoped resource isolation (MLflow >=3.10)
- **AI Gateway Permissions** - Control access to MLflow AI Gateway endpoints
- **Redis Caching** - Shared permission cache for multi-replica deployments
- **Webhook Management** - Workspace-scoped webhook support with encrypted secrets
- **Artifact Storage** - S3, Azure Blob, GCS support
- **Health Endpoints** - Built-in liveness (`/health/live`) and readiness (`/health/ready`) probes
- **Database Schema Upgrades** - Optional `mlflow db upgrade` init container before the server starts
- **Kubernetes Service-Account Authentication** - Pods authenticate with their projected token; no stored MLflow credential
- **Scheduled Trash Cleanup** - A CronJob that empties MLflow's trash and removes orphaned permission rows, instead of `mlflow gc`
- **Init Containers and Native Sidecars** - e.g. a Cloud SQL Auth Proxy next to the server
- **Restricted Pod Security** - Pod seccomp profile and container security context
- **JWT Audience Validation** - Optional `aud` claim enforcement for production security
- **Trusted Proxy Validation** - CIDR-based `X-Forwarded-*` header validation

---

## Prerequisites

1. **Kubernetes cluster** (1.21+)
2. **Helm** (3.0+)
3. **External Kubernetes Secret** with required credentials (see [Secrets](#secrets-configuration))

---

## Quick Start

### 1. Create Required Secret

```bash
kubectl create secret generic mlflow-secrets \
  --from-literal=SECRET_KEY="$(openssl rand -hex 32)" \
  --from-literal=OIDC_CLIENT_ID="your-client-id" \
  --from-literal=OIDC_CLIENT_SECRET="your-client-secret" \
  --from-literal=OIDC_USERS_DB_URI="postgresql://user:pass@host:5432/mlflow_auth" \
  --from-literal=MLFLOW_BACKEND_STORE_URI="postgresql://user:pass@host:5432/mlflow"
```

### 2. Install Chart

```bash
helm install mlflow ./charts/mlflow-tracking-server \
  --set secrets.externalSecretName=mlflow-secrets \
  --set config.data.OIDC_DISCOVERY_URL="https://your-oidc-provider/.well-known/openid-configuration"
```

---

## Configuration Reference

### MLflow Server Configuration (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `MLFLOW_HOST` | Host to bind | `0.0.0.0` |
| `MLFLOW_PORT` | Port to listen on | `8080` |
| `MLFLOW_WORKERS` | Number of worker processes | `4` |
| `MLFLOW_DEFAULT_ARTIFACT_ROOT` | Default artifact root for experiments | `mlflow-artifacts:/` |
| `MLFLOW_SERVE_ARTIFACTS` | Enable artifact serving proxy | `true` |
| `MLFLOW_ARTIFACTS_DESTINATION` | Where artifacts are stored | `/mlflow-data` |
| `MLFLOW_REGISTRY_STORE_URI` | Model registry database (optional) | Same as backend |

> [!NOTE]
> When `MLFLOW_SERVE_ARTIFACTS=true`, artifacts are proxied through MLflow. Set `MLFLOW_DEFAULT_ARTIFACT_ROOT=mlflow-artifacts:/` and configure `MLFLOW_ARTIFACTS_DESTINATION` to your actual storage (S3, Azure, GCS).

### OIDC Authentication (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_DISCOVERY_URL` | OIDC discovery endpoint URL | **Required** |
| `OIDC_PROVIDER_DISPLAY_NAME` | Login button text | `Sign in with OIDC` |
| `OIDC_SCOPE` | OAuth scopes (comma-separated) | `openid,profile,email,groups` |
| `OIDC_GROUPS_ATTRIBUTE` | Token attribute for groups | `groups` |
| `OIDC_REDIRECT_URI` | Callback URL (auto-detected if unset) | Auto |
| `OIDC_AUDIENCE` | JWT audience validation (recommended for production) | - |
| `OIDC_GROUP_DETECTION_PLUGIN` | Custom group detection plugin | - |

### Authorization (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_GROUP_NAME` | Allowed groups (comma-separated) | `mlflow-users` |
| `OIDC_ADMIN_GROUP_NAME` | Admin groups (comma-separated) | `mlflow-admins` |
| `DEFAULT_MLFLOW_PERMISSION` | Permission on resources nobody granted the user anything on. Anything but `NO_PERMISSIONS` opens them to every signed-in user | `NO_PERMISSIONS` |
| `PERMISSION_SOURCE_ORDER` | Permission resolution order | `user,group,regex,group-regex` |

**Permission Levels:** `NO_PERMISSIONS`, `READ`, `USE`, `EDIT`, `MANAGE`

### Security (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `TRUSTED_PROXIES` | Trusted proxy CIDR ranges (comma-separated) | Empty (trust all) |
| `AUTOMATIC_LOGIN_REDIRECT` | Auto-redirect to OIDC login | `false` |

### Feature Flags (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_GEN_AI_GATEWAY_ENABLED` | Enable AI Gateway permission management | `true` |
| `MLFLOW_ENABLE_WORKSPACES` | Enable multi-tenant workspace support (requires MLflow >=3.10) | `false` |

### Workspace Settings (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_WORKSPACE_DEFAULT_PERMISSION` | Permission for auto-detected workspaces | `NO_PERMISSIONS` |
| `OIDC_WORKSPACE_CLAIM_NAME` | OIDC token claim for workspace detection | `workspace` |
| `OIDC_WORKSPACE_DETECTION_PLUGIN` | Custom workspace detection plugin | - |
| `WORKSPACE_CACHE_MAX_SIZE` | Workspace cache max entries | `1024` |
| `WORKSPACE_CACHE_TTL_SECONDS` | Workspace cache TTL | `300` |

### Caching (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_JWKS_CACHE_TTL_SECONDS` | JWKS key set cache TTL | `300` |
| `PERMISSION_CACHE_TTL_SECONDS` | Permission resolution cache TTL | `30` |
| `CACHE_BACKEND` | Cache backend: `local` or `redis` | `local` |
| `CACHE_KEY_PREFIX` | Redis cache key prefix | `mlflow_oidc_auth:` |

> [!IMPORTANT]
> **Multi-replica deployments require Redis.** When `replicas > 1` or `hpa.enabled`, the chart
> enforces `CACHE_BACKEND=redis` and requires `CACHE_REDIS_URL` to be provided (via `secretRefs`,
> `secrets.externalSecretName`, `env`, or `config.data`). This ensures sessions and permission
> caches are consistent across pods. Any Redis-compatible server works (Valkey, Dragonfly, KeyDB).
> Installation will **fail** if Redis is not configured for multi-replica setups.

### UI Settings (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `EXTEND_MLFLOW_MENU` | Add OIDC auth menu items | `true` |
| `DEFAULT_LANDING_PAGE_IS_PERMISSIONS` | Permissions as landing page | `true` |
| `LOG_LEVEL` | Logging level | `INFO` |

### Database Migration (`config.data`)

| Parameter | Description | Default |
|-----------|-------------|---------|
| `OIDC_ALEMBIC_VERSION_TABLE` | Alembic version table name | `alembic_version` |

---

## Secrets Configuration

### Required Secret Keys

| Key | Description | Classification |
|-----|-------------|----------------|
| `SECRET_KEY` | Session signing key (must be same across replicas) | SECRET |
| `OIDC_CLIENT_ID` | OAuth client identifier | SENSITIVE |
| `OIDC_CLIENT_SECRET` | OAuth client secret | SECRET |
| `OIDC_USERS_DB_URI` | Auth database connection string | SENSITIVE |
| `MLFLOW_BACKEND_STORE_URI` | MLflow tracking database URI | SECRET |

### Optional Secret Keys

| Key | Description | When Needed |
|-----|-------------|-------------|
| `CACHE_REDIS_URL` | Redis connection URL | When `CACHE_BACKEND=redis` |
| `MLFLOW_WEBHOOK_SECRET_ENCRYPTION_KEY` | Fernet key for webhook secret encryption | When using webhooks with secrets |
| `CONFIG_VAULT_TOKEN` | HashiCorp Vault token | When using Vault provider |
| `CONFIG_VAULT_SECRET_ID` | Vault AppRole secret ID | When using Vault AppRole auth |

### Option 1: Secret Refs (Recommended)

Inject individual env vars from one or more Kubernetes Secrets using `valueFrom.secretKeyRef`. This is the most flexible approach and works with any external secret operator (External Secrets Operator, Sealed Secrets, etc.):

```yaml
secretRefs:
  SECRET_KEY:
    name: mlflow-oidc-secrets
    key: secret-key
  OIDC_CLIENT_ID:
    name: mlflow-oidc-secrets
    key: client-id
  OIDC_CLIENT_SECRET:
    name: mlflow-oidc-secrets
    key: client-secret
  OIDC_USERS_DB_URI:
    name: mlflow-db-credentials
    key: auth-db-uri
  MLFLOW_BACKEND_STORE_URI:
    name: mlflow-db-credentials
    key: tracking-db-uri
  CACHE_REDIS_URL:
    name: redis-credentials
    key: url
```

Each entry produces a `valueFrom.secretKeyRef` in the container spec. You can reference keys from different secrets, making it easy to compose credentials from multiple sources.

### Option 2: External Secret (Bulk Injection)

All keys from a single secret are injected as environment variables:

```yaml
secrets:
  externalSecretName: "mlflow-secrets"
  mountAsFiles:
    enabled: false
```

### Option 3: Kubernetes Secrets Provider (File Mount)

Secrets are mounted as files, using the native Kubernetes secrets provider:

```yaml
secrets:
  externalSecretName: "mlflow-secrets"
  mountAsFiles:
    enabled: true
    path: "/var/run/secrets/mlflow-oidc-auth"
```

This enables `CONFIG_K8S_SECRETS_ENABLED=true` and mounts secrets at the specified path.

---

## Example Secret Manifests

### Basic Secret

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: mlflow-secrets
type: Opaque
stringData:
  SECRET_KEY: "your-32-byte-hex-secret-key-here"
  OIDC_CLIENT_ID: "mlflow-client"
  OIDC_CLIENT_SECRET: "super-secret-client-secret"
  OIDC_USERS_DB_URI: "postgresql://mlflow:password@postgres:5432/mlflow_auth"
  MLFLOW_BACKEND_STORE_URI: "postgresql://mlflow:password@postgres:5432/mlflow"
```

### With External Secrets Operator

```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: mlflow-oidc-secrets
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: vault-backend
    kind: ClusterSecretStore
  target:
    name: mlflow-oidc-secrets
  data:
    - secretKey: secret-key
      remoteRef:
        key: mlflow/config
        property: secret_key
    - secretKey: client-id
      remoteRef:
        key: mlflow/oidc
        property: client_id
    - secretKey: client-secret
      remoteRef:
        key: mlflow/oidc
        property: client_secret
---
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: mlflow-db-credentials
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: vault-backend
    kind: ClusterSecretStore
  target:
    name: mlflow-db-credentials
  data:
    - secretKey: auth-db-uri
      remoteRef:
        key: mlflow/database
        property: auth_uri
    - secretKey: tracking-db-uri
      remoteRef:
        key: mlflow/database
        property: tracking_uri
```

Then reference them in values:

```yaml
secretRefs:
  SECRET_KEY:
    name: mlflow-oidc-secrets
    key: secret-key
  OIDC_CLIENT_ID:
    name: mlflow-oidc-secrets
    key: client-id
  OIDC_CLIENT_SECRET:
    name: mlflow-oidc-secrets
    key: client-secret
  OIDC_USERS_DB_URI:
    name: mlflow-db-credentials
    key: auth-db-uri
  MLFLOW_BACKEND_STORE_URI:
    name: mlflow-db-credentials
    key: tracking-db-uri
```

---

## Cloud Config Providers

The mlflow-oidc-auth plugin supports pluggable configuration providers. Enable them via environment variables in `config.data`:

### AWS Secrets Manager

```yaml
config:
  data:
    CONFIG_AWS_SECRETS_ENABLED: "true"
    CONFIG_AWS_SECRETS_NAME: "mlflow-oidc-auth"
    CONFIG_AWS_SECRETS_REGION: "us-east-1"

serviceAccount:
  create: true
  annotations:
    eks.amazonaws.com/role-arn: "arn:aws:iam::123456789:role/mlflow-role"
```

### Azure Key Vault

```yaml
config:
  data:
    CONFIG_AZURE_KEYVAULT_ENABLED: "true"
    CONFIG_AZURE_KEYVAULT_NAME: "my-keyvault"

serviceAccount:
  create: true
  annotations:
    azure.workload.identity/client-id: "00000000-0000-0000-0000-000000000000"
```

### HashiCorp Vault

```yaml
config:
  data:
    CONFIG_VAULT_ENABLED: "true"
    CONFIG_VAULT_ADDR: "https://vault.example.com"
    CONFIG_VAULT_PATH: "secret/data/mlflow"

# Inject Vault token from a secret
secretRefs:
  CONFIG_VAULT_TOKEN:
    name: vault-credentials
    key: token
```

---

## Artifact Storage Examples

### S3-Compatible Storage

```yaml
config:
  data:
    MLFLOW_DEFAULT_ARTIFACT_ROOT: "mlflow-artifacts:/"
    MLFLOW_SERVE_ARTIFACTS: "true"
    MLFLOW_ARTIFACTS_DESTINATION: "s3://my-bucket/mlruns"

# Ensure AWS credentials via:
# - Service account with IRSA
# - Environment variables
# - Instance profile
```

### Azure Blob Storage

```yaml
config:
  data:
    MLFLOW_DEFAULT_ARTIFACT_ROOT: "mlflow-artifacts:/"
    MLFLOW_SERVE_ARTIFACTS: "true"
    MLFLOW_ARTIFACTS_DESTINATION: "wasbs://container@storage.blob.core.windows.net/mlruns"
```

---

## Complete Example

```yaml
replicas: 2

image:
  registry: ghcr.io/mlflow-oidc
  name: mlflow-tracking-server
  # tag defaults to the immutable build this chart release ships

config:
  data:
    # MLflow Server
    MLFLOW_HOST: "0.0.0.0"
    MLFLOW_PORT: "8080"
    MLFLOW_WORKERS: "4"
    MLFLOW_DEFAULT_ARTIFACT_ROOT: "mlflow-artifacts:/"
    MLFLOW_SERVE_ARTIFACTS: "true"
    MLFLOW_ARTIFACTS_DESTINATION: "s3://mlflow-artifacts/runs"

    # OIDC Provider
    OIDC_DISCOVERY_URL: "https://login.microsoftonline.com/tenant-id/v2.0/.well-known/openid-configuration"
    OIDC_PROVIDER_DISPLAY_NAME: "Sign in with Microsoft"
    OIDC_SCOPE: "openid,profile,email"
    OIDC_GROUPS_ATTRIBUTE: "groups"
    OIDC_GROUP_DETECTION_PLUGIN: "mlflow_oidc_auth.plugins.group_detection_microsoft_entra_id"
    OIDC_AUDIENCE: "my-mlflow-client-id"

    # Authorization
    OIDC_GROUP_NAME: "mlflow-users,data-scientists"
    OIDC_ADMIN_GROUP_NAME: "mlflow-admins"
    DEFAULT_MLFLOW_PERMISSION: "NO_PERMISSIONS"

    # Security
    TRUSTED_PROXIES: "10.0.0.0/8,172.16.0.0/12"

    # Multi-replica caching
    CACHE_BACKEND: "redis"
    PERMISSION_CACHE_TTL_SECONDS: "30"

# Individual secret lookups from external secrets
secretRefs:
  SECRET_KEY:
    name: mlflow-oidc-secrets
    key: secret-key
  OIDC_CLIENT_ID:
    name: mlflow-oidc-secrets
    key: client-id
  OIDC_CLIENT_SECRET:
    name: mlflow-oidc-secrets
    key: client-secret
  OIDC_USERS_DB_URI:
    name: mlflow-db-credentials
    key: auth-db-uri
  MLFLOW_BACKEND_STORE_URI:
    name: mlflow-db-credentials
    key: tracking-db-uri
  CACHE_REDIS_URL:
    name: redis-credentials
    key: url

serviceAccount:
  create: true
  annotations:
    eks.amazonaws.com/role-arn: "arn:aws:iam::123456789:role/mlflow-s3-access"

healthCheck:
  enabled: true
  liveness:
    path: health/live
  readiness:
    path: health/ready
  startup:
    path: health/ready
```

## Database schema upgrades

A new MLflow version can change the tracking database schema, and the tracking server refuses to start on an outdated
schema. Every MLflow upgrade arrives as a new chart release (see [Image tags](#image-tags)), so enable the upgrade step
to have the chart run `mlflow db upgrade` in an init container before the server starts:

```yaml
dbUpgrade:
  enabled: true
```

- When the schema is already current it does nothing, and it creates the schema in an empty database, so it is safe on every pod start.
- It reads `MLFLOW_BACKEND_STORE_URI` from the same configuration as the server: `config.data`, `secrets.externalSecretName`,
  `secretRefs`, `env`, or a mounted secret file (`secrets.mountAsFiles`). A cloud config provider (Vault, AWS, Azure) cannot
  supply it to the init container: run `mlflow db upgrade` yourself in that case.
- During a rollout the old pods keep serving against the upgraded schema until they are replaced. Read MLflow's
  [migration notes](https://mlflow.org/docs/latest/self-hosting/migration/) for the versions you cross.
- **Several replicas:** each new pod runs the upgrade. When a rollout starts several pods at once, they can race on the same
  migration; a pod that loses retries its init container and then finds the schema current. MySQL does not run schema changes
  in a transaction, so with MySQL scale to one replica (or use `deploymentStrategy: Recreate`) for an MLflow upgrade.

## Init containers and sidecars

`initContainers` are rendered before the `db-upgrade` init container. An init container with `restartPolicy: Always` is a
Kubernetes [native sidecar](https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/) (Kubernetes 1.29+): it
starts before the tracking server and keeps running alongside it. For example, the Cloud SQL Auth Proxy for a Cloud SQL backend
store:

```yaml
initContainers:
  - name: cloud-sql-proxy
    image: gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.14.1
    restartPolicy: Always
    args:
      - --port=5432
      - --private-ip
      - my-project:europe-west1:mlflow-db
    securityContext:
      runAsNonRoot: true
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
```

with `MLFLOW_BACKEND_STORE_URI` (and `OIDC_USERS_DB_URI`) pointing at `postgresql://...@127.0.0.1:5432/...`. The proxy also
serves the `db-upgrade` init container, which runs after it.

## Security context

`securityContext` is the pod-level context. `containerSecurityContext` applies to the tracking server and `db-upgrade`
containers. It is not rendered unless set, and any field left unset falls back to the pod-level value, then to a secure default
(`allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`).

These values meet the Kubernetes [Restricted Pod Security Standard](https://kubernetes.io/docs/concepts/security/pod-security-standards/#restricted).
The image runs on a read-only root filesystem as long as `/tmp` and the local artifact directory are writable:

```yaml
securityContext:
  runAsUser: 1000
  runAsGroup: 1000
  fsGroup: 1000
  runAsNonRoot: true
  seccompProfile:
    type: RuntimeDefault

containerSecurityContext:
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities:
    drop: ["ALL"]

volumes:
  - name: tmp
    emptyDir: {}
  - name: artifacts            # or a PersistentVolumeClaim; not needed with an object store
    emptyDir: {}
volumeMounts:
  - name: tmp
    mountPath: /tmp
  - name: artifacts
    mountPath: /mlflow-data    # MLFLOW_ARTIFACTS_DESTINATION
```

## Kubernetes service-account authentication

Pods in the cluster can authenticate to MLflow with their projected service-account token, so automation needs no
stored MLflow credential: the kubelet issues and rotates the token, and nothing has to be copied into a Secret. The
plugin validates the token itself (no TokenReview call). Details:
[Kubernetes service accounts](https://github.com/mlflow-oidc/mlflow-oidc-auth/blob/main/docs/kubernetes-auth.md).

```yaml
serviceAccount:
  create: true            # the issuer-discovery role is bound to this account (keys.mode inCluster)

# kubernetesAuth adds a provider to AUTH_PROVIDERS, which replaces the one the flat OIDC_* settings define:
# list your sign-in provider here. Id "default" keeps OIDC_CLIENT_ID, OIDC_CLIENT_SECRET and existing identity bindings.
authProviders:
  - id: default
    type: oidc
    display_name: "Sign in with OIDC"
    discovery_url: "https://idp.example.com/.well-known/openid-configuration"
    issuer: "https://idp.example.com"
    audience: "my-mlflow-client-id"

kubernetesAuth:
  enabled: true
  audience: mlflow-api
  issuer: "https://kubernetes.default.svc.cluster.local"   # kubectl get --raw /.well-known/openid-configuration | jq -r .issuer
  namespaceAllowlist: [ml-training, ml-batch]
```

- **Who gets in:** a service account from a namespace on `namespaceAllowlist`. The list is checked on every request; a change to
  it (or to `authProviders`) rolls the tracking server's pods, so removing a namespace revokes it once they restart. It becomes `<name>.<namespace>@serviceaccount.cluster.local`, in group
  `k8s:<namespace>`, and is **never an administrator**. Grant permissions to the `k8s:<namespace>` group (or to the
  account) in the MLflow permissions UI or API.
- **Keys:** `keys.mode: inCluster` (default) fetches the cluster's signing keys with the tracking server's own token and
  binds it `system:service-account-issuer-discovery` (`kubernetesAuth.rbac.create`). Use `inline` (paste
  `kubectl get --raw /openid/v1/jwks`; you then own key rotation) or `discovery` (a managed cluster's public issuer
  URL) when MLflow cannot reach the API server.
- The chart refuses to render without `issuer`, `audience`, a non-empty `namespaceAllowlist`, or a sign-in provider in
  `authProviders`.
- `authProviders` is rendered into the ConfigMap, so the chart refuses secret fields in it (client secrets go in
  `secretRefs` as `OIDC_CLIENT_SECRET_<PROVIDER_ID>`). It also refuses `AUTH_PROVIDERS` in `config.data`, `env` or
  `secretRefs`. It can't see into `secrets.externalSecretName`, so keep an `AUTH_PROVIDERS` key out of that Secret:
  it would silently replace the registry.

A client pod requests a token for the same audience and hands it to the MLflow client, which sends
`MLFLOW_TRACKING_TOKEN` as a bearer token. Re-read the file for runs longer than `expirationSeconds`:

```yaml
spec:
  serviceAccountName: trainer           # in an allowed namespace
  containers:
    - name: train
      image: my-training-image
      env:
        - name: MLFLOW_TRACKING_URI
          value: http://mlflow-tracking-server.mlflow.svc:8080
      command: ["sh", "-c", "MLFLOW_TRACKING_TOKEN=$(cat /var/run/secrets/mlflow/token) exec python train.py"]
      volumeMounts:
        - name: mlflow-token
          mountPath: /var/run/secrets/mlflow
          readOnly: true
  volumes:
    - name: mlflow-token
      projected:
        sources:
          - serviceAccountToken:
              path: token
              audience: mlflow-api       # kubernetesAuth.audience
              expirationSeconds: 3600
```

Do not set `MLFLOW_TRACKING_USERNAME` and `MLFLOW_TRACKING_PASSWORD` in such a pod: the client then sends basic auth
and ignores the token.

## Scheduled trash cleanup

MLflow's trash keeps deleted experiments and runs until something deletes them permanently. With this plugin, use the
chart's CronJob instead of `mlflow gc`:

```yaml
trashCleanup:
  enabled: true
  schedule: "0 3 * * *"
  olderThan: "30d"          # only what has been in the trash longer than this
  sweepPermissions: true
```

Each run executes `mlflow-oidc-auth trash cleanup --older-than 30d` and then
`mlflow-oidc-auth trash sweep-permissions --apply`. Both use the image, ConfigMap, secrets, secret files and init
containers (a database proxy sidecar, say) of the tracking server.

- **Why not `mlflow gc`:** it deletes from MLflow's database directly and leaves this plugin's permission rows behind.
  On a store that reuses experiment ids (SQLite), such a row can attach to a new experiment. The plugin's cleanup removes
  the rows of the experiments it deletes, and the sweep removes rows left by earlier deletions.
- **No token, no admin account:** the commands run in-process with the database and artifact-store credentials the server
  already has. Nothing is sent over HTTP, and there is no MLflow credential to issue, store or rotate. Whoever can read the
  server's secrets could already do this.
- **Workspaces:** with workspaces on, every workspace is cleaned. The job always passes `--all-workspaces` and the plugin's own
  configuration decides, wherever `MLFLOW_ENABLE_WORKSPACES` comes from (`config.data`, `env`, a secret, a cloud secret store).
- **Failure:** the job fails when the cleanup or the sweep reports anything it could not delete; see the job's log (one JSON
  document per command). The sweep refuses to delete when the tracking store reads from a replica.
- **Storage:** the job pod can run on any node, so the artifact destination must be an object store or a
  ReadWriteMany volume; a ReadWriteOnce volume attached to the server's node is not supported.
- Needs an image with mlflow-oidc-auth 11.7.0 or later. The chart refuses to render when `image.tag` names an older plugin
  in the chart's own form (`<mlflow>-<plugin>-<date>`); any other tag (`<plugin>`, `latest`, a mirror's own tag) is not judged.
- The job's pods have their own labels, so the tracking server's Service never routes traffic to them.

## Image tags

The chart's `appVersion` is the mlflow-oidc-auth release it targets (currently `11.12.0`). Its default `image.tag` is one
immutable build of that release, `<mlflow>-<plugin>-<build date>`. The
[image repository](https://github.com/mlflow-oidc/mlflow-tracking-server-docker) publishes every build under three tags:

| Tag | Example | Moves? |
|---|---|---|
| MLflow, plugin and build date | `3.18.0-11.7.0-20261206` | Never. The chart's default. |
| plugin version | `11.7.0` | Yes, to each rebuild of that release (a new MLflow, a refreshed base image). |
| `latest` | `latest` | Yes, to every build. Not recommended. |

Because the default never moves, every node and every pod runs the same build. A moving tag would not give you that:
a node that has it cached keeps the old build while a new node pulls the new one, possibly with a different MLflow.
New builds (a new MLflow, a security rebuild of the base image) arrive as chart patch releases, and a new plugin
release arrives as a chart minor or major release. A scheduled workflow opens the pull request for each.

## Upgrading

### 4.x to 5.1.0

The default image moves from mlflow-oidc-auth 9.0.2 on MLflow 3.16.1 to mlflow-oidc-auth 11.7.0 on MLflow 3.18.0. The new
values (`authProviders`, `kubernetesAuth`, `trashCleanup`, `configmap.checksumEnabled`) are off unless you set them, so
existing templates and values render as before; what changes is the software they run. If you run `mlflow gc` from a
CronJob of your own, switch to `trashCleanup`. (5.0.0 was not published.)

- **Prompt access moves to prompt patterns (mlflow-oidc-auth 11.0).** MLflow prompt calls are authorized with *prompt*
  patterns instead of registered-model patterns. A user who reaches prompts only through a registered-model pattern loses
  that access: add the equivalent prompt patterns, for the user or their group, **before** upgrading. Non-admins can no longer
  set or delete the `mlflow.prompt.is_prompt` tag.
- **The MLflow database schema may need a migration.** MLflow 3.16.1 to 3.18.0 can add migrations, and the server refuses to
  start on an outdated schema. Enable `dbUpgrade.enabled`, or run `mlflow db upgrade` against `MLFLOW_BACKEND_STORE_URI`
  yourself, before the new pods start (see [Database schema upgrades](#database-schema-upgrades), including the note on
  several replicas). The plugin migrates its own database (`OIDC_USERS_DB_URI`) on start, as before.
- **Python 3.11 and SQLAlchemy 2.1 (mlflow-oidc-auth 10.0).** The image already provides both, and it ships both
  `psycopg` and `psycopg2-binary`, so an existing `postgresql://` URL keeps working. This only matters if you build your own
  image: a bare `postgresql://` URL with only psycopg2 installed needs `psycopg`, or the URL `postgresql+psycopg2://`.
- Read the plugin's release notes from
  [10.0.0](https://github.com/mlflow-oidc/mlflow-oidc-auth/releases/tag/v10.0.0) to
  [11.7.0](https://github.com/mlflow-oidc/mlflow-oidc-auth/releases/tag/v11.7.0) for the new, opt-in settings.

### 4.0.x to 4.1.0

Nothing to change: the new settings (`containerSecurityContext`, `securityContext.seccompProfile`, `initContainers`,
`dbUpgrade`) are off unless you set them, and a chart that sets none renders the same manifests as 4.0.x.

### 3.x to 4.0.0

- **mlflow-oidc-auth 9.0 has breaking changes.** Read the plugin's
  [upgrade checklist](https://github.com/mlflow-oidc/mlflow-oidc-auth/blob/main/docs/configuration.md) before upgrading, in particular:
  - it requires MLflow 3.16.0 or later, which the image provides;
  - with workspaces enabled, existing grants are assigned a workspace when the server starts;
  - every existing service account starts accepting only plugin-issued tokens until an administrator binds it to an identity provider.
- **`DEFAULT_MLFLOW_PERMISSION` now defaults to `NO_PERMISSIONS`** instead of `MANAGE`. Users only reach what they, or a group they belong to, have been granted.
  To keep the old behaviour, set `config.data.DEFAULT_MLFLOW_PERMISSION: "MANAGE"` explicitly. That gives every signed-in user `MANAGE` on everything nobody granted them anything on.
- **The default image exists again, and it is an immutable build.** Chart 3.0.0 defaulted to the tag `7.0.0`, which was never published. If you set `image.tag` to work around that, you can remove it.

## Signature validation

```bash
cosign verify ghcr.io/mlflow-oidc/helm/mlflow-tracking-server:<version> --certificate-identity="https://github.com/mlflow-oidc/helm/.github/workflows/release.yaml@refs/heads/main" --certificate-oidc-issuer "https://token.actions.githubusercontent.com"
```

---

## License

Apache 2.0
