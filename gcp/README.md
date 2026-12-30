# GCP install stack template

This is a Terraform module for provisioning Nuon install stacks in GCP. It is meant to be applied by a customer against their own GCP project. It provisions a dedicated VPC network and a Compute Engine instance to host the Nuon runner. The runner polls the Nuon control plane for jobs and executes them locally by impersonating scoped service accounts.

For more information about Nuon stack templates, see the [Stack templates](../docs/stack-templates.md) doc.

For more information about the Nuon runner, see the [The Nuon runner](../docs/the-nuon-runner.md) doc.

## Architecture

![GCP install stack architecture](docs/architecture.svg)

## Resources

- **APIs** (`services.tf`) – Enables the project services the stack and its workloads need (Compute, IAM, Secret Manager, GKE, Cloud DNS, Artifact Registry, Cloud SQL, Storage, and more); none are disabled on destroy.
- **VPC & subnets** (`network.tf`) – A dedicated custom-mode VPC with regional public, private, and runner subnets (all with Private Google Access enabled), a Cloud Router, and a Cloud NAT covering all subnets for outbound internet access. VPC flow logs on the three subnets are off unless `subnet_flow_logs` is set.
- **Firewall rules** (`network.tf`) – All TCP/UDP/ICMP traffic allowed from `10.128.0.0/16` (a superset of the three subnets); all egress allowed to `0.0.0.0/0`. Telemetry ingress (`telemetry.tf`) adds TCP 4318 to the runner from `telemetry_ingress_source_ranges` and Google health checks. No inbound-from-internet rule exists.
- **Runner** (`runner.tf`) – An instance template + single-instance managed instance group (first zone in `gcp_region`, proactive replace on update) running Ubuntu 24.04 on an `e2-standard-4` (configurable via `runner_machine_type`) with a 30 GB pd-balanced boot disk and no external IP. The instance runs as the runner service account with `cloud-platform` scope. The startup script passes the runner its configuration as environment variables; the same values are mirrored in instance metadata for identity verification (see [Authentication](#authentication)). Set `runner_enabled = false` to skip these resources.
- **IAM** (`iam.tf`) –
  - **Runner service account** with a custom role granting `compute.instances.get`, so the control plane can verify the instance's identity during runner auth. The runner holds no standing workload permissions itself.
  - **Operation service accounts**, each granting the runner `roles/iam.serviceAccountTokenCreator` so it can impersonate them per-job. Permissions come from custom roles (one per named policy, a map of permission strings) and/or a predefined role (e.g. `roles/editor`). Each is created only if the customer allows:
    - **provision** – used by provision workflows and secret syncs
    - **maintenance** – used by everything else (the default)
    - **deprovision** – used by deprovision workflows
  - **Break-glass service accounts** – optional, created from a map keyed by role name and gated by `enabled = true`.
  - **Custom service accounts** – optional app-operation roles, same shape and gating as break-glass roles.
  - **Workload identity service accounts** – optional service accounts for workloads running in the install (for example a pod bound through GKE Workload Identity), set in `workload_identities` from a local vars file. Same shape as custom roles, enabled by default, but the runner gets no `serviceAccountTokenCreator` grant on them, so no job can impersonate them. They are reported in phone home as `workload_identities` (name → `email`, `unique_id`) instead of `custom_sa_emails`. A key in `workload_identities` takes precedence over the same key in `custom_roles`, and keeps the same service account and roles; only the runner's grant is removed.
  - **GKE node pool service account** – a least-privilege SA for GKE nodes (logging, monitoring, Artifact Registry read), created by default; pass `gke_node_pool_sa_email` to use an existing one instead, or set `has_gke_node_pool = false` to skip it.
- **Secrets** (`secrets.tf`) – Secret Manager entries named `<install-id>-<name>` for auto-generated secrets (63-char random values) and customer-provided secrets, plus an **empty** `<install-id>-telemetry-export-config` secret whose value the customer uploads out-of-band (see [Telemetry export](../docs/the-nuon-runner.md#telemetry-export-optional)).
- **Custom stacks** (`custom_stacks.tf`) – Instantiates supported curated modules selected by the app config. Module parameters are validated before apply, and outputs are reported under `custom_nested_stacks.<name>.outputs`.
- **Phone home** (`phone_home.tf`) – A `local-exec` provisioner that POSTs provisioning results (outputs, install inputs) back to Nuon on every apply.

> [!NOTE]
> Because service account IDs are capped at 30 characters and don't support labels, the break-glass and custom SAs are named by a deterministic hash of the install ID and role name; the legible role name lives in the SA's display name and description.

## Custom stack catalog

| Module            | Parameters                                               | Outputs                                   |
| ----------------- | -------------------------------------------------------- | ----------------------------------------- |
| `bucket`          | `location`, `force_destroy`, `versioning`                | `name`, `url`, `self_link`                |
| `cloudsql`        | `tier`, `database_version`, `disk_size`, `db_name`, `db_user`, `deletion_protection`, `availability_type` | `DBEndpoint`, `DBPort`, `DBUser`, `DBName`, `connection_name`, `instance_name` |
| `dns`             | `dns_name`, `visibility`, `description`, `force_destroy` | `name`, `name_servers`, `managed_zone_id` |
| `kms`             | `location`, `rotation_period`                            | `id`, `key_ring`, `name`                  |
| `service_account` | `display_name`, `description`                            | `email`, `unique_id`, `name`              |

An empty `custom_stacks` map is an explicit no-op and creates no curated-module resources. Private DNS zones attach to this stack's VPC automatically.

Cloud SQL instances use private IP only. When at least one `cloudsql` stack is configured, the root module creates one private service access connection for the install VPC. The database password is read from the install's `db_password` Secret Manager secret (auto-generated or customer-provided) and is never a stack parameter or module output. The default `DBName` is `postgres`, which Cloud SQL already creates with the instance; a `google_sql_database` resource is added only when `db_name` is a different non-empty value.

Cloud KMS key rings and keys cannot be deleted from GCP. The `kms` module uses a state-backed random suffix so destroying and re-applying the stack does not fail because a retained name already exists. Previously created KMS resources remain in the project, and their output IDs are not stable across destroy and re-apply.

## Network topology

| Network        | CIDR            | Scope    | Notes                                          |
| -------------- | --------------- | -------- | ---------------------------------------------- |
| VPC            | custom mode     | global   | no auto-created subnets                        |
| Public subnet  | `10.128.0.0/24` | regional | for internet-facing resources (load balancers) |
| Private subnet | `10.128.1.0/24` | regional | for workload infra (e.g. GKE)                  |
| Runner subnet  | `10.128.2.0/24` | regional | hosts the runner instance                      |

- Unlike AWS, GCP subnets are **regional**, so there is one subnet per tier rather than one per availability zone. Zonal redundancy comes from GCP's regional fabric, not from subnet layout.
- A single **Cloud NAT** (auto-allocated IPs) attached to the Cloud Router provides outbound internet access for **all** subnets — there is no public/private routing split; "public" vs "private" is a naming convention consumed by downstream components.
- All subnets have **Private Google Access** enabled, so instances without external IPs can still reach Google APIs (Secret Manager, Compute, Artifact Registry) directly.
- The runner requires no inbound connectivity; for the outbound destinations it must reach, see [The Nuon runner → Network requirements](../docs/the-nuon-runner.md#network-requirements).

## Private telemetry ingress

A private OTLP/HTTP load balancer on port 4318 is created by default when `runner_enabled = true`. Set `enable_telemetry_ingress = false` to opt out. Nuon's install telemetry setting must also be enabled for collection.

Clients must be in the same region. The firewall accepts them from `telemetry_ingress_source_ranges` (`10.0.0.0/8` by default), which covers GKE Pods: their traffic keeps its Pod IP, and GKE assigns Pod ranges from `10.0.0.0/8` outside the stack subnets. To narrow it, set the variable to the cluster's Pod range; the stack subnets stay allowed. Set it too if your Pod range is outside `10.0.0.0/8`.

The endpoint uses plaintext HTTP without authentication, so any workload in an allowed range can send to it.

Read the URL with `terraform output -raw telemetry_endpoint`, or reference it in components:

```toml
OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
OTEL_EXPORTER_OTLP_ENDPOINT = "{{ .nuon.install_stack.outputs.telemetry_endpoint }}"
```

The URL is stable across runner replacements and empty when ingress or the runner is disabled.

## Authentication

On GCP, the runner authenticates with its **instance identity**: no API token is provisioned. The init script runs `runner mng fetch-token`, which POSTs a Google-signed identity token to `/v1/runner-auth/gcp` and stores the minted token on the host.

The bootstrap process is as follows.

1. The startup script exports `NUON_RUNNER_ID`, `NUON_RUNNER_API_URL`, and `NUON_INSTALL_ID`, then downloads and runs the init script from `runner_init_script_url`, retrying until it succeeds (the script is idempotent).
1. The same values are also set as instance metadata (`nuon_runner_id`, `nuon_runner_api_url`, `nuon_install_id`) — the GCP mirror of the AWS instance tags.
1. The runner service account holds `compute.instances.get` so the control plane can independently read the instance's `nuon_runner_id` metadata when verifying the runner's identity.
