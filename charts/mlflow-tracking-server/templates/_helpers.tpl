{{/*
  Validation: require Redis when running multiple replicas.

  When replicas > 1 or HPA is enabled, mlflow-oidc-auth requires a shared
  cache backend (Redis) so that sessions and permission caches are consistent
  across pods.

  Rules:
  1. CACHE_BACKEND must be "redis" in config.data.
  2. CACHE_REDIS_URL must be supplied through at least one of:
     - config.data.CACHE_REDIS_URL
     - secretRefs.CACHE_REDIS_URL
     - env (a list entry with name CACHE_REDIS_URL)
     - secrets.externalSecretName (we trust the external secret contains it)
*/}}
{{- define "application.validateRedis" -}}
{{- $multiReplica := false -}}
{{- if gt (int (default 1 .Values.replicas)) 1 -}}
  {{- $multiReplica = true -}}
{{- end -}}
{{- $hpa := default (dict) .Values.hpa -}}
{{- if $hpa.enabled -}}
  {{- $multiReplica = true -}}
{{- end -}}

{{- if $multiReplica -}}
  {{- $configData := default (dict) .Values.config.data -}}

  {{/* 1. CACHE_BACKEND must be "redis" */}}
  {{- if ne (default "" (index $configData "CACHE_BACKEND")) "redis" -}}
    {{- fail "Multi-replica deployment detected (replicas > 1 or HPA enabled). Set config.data.CACHE_BACKEND to \"redis\" so that sessions and caches are shared across pods." -}}
  {{- end -}}

  {{/* 2. CACHE_REDIS_URL must be reachable through some path */}}
  {{- $secrets := default (dict) .Values.secrets -}}
  {{- $hasRedisURL := false -}}

  {{/* Check config.data */}}
  {{- if index $configData "CACHE_REDIS_URL" -}}
    {{- $hasRedisURL = true -}}
  {{- end -}}

  {{/* Check secretRefs */}}
  {{- $secretRefs := default (dict) .Values.secretRefs -}}
  {{- if index $secretRefs "CACHE_REDIS_URL" -}}
    {{- $hasRedisURL = true -}}
  {{- end -}}

  {{/* Check env list */}}
  {{- range (default (list) .Values.env) -}}
    {{- if eq (default "" .name) "CACHE_REDIS_URL" -}}
      {{- $hasRedisURL = true -}}
    {{- end -}}
  {{- end -}}

  {{/* If externalSecretName is set, trust it contains the URL */}}
  {{- if $secrets.externalSecretName -}}
    {{- $hasRedisURL = true -}}
  {{- end -}}

  {{- if not $hasRedisURL -}}
    {{- fail "Multi-replica deployment with CACHE_BACKEND=redis requires CACHE_REDIS_URL. Provide it via config.data.CACHE_REDIS_URL, secretRefs.CACHE_REDIS_URL, an env entry, or include it in your secrets.externalSecretName secret." -}}
  {{- end -}}
{{- end -}}
{{- end -}}

{{/*
  The image reference, shared by the app container and the db-upgrade init container.
*/}}
{{- define "application.image" -}}
{{ default "ghcr.io/mlflow-oidc" .Values.image.registry }}/{{ .Values.image.name }}:{{ .Values.image.tag | default (include "common.chart.appVersion" .) }}
{{- end -}}

{{/*
  envFrom and env for the containers this chart renders itself (the app container when
  secrets.externalSecretName is set, and the db-upgrade init container), so both see the same
  configuration as the tracking server.
*/}}
{{- define "application.envFrom" -}}
{{- $secrets := default (dict) .Values.secrets -}}
{{- $mountAsFiles := default (dict) $secrets.mountAsFiles -}}
envFrom:
  - configMapRef:
      name: {{ template "common.fullname" . }}
  {{- if and $secrets.externalSecretName (not $mountAsFiles.enabled) }}
  - secretRef:
      name: {{ $secrets.externalSecretName }}
  {{- end }}
  {{ include "common.envvar.shared.configs" . | indent 2 }}
  {{ include "common.envvar.shared.secrets" . | indent 2 }}
{{- end -}}

