# Architecture Decision Records

Each ADR records one decision, the alternatives considered, and why the
alternative was rejected. ADRs are immutable once accepted - a later decision
supersedes an earlier one with a new record rather than editing it.

Write a new ADR whenever a task makes a choice that a future maintainer would
otherwise have to reverse-engineer from the code.

| # | Decision | Status |
|---|---|---|
| [0001](0001-cut-cloud-and-commercial-scope.md) | Cut cloud runtimes and commercial surfaces | Accepted; scope partly superseded by ADR-0017 |
| [0002](0002-sqlite-persistence.md) | SQLite (pure Go) for persistence | Accepted |
| [0003](0003-durable-run-engine.md) | Durable run engine over scripts, not a K8s operator | Accepted |
| [0004](0004-lock-and-reject-concurrency.md) | Exclusive lock keys, reject conflicting runs | Accepted |
| [0005](0005-module-root-and-layering.md) | Module at repo root; service-layer architecture | Accepted |
| [0006](0006-api-conventions.md) | `/api/v2`, problem+json, cursor streaming | Accepted |
| [0007](0007-ui-stack.md) | React Router + TanStack Query + Tailwind + Radix | Accepted |
| [0008](0008-content-extensibility-seam.md) | Content paths and extension seam instead of a marketplace | Accepted |
| [0009](0009-content-validation-strategy.md) | JSON Schemas for authoring, Go loaders for validation | Accepted |
| [0010](0010-platform-values-single-source.md) | Platform values are the single source of truth; scenarios overlay or adopt | Accepted |
| [0011](0011-chart-pinning-and-repo-migration.md) | Pin every chart; migrate off the deprecated Grafana charts | Accepted |
| [0012](0012-alloy-as-trace-collector.md) | Grafana Alloy as the trace collector; Promtail retained for logs | Accepted |
| [0013](0013-remove-unversioned-api.md) | `/api/v2` is the only API; the unversioned alias is removed | Accepted |
| [0014](0014-workload-binding-and-app-contract.md) | Content binds to a workload, and apps meet a written contract | Accepted |
| [0015](0015-learner-facing-workload-binding.md) | Hand-run scripts take the workload binding as flags; dashboards select the app; hostnames come from the Ingress | Accepted |
| [0016](0016-hosted-labs-long-term.md) | Hosted labs are a long-term goal, built on the open-source lab | Accepted |
| [0017](0017-tracks-and-targets.md) | Labs grow beyond Kubernetes by track; targets are an engine concept; tool licence rule | Accepted |
| [0018](0018-gateway-api-beside-ingress.md) | Gateway API as its own category beside ingress; Envoy Gateway first | Accepted |
| [0019](0019-snowops-links.md) | `snowops://start/<fault>` links start a fault in the local lab after the learner confirms | Accepted |
| [0020](0020-mcp-server.md) | `labctl mcp` lets an assistant coach over MCP; it runs labctl commands and has no tool that fixes | Accepted |
| [0021](0021-object-storage-and-backup.md) | SeaweedFS as the lab's S3 store and Velero as its backup tool, each a platform category of its own | Proposed |

Template: `0000-template.md`.
