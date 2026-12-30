##
## Nuon-generated variables (provided via tfvars file)
##

variable "nuon_install_id" {
  type        = string
  description = "The Nuon install ID for this deployment."
}

variable "nuon_org_id" {
  type        = string
  description = "The Nuon organization ID."
}

variable "nuon_app_id" {
  type        = string
  description = "The Nuon application ID."
}

variable "runner_api_url" {
  type        = string
  description = "The URL of the Nuon runner API."
}

variable "runner_id" {
  type        = string
  description = "The Nuon runner ID."
}

variable "runner_init_script_url" {
  type        = string
  description = "The URL of the runner initialization script."
}

variable "phone_home_url" {
  type        = string
  description = "The URL the module calls to report provisioning results back to Nuon."
}

variable "install_inputs" {
  type        = map(string)
  default     = {}
  description = "Customer-provided install inputs. Keys are input names, values are provided at apply time."
}

##
## IAM permissions (provided via tfvars file)
##

variable "provision_policies" {
  type        = map(list(string))
  default     = {}
  description = "GCP IAM policies for the provision service account. Each key becomes its own custom role."
}

variable "provision_predefined_role" {
  type        = string
  default     = ""
  description = "GCP predefined role to bind to the provision service account (e.g. roles/editor)."
}

variable "provision_predefined_roles" {
  type        = list(string)
  default     = []
  description = "Every GCP predefined role for the provision service account. provision_predefined_role keeps its own binding; the rest bind separately."
}

variable "maintenance_policies" {
  type        = map(list(string))
  default     = {}
  description = "GCP IAM policies for the maintenance service account. Each key becomes its own custom role."
}

variable "maintenance_predefined_role" {
  type        = string
  default     = ""
  description = "GCP predefined role to bind to the maintenance service account (e.g. roles/editor)."
}

variable "maintenance_predefined_roles" {
  type        = list(string)
  default     = []
  description = "Every GCP predefined role for the maintenance service account. maintenance_predefined_role keeps its own binding; the rest bind separately."
}

variable "deprovision_policies" {
  type        = map(list(string))
  default     = {}
  description = "GCP IAM policies for the deprovision service account. Each key becomes its own custom role."
}

variable "deprovision_predefined_role" {
  type        = string
  default     = ""
  description = "GCP predefined role to bind to the deprovision service account (e.g. roles/editor)."
}

variable "deprovision_predefined_roles" {
  type        = list(string)
  default     = []
  description = "Every GCP predefined role for the deprovision service account. deprovision_predefined_role keeps its own binding; the rest bind separately."
}

variable "break_glass_roles" {
  type = map(object({
    policies         = map(list(string))
    predefined_role  = string
    predefined_roles = optional(list(string), [])
    enabled          = bool
  }))
  default     = {}
  description = "Break-glass roles. Each key is the role name. Disabled by default; only created when enabled=true."
}

variable "custom_roles" {
  type = map(object({
    policies         = map(list(string))
    predefined_role  = string
    predefined_roles = optional(list(string), [])
    enabled          = bool
  }))
  default     = {}
  description = "Custom roles for app operations. Each key is the role name. Enabled by default."
}

variable "workload_identities" {
  type = map(object({
    policies         = optional(map(list(string)), {})
    predefined_role  = optional(string, "")
    predefined_roles = optional(list(string), [])
    enabled          = optional(bool, true)
  }))
  default     = {}
  description = "Service accounts for workloads running in the install (bound to Kubernetes service accounts by the app). Same shape as custom_roles and enabled by default, but the runner is never granted permission to impersonate them. A key here takes precedence over the same key in custom_roles."
}

##
## Secrets (provided via tfvars file)
##

variable "auto_generate_secrets" {
  type        = list(string)
  default     = []
  description = "Names of secrets to auto-generate. Random values are created and stored in Secret Manager."
}

variable "secrets" {
  type = map(object({
    description = string
    required    = bool
    value       = string
  }))
  default     = {}
  sensitive   = true
  description = "Customer-provided secrets. Keys are secret names, values include the secret value to store in Secret Manager."
}

