# Module Design Guidelines: API Design

This document covers the API design principles for Kyma modules. It applies to both community and managed modules. For development guidance, see [Module Development Guidelines](./17-module-development-guidelines.md).

## Context

As a Kyma module team, you define your module's primary CustomResourceDefinition (CRD). Kyma Lifecycle Manager (KLM) or module users create a custom resource (CR) from that CRD to configure your module. Design this API surface before you write any code.

Before you design a module, understand how KLM installs and manages it. KLM is a meta-operator that runs in the Kyma Control Plane (KCP) and manages modules across many runtime clusters. KLM deploys your module to each runtime cluster - your module does not run alongside KLM — and tracks its lifecycle.

A module consists of the following elements:

- An operator: A Kubernetes operator you write (a Deployment or StatefulSet) that watches your module's CR and reconciles the workload.
- A module CR: an instance of the CRD you define that holds the module's desired configuration.

You describe your module to KLM through two control-plane resources:

- ModuleTemplate CR: Defines your module in a specific version. It references your manager, the resources to install, and an optional default CR. It is backed by an [Open Component Model](https://ocm.software/) (OCM) descriptor that points to your published images and manifests.
- ModuleReleaseMeta CR: Maps release channels (for example, regular or fast) to specific module versions so that users can subscribe to a channel rather than pin a version.

The module lifecycle works as follows:

1. A user enables your module in the Kyma CR, choosing a channel.
2. KLM resolves the ModuleReleaseMeta and ModuleTemplate to a concrete version.
3. KLM creates a Manifest CR that represents your module's resources in the target runtime cluster.
4. The Manifest controller applies those resources to the runtime cluster using Server-Side Apply, including your manager and, optionally, the default CR.
5. Your manager reconciles the module CR and reports status on it.
6. KLM aggregates your module's status back into the Kyma CR.

This contract shapes the rest of this document: your operator must report status in the way KLM expects, apply the labels KLM relies on, and be delivered as a ModuleTemplate that KLM can resolve.

Users interact with your module either in the terminal with kubectl or in Kyma dashboard (also known as Busola).

## Your Module's CRD

The following sections cover how to design the CRD from which Kyma Lifecycle Manager (KLM) or module users create a CR to configure your module. 

### Name and Group

Use a consistent API group across all CRDs in your module:

```
<resource>.operator.kyma-project.io
```

For example: `nats.operator.kyma-project.io`. Busola and KLM tooling use this group to identify Kyma-managed resources.

### One Primary CRD per Module

Each module must expose a single primary CRD that represents the module's desired state API. Avoid splitting configuration across multiple top-level CRDs unless the concepts are genuinely independent.

### Specification Design

A Kubernetes CRD specification defines a custom, API resource type.

Follow standard Kubernetes API conventions:

- Declarative, not imperative: `.spec` describes desired state, not actions. Use nouns, not verbs, for field names.
- Optional fields with defaults: Make `.spec` fields optional where possible and document their defaults explicitly.
- Avoid nested required fields: Deeply nested required fields make the API hard to evolve without breaking changes.
- Use enums for constrained values: When a field has a fixed set of valid values, define them as an enum in the CRD schema.

### Status Design

Your module CRD must implement a `.status` subresource. KLM and Busola rely on it to surface module health to users.

Required fields:

| Field | Type | Purpose |
|---|---|---|
| `.status.state` | `enum` | Overall module state. See [State Values](#state-values). |
| `.status.conditions` | `[]metav1.Condition` | Granular reconciliation status |

**State Values**

Use the standard Kyma state vocabulary:

| State | Meaning |
|---|---|
| `Ready` | The module is fully reconciled and operational. |
| `Processing` | The module is being installed, updated, or reconciled. |
| `Warning` | The module is operational but requires attention. |
| `Error` | Reconciliation failed. The operator is retrying. |
| `Deleting` | The module teardown is in progress. |

**Conditions**

Use `metav1.Condition` (from `k8s.io/apimachinery`) for all conditions. Each condition must have the following parameters:

- **type**: a descriptive name in PascalCase (for example, `BackendAvailable`)
- **status**: `True`, `False`, or `Unknown`
- **reason**: a single PascalCase word (for example, `DeploymentNotReady`)
- **message**: a human-readable sentence explaining the current state
- **observedGeneration**: a measure to prevent stale condition reads

Define at least one condition that reflects installation readiness. KLM uses `.spec.manager` in your ModuleTemplate to determine readiness independently, but conditions give users granular visibility.

### Versioning

- Start with `v1alpha1` during development. Promote to `v1beta1` once the API is stable enough for broader use.
- Never remove or rename fields in a released version. Add new fields, deprecate old ones.
- Use `+kubebuilder:deprecatedversion` and `+kubebuilder:storageversion` markers to manage version lifecycle.
- Follow the three-phase API upgrade process: introduce a new version alongside the old version, migrate storage, and then remove the old version.

### Labels and Annotations

Apply the following label to your primary CRD to enable KLM synchronization and Busola discovery:

```yaml
operator.kyma-project.io/sync: "true"
```

Use these labels to control module visibility in release channels:

| Label | Effect |
|---|---|
| `operator.kyma-project.io/internal: "true"` | Visible only in internal channel |
| `operator.kyma-project.io/beta: "true"` | Visible only in beta and internal channels |

### Finalizers

Register a finalizer on your primary CR to control teardown order:

```
<module-name>.operator.kyma-project.io/finalizer
```

Remove the finalizer only after you clean up all owned resources. This prevents dangling resources when a module is uninstalled.

## API Stability Checklist

Before you publish your module API, verify the following criteria:

- [ ] Single primary CRD with a consistent API group exists.
- [ ] `.spec` fields are optional with documented defaults where possible.
- [ ] `.status.state` uses the standard Kyma state vocabulary.
- [ ] `.status.conditions` uses `metav1.Condition` with `observedGeneration`.
- [ ] At least one condition reflects installation readiness.
- [ ] Finalizer registered on the primary CR.
- [ ] `operator.kyma-project.io/sync: "true"` label on the CRD.
- [ ] API version follows `v1alpha1` → `v1beta1` → `v1` progression.

## Related Information

- [Kyma Custom Resource](./resources/01-kyma.md)
- [Upgrading Kyma Control Plane Resources API](./13-api-upgrade-guide.md)
- [Kubernetes API Conventions](https://github.com/kubernetes/community/blob/master/contributors/devel/sig-architecture/api-conventions.md)