{{- define "application.env" -}}
{{- $secrets := default (dict) .Values.secrets -}}
{{- $mountAsFiles := default (dict) $secrets.mountAsFiles -}}
{{- $filesMode := and $secrets.externalSecretName $mountAsFiles.enabled -}}
{{- if or $filesMode .Values.env .Values.secretRefs }}
env:
  {{- if $filesMode }}
  - name: CONFIG_K8S_SECRETS_ENABLED
    value: "true"
  - name: CONFIG_K8S_SECRETS_PATH
    value: {{ $mountAsFiles.path | default "/var/run/secrets/mlflow-oidc-auth" | quote }}
  {{- end }}
  {{- with .Values.env }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
  {{- range $envName, $ref := .Values.secretRefs }}
  - name: {{ $envName }}
    valueFrom:
      secretKeyRef:
        name: {{ $ref.name }}
        key: {{ $ref.key }}
  {{- end }}
{{- end }}
{{- end -}}

{{/*
  volumeMounts for the containers this chart renders itself: the secret files (mountAsFiles)
  and .Values.volumeMounts (e.g. a writable /tmp when the root filesystem is read-only).
*/}}
{{- define "application.volumeMounts" -}}
{{- $secrets := default (dict) .Values.secrets -}}
{{- $mountAsFiles := default (dict) $secrets.mountAsFiles -}}
{{- $filesMode := and $secrets.externalSecretName $mountAsFiles.enabled -}}
{{- if or $filesMode .Values.volumeMounts }}
volumeMounts:
  {{- if $filesMode }}
  - name: mlflow-secrets
    mountPath: {{ $mountAsFiles.path | default "/var/run/secrets/mlflow-oidc-auth" }}
    readOnly: true
  {{- end }}
  {{- with .Values.volumeMounts }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
{{- end }}
{{- end -}}

{{/*
  The identity provider registry, as the JSON array mlflow-oidc-auth reads from AUTH_PROVIDERS:
  .Values.authProviders as given, plus the Kubernetes service-account provider when
  kubernetesAuth.enabled. Renders nothing when there is neither, so the flat OIDC_* settings keep
  defining the single "default" provider exactly as before.
*/}}
{{- define "application.authProviders" -}}
{{- $k := default (dict) .Values.kubernetesAuth -}}
{{- $providers := list -}}
{{- $ids := list -}}
{{- $interactive := false -}}
{{- range $i, $p := (default (list) .Values.authProviders) -}}
  {{- if not (kindIs "map" $p) -}}
    {{- fail (printf "authProviders[%d] must be an object (a provider registry entry)" $i) -}}
  {{- end -}}
  {{- if not $p.id -}}
    {{- fail (printf "authProviders[%d] needs an id" $i) -}}
  {{- end -}}
  {{- if has $p.id $ids -}}
    {{- fail (printf "authProviders: the id %q is used twice" $p.id) -}}
  {{- end -}}
  {{- if has (toString $p.id) (list "internal" "kubernetes") -}}
    {{- fail (printf "authProviders: the id %q is reserved by mlflow-oidc-auth" $p.id) -}}
  {{- end -}}
  {{- /* The registry is rendered into a ConfigMap, readable by anyone who can read the namespace's ConfigMaps. */ -}}
  {{- range $field, $_ := $p -}}
    {{- if or (regexMatch "(?i)(secret|password)" $field) (eq $field "sp_private_key") -}}
      {{- fail (printf "authProviders[%d].%s: secrets never go into authProviders, which is rendered into a ConfigMap. Use secretRefs (OIDC_CLIENT_SECRET_<PROVIDER_ID>) or, for a SAML key, sp_private_key_file" $i $field) -}}
    {{- end -}}
  {{- end -}}
  {{- $ids = append $ids $p.id -}}
  {{- if and (has (default "oidc" $p.type) (list "oidc" "saml")) (not (and (hasKey $p "interactive") (eq (toString $p.interactive) "false"))) -}}
    {{- $interactive = true -}}
  {{- end -}}
  {{- $providers = append $providers $p -}}
{{- end -}}
{{- if $k.enabled -}}
  {{- $id := default "cluster" $k.providerId -}}
  {{- if has (lower $id) (list "internal" "kubernetes" "default") -}}
    {{- fail (printf "kubernetesAuth.providerId %q is reserved: internal and kubernetes by the plugin, default for the sign-in provider. Use another id, e.g. \"cluster\"" $id) -}}
  {{- end -}}
  {{- if has $id $ids -}}
    {{- fail (printf "kubernetesAuth.providerId %q is also an id in authProviders" $id) -}}
  {{- end -}}
  {{- if not $interactive -}}
    {{- fail "kubernetesAuth.enabled sets AUTH_PROVIDERS, which replaces the provider the flat OIDC_* settings define. Add your sign-in provider to authProviders, with id \"default\" for the one OIDC_* described (it keeps OIDC_CLIENT_ID, OIDC_CLIENT_SECRET and existing identity bindings): see the README's Kubernetes service-account authentication" -}}
  {{- end -}}
  {{- if not $k.audience -}}
    {{- fail "kubernetesAuth.audience is required: the audience pods request for their projected token (an unpinned audience would accept any pod's token minted for another service)" -}}
  {{- end -}}
  {{- if not $k.issuer -}}
    {{- fail "kubernetesAuth.issuer is required: the cluster's service-account issuer (kubectl get --raw /.well-known/openid-configuration | jq -r .issuer)" -}}
  {{- end -}}
  {{- if not $k.namespaceAllowlist -}}
    {{- fail "kubernetesAuth.namespaceAllowlist must name at least one namespace: it is the whole authorization decision for cluster tokens, and an empty list admits nobody" -}}
  {{- end -}}
  {{- $keys := default (dict) $k.keys -}}
  {{- $mode := default "inCluster" $keys.mode -}}
  {{- $entry := dict "id" $id "type" "k8s" "display_name" (default "Kubernetes" $k.displayName) "audience" $k.audience "issuer" $k.issuer "namespace_allowlist" $k.namespaceAllowlist -}}
  {{- if eq $mode "inCluster" -}}
    {{- $jwksUri := default "https://kubernetes.default.svc/openid/v1/jwks" $keys.jwksUri -}}
    {{- /* in_cluster sends the tracking server's own service-account token with the key fetch: only to the API server. */ -}}
    {{- if not (regexMatch "^https://kubernetes\\.default\\.svc(\\.cluster\\.local)?(:443)?/" $jwksUri) -}}
      {{- fail (printf "kubernetesAuth.keys.jwksUri %q: with keys.mode inCluster the server's own token is sent with the key fetch, so it must be the in-cluster API server (https://kubernetes.default.svc/...). For a public issuer use keys.mode discovery" $jwksUri) -}}
    {{- end -}}
    {{- $_ := set $entry "jwks_uri" $jwksUri -}}
    {{- $_ := set $entry "in_cluster" true -}}
  {{- else if eq $mode "inline" -}}
    {{- if not $keys.jwksInline -}}
      {{- fail "kubernetesAuth.keys.jwksInline is required with keys.mode inline (kubectl get --raw /openid/v1/jwks)" -}}
    {{- end -}}
    {{- $_ := set $entry "jwks_inline" $keys.jwksInline -}}
  {{- else if eq $mode "discovery" -}}
    {{- if not $keys.discoveryUrl -}}
      {{- fail "kubernetesAuth.keys.discoveryUrl is required with keys.mode discovery" -}}
    {{- end -}}
    {{- $_ := set $entry "discovery_url" $keys.discoveryUrl -}}
  {{- else -}}
    {{- fail (printf "kubernetesAuth.keys.mode must be inCluster, inline or discovery, not %q" $mode) -}}
  {{- end -}}
  {{- with $keys.caBundlePath -}}
    {{- $_ := set $entry "ca_bundle_path" . -}}
  {{- end -}}
  {{- $providers = append $providers $entry -}}
{{- end -}}
{{- if $providers -}}
{{- toJson $providers -}}
{{- end -}}
{{- end -}}