variable "has_gke_node_pool" {
  type        = bool
  default     = true
  description = "Whether to create a least-privilege service account for GKE node pools."
}

variable "gke_node_pool_sa_email" {
  type        = string
  default     = ""
  description = "Email of an existing GKE node pool service account. If provided, skips creating one."
}

variable "runner_enabled" {
  type        = bool
  default     = true
  description = "Whether to provision the runner VM (instance template, managed instance group). Set to false to skip the runner and only create networking, IAM, and secrets."
}

variable "enable_telemetry_ingress" {
  type        = bool
  default     = true
  description = "Expose a private OTLP/HTTP endpoint on port 4318 for the runner Collector. Set to false to disable. Requires runner_enabled; does not enable the Collector itself."
}

variable "telemetry_ingress_source_ranges" {
  type        = list(string)
  default     = ["10.0.0.0/8"]
  description = "CIDR ranges allowed to reach the runner's OTLP/HTTP port (4318), in addition to the stack subnets. Must cover the Pod range of any GKE cluster that sends telemetry; the default covers ranges GKE assigns automatically."

  validation {
    condition     = length(var.telemetry_ingress_source_ranges) > 0
    error_message = "telemetry_ingress_source_ranges must not be empty: GCP treats a firewall rule without sources as open to all. Set enable_telemetry_ingress = false to disable telemetry ingress."
  }
}

variable "subnet_flow_logs" {
  type = object({
    aggregation_interval = optional(string, "INTERVAL_5_SEC")
    flow_sampling        = optional(number, 0.5)
    metadata             = optional(string, "INCLUDE_ALL_METADATA")
  })
  default     = null
  description = "VPC flow logs for the public, private and runner subnets. null (the default) leaves them off. {} turns them on with GCP's defaults; set the fields to reduce log volume, e.g. { aggregation_interval = \"INTERVAL_15_MIN\", flow_sampling = 0.1, metadata = \"EXCLUDE_ALL_METADATA\" }."
}

variable "runner_machine_type" {
  type        = string
  default     = "e2-standard-4"
  description = "GCE machine type for the Nuon runner instance. Default e2-standard-4 (4 vCPU / 16 GB) covers pulumi-gcp Go compiles, which can spike >8 GB on the heaviest packages; override with a smaller type (e.g. e2-medium or e2-standard-2) for lighter installs."
}

##
## Customer-supplied variables (prompted at apply time)
##

variable "gcp_project_id" {
  type        = string
  description = "The GCP project ID where Nuon runner infrastructure will be provisioned. The customer provides this value."
}

variable "gcp_region" {
  type        = string
  description = "The GCP region where Nuon runner infrastructure will be provisioned. The customer provides this value."

  validation {
    condition = contains([
      "africa-south1",
      "asia-east1",
      "asia-east2",
      "asia-northeast1",
      "asia-northeast2",
      "asia-northeast3",
      "asia-south1",
      "asia-south2",
      "asia-southeast1",
      "asia-southeast2",
      "asia-southeast3",
      "australia-southeast1",
      "australia-southeast2",
      "europe-central2",
      "europe-north1",
      "europe-north2",
      "europe-southwest1",
      "europe-west1",
      "europe-west2",
      "europe-west3",
      "europe-west4",
      "europe-west6",
      "europe-west8",
      "europe-west9",
      "europe-west10",
      "europe-west12",
      "me-central1",
      "me-central2",
      "me-west1",
      "northamerica-northeast1",
      "northamerica-northeast2",
      "northamerica-south1",
      "southamerica-east1",
      "southamerica-west1",
      "us-central1",
      "us-east1",
      "us-east4",
      "us-east5",
      "us-south1",
      "us-west1",
      "us-west2",
      "us-west3",
      "us-west4",
    ], var.gcp_region)
    error_message = "The gcp_region must be a valid GCP region (e.g. us-central1, europe-west1, asia-east1)."
  }
}
