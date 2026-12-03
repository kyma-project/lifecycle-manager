# Module Development Guidelines

This document is the technical reference for Kyma module contributors. It covers how to build, configure, integrate, deliver, and operate a Kyma module.

## Context

Before you build a module, see [Module Design Guidelines: API Design](./16-module-design-guidelines.md#context) to understand the following processes and concepts:
- Kyma Lifecycle Manager (KLM) and how it installs and manages a module.
- A Kubernetes operator.
- Custom Resource Definition (CRD) and custom resources (CRs).
- ModuleTemplate and ModuleReleaseMeta as the main CRs used by KLM.
- Kyma dashboard (also known as Busola).

## Foundations

This section covers operator structure, CRD implementation, and status reporting requirements that apply to every Kyma module.

### Kubernetes Operator Development

A Kyma module is a Kubernetes operator. The operator pattern means your controller watches one or more CRs and reconciles the cluster state to match their specification (`.spec`).

Follow these principles when you structure your operator:

- One manager, one primary reconciler: Run a single `controller-runtime` manager per module. Add additional reconcilers for secondary resources only if necessary.
- Idempotent reconcile loops: Every reconcile call must produce the same result given the same inputs. Avoid side effects that depend on previous runs.
- Return errors, not panics: Return reconcile errors so `controller-runtime` can apply backoff and retry. Never call `panic` in a reconcile loop.
- Use Server-Side Apply: Patch owned resources using Server-Side Apply (SSA) rather than full updates. This avoids conflicts with other controllers and is consistent with how KLM's Manifest controller applies module resources.
- Limit role-based access control (RBAC) to what you own: Request only the permissions your operator needs. Use `+kubebuilder:rbac` markers to generate minimal role definitions.

### Module CRD Implementation

Define your module's primary CRD from Go types and let KLM and users work with its instances:

- Generate CRD manifests from your Go types using `controller-gen`. Do not edit the generated YAML by hand.
- Enable the status subresource in your CRD marker: `+kubebuilder:subresource:status`.
- Set default values using `+kubebuilder:default` markers rather than defaulting logic in the controller.
- Add printcolumn markers for `STATE` and `AGE` so `kubectl get` shows useful output at a glance.
- Expect the primary custom resource (CR), an instance of this CRD, to be created either by the user or by KLM (using `spec.data` in your ModuleTemplate, when `customResourcePolicy: CreateAndDelete` is set on the module entry in the Kyma CR).

### Module Status Best Practices

KLM aggregates your module's status into the Kyma CR. For this to work correctly:

- Always update `.status.state` at the end of every reconcile loop. Never leave it unset.
- Set `observedGeneration` on every condition to the current `.metadata.generation`. This lets consumers distinguish a stale status from a current one.
- Transition through `Processing` before `Ready`. Do not jump directly from an empty state to `Ready` on the first reconcile.
- On deletion, transition to `Deleting` before removing the finalizer.
- When a dependency is missing, set state to `Warning` (not `Error`) and describe the missing dependency in the condition message. Retry on a backoff interval.

## Configuration

This section covers namespace strategy and the labels and categories your operator must apply to its resources.

### Module Namespace

Decide early whether your module's components run in a dedicated namespace or in the user-provided namespace:

- Dedicated namespace: Use a fixed namespace name prefixed with `kyma-` (for example, `kyma-nats`). Create it as part of your module resources and make your operator own it.
- User namespace: Respect the namespace provided in the module CR and do not create additional namespaces.

> [!NOTE]
> The namespace for your module's default CR (defined in `spec.data` of the ModuleTemplate) is controlled by the `sync-namespace` flag in KLM. Do not hardcode a namespace there.

### Resource Labels and CRD Categories

Apply the following label to all resources managed by your operator. These labels are required for Busola discovery:

| Label | Value | Purpose |
|---|---|---|
| `app.kubernetes.io/name` | `<module-name>` | Standard Kubernetes resource identification |

> [!NOTE]
> KLM's Manifest controller automatically adds the `operator.kyma-project.io/managed-by: kyma` label to every resource it deploys to the Kyma runtime cluster and removes it when a module is unmanaged.

Add your CRD to the `kyma-module` category to make it discoverable using `kubectl get kyma-modules`:

  ```yaml
  # In your CRD marker
  # +kubebuilder:resource:categories=kyma-module
  ```

## Integrations

This section covers optional integrations your module can provide, and how to handle dependencies on other modules.

### Dependency Handling

If your module depends on another module or external service:

- Declare dependencies in `status`, not `spec`: Do not block installation on missing dependencies. Instead, install what you can and report the missing dependency as a `Warning` condition.
- Check using API, not operator presence: Detect a dependency by querying its API (for example, checking for a CRD or a Service endpoint) rather than checking whether another operator's Pod is running.
- Requeue on missing dependency: Return a `ctrl.Result{RequeueAfter: ...}` when a dependency is absent. Do not return an error that triggers immediate exponential backoff.

Example condition for a missing dependency:

```yaml
type: BackendAvailable
status: "False"
reason: NATSNotFound
message: "NATS service not found in kyma-nats namespace. Install the NATS module."
```

### Kyma Dashboard

> [!NOTE]
> Kyma dashboard (Busola) integration is optional. It is recommended for modules that expose user-facing configuration, but not required for infrastructure or backend-only modules.

To surface your module in Kyma dashboard (Busola), provide a UI extension:

- Create a `ConfigMap` with the `busola.io/extension: resource` label in your module's namespace.
- Define the resource list view, detail view, and form schema in the ConfigMap.
- Ship the ConfigMap as part of your module's installation resources so it is applied by the Manifest controller.

For more information, see [Creating Your Module User Interface](https://pages.github.tools.sap/kyma/documentation/modularization/13-kyma-dashboard.html). For the full ConfigMap schema, see [Busola extensibility docs](https://github.com/kyma-project/busola/tree/main/docs/extensibility).

### Monitoring Dashboard

> [!NOTE]
> A Grafana dashboard is optional, but strongly recommended for modules running persistent workloads or exposing infrastructure components.

Provide a Grafana dashboard for your module's key metrics:

- Package the dashboard as a `ConfigMap` with the label `grafana_dashboard: "1"` in the `kyma-system` namespace.
- Include at minimum: reconcile loop duration, error rate, and queue depth.
- Ship the ConfigMap as part of your module's installation resources.

## Delivery

This section covers versioning, image publishing, and concurrency requirements for releasing your module.

### Semantic Versioning

All module releases must follow [Semantic Versioning](https://semver.org):

- Increment **patch** for bug fixes that do not change behavior.
- Increment **minor** for backwards-compatible new features or configuration options.
- Increment **major** for breaking changes to the CRD API or module behavior.
- Never retag or rerelease an existing version. Always cut a new version.

Pre-release versions (`0.x.y`) are acceptable during early development. Promote to `1.0.0` once the module API is stable.

### Multi-Architecture Images

Build and publish container images for all architectures required by your target clusters:

- Build for `linux/amd64` and `linux/arm64` at minimum.
- Use Docker Buildx or equivalent to produce multi-arch manifests.
- Reference the multi-arch manifest digest (not a tag) in your ModuleTemplate descriptor to ensure reproducible deployments.

### Worker Pools

If your operator processes many resources concurrently, configure worker pools explicitly rather than relying on default concurrency:

- Set `MaxConcurrentReconciles` per reconciler based on expected load.
- Expose concurrency as a command-line flag so it can be tuned at deployment time without rebuilding the image.
- Avoid unbounded goroutine spawning inside the reconcile loop.

## Day 2 Operations

This section covers how to manage breaking changes and what logging standards your module must follow in production.

### Breaking Changes

When a new version introduces breaking changes to your CRD API:

- Follow the three-phase upgrade process from the [Upgrading Kyma Control Plane Resources API](https://github.com/kyma-project/lifecycle-manager/blob/main/docs/contributor/13-api-upgrade-guide.md): introduce the new version alongside the old, migrate storage, then remove the old version.
- Set `spec.requiresDowntime: true` in your ModuleTemplate if the upgrade cannot be performed without a maintenance window.
- Communicate breaking changes in release notes with a clear migration path.

### Structured JSON Logging

All log output must be structured JSON with the following mandatory fields:

| Field | Type | Description |
|---|---|---|
| `level` | string | Log level in uppercase: `DEBUG`, `INFO`, `WARN`, `ERROR` |
| `date` | string | RFC3339 timestamp with nanosecond precision |
| `msg` | string | Human-readable message |
| `caller` | string | Source file and line that emitted the log |
| `context` | object | Reconcile metadata, including `controller`, `controllerKind`, and the reconciled resource keyed by its kind with its `name` and `namespace` |

Use `controller-runtime`'s logger (backed by `zap`) inside a reconcile loop through `log.FromContext(ctx)`. It emits JSON and automatically adds the `controller` and `controllerKind` fields and the reconciled resource (keyed by its kind) under the `context` object. Do not use `fmt.Println` or the standard library `log` package.

## Related Information

- [Module Design Guidelines: API Design](./16-module-design-guidelines.md)
- [Lifecycle Manager architecture](./01-architecture.md)
- [Lifecycle Manager controllers](./02-controllers.md)
- [Manifest Custom Resource](./resources/02-manifest.md)
- [Upgrading Kyma Control Plane Resources API](./13-api-upgrade-guide.md)
- [The Busola extensibility documentation](https://github.com/kyma-project/busola/tree/main/docs/extensibility)
- [The official controller-runtime documentation](https://pkg.go.dev/sigs.k8s.io/controller-runtime)