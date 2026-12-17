variable "aws_region" {
  description = "AWS region to deploy the customer Arbium foundation into."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "External resource name prefix. Use arbium for customer-facing AWS/Kubernetes resources."
  type        = string
  default     = "arbium"
}

variable "environment" {
  description = "Environment name, e.g. dev, staging, prod."
  type        = string
  default     = "prod"
}

variable "tags" {
  description = "Additional tags applied to all supported resources."
  type        = map(string)
  default     = {}
}

variable "create_ingress_certificate" {
  description = "Request an ACM certificate for the Arbium HTTPS ingress. Terraform outputs DNS validation records for the customer's DNS provider."
  type        = bool
  default     = false
}

variable "ingress_domain_name" {
  description = "Full customer-owned DNS name for the Arbium HTTPS endpoint, e.g. chaindb.customer.example. Required when create_ingress_certificate is true."
  type        = string
  default     = ""

  validation {
    condition = trimspace(var.ingress_domain_name) == "" || (
      can(regex("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$", trimspace(var.ingress_domain_name))) &&
      !can(regex("\\.$", trimspace(var.ingress_domain_name)))
    )
    error_message = "ingress_domain_name must be a full DNS name such as chaindb.customer.example, without a trailing dot."
  }
}


variable "vpc_cidr" {
  description = "CIDR block for the dedicated Arbium VPC. Default is a /24 — a single ChainDB customer cluster fits comfortably in 256 IPs given the WARM_IP_TARGET CNI tuning (see modules/eks). Widen to /22+ only for heavy autoscale or multi-cluster."
  type        = string
  default     = "10.80.0.0/24"
}

variable "existing_network" {
  description = "Use a customer-owned network instead of calling the network module. Routing, NAT, VPC DNS, endpoints and subnet tags remain customer-managed; all network-creation settings are ignored. Not an ownership-transfer mechanism for networks already in this state."
  type = object({
    vpc_id             = string
    private_subnet_ids = list(string)
    public_subnet_ids  = optional(list(string), [])
  })
  default = null

  validation {
    condition = var.existing_network == null ? true : (
      can(regex("^vpc-([0-9a-f]{8}|[0-9a-f]{17})$", var.existing_network.vpc_id)) &&
      length(var.existing_network.private_subnet_ids) >= 2 &&
      length(distinct(var.existing_network.private_subnet_ids)) == length(var.existing_network.private_subnet_ids) &&
      length(distinct(var.existing_network.public_subnet_ids)) == length(var.existing_network.public_subnet_ids) &&
      length(setintersection(toset(var.existing_network.private_subnet_ids), toset(var.existing_network.public_subnet_ids))) == 0 &&
      alltrue([for id in concat(var.existing_network.private_subnet_ids, var.existing_network.public_subnet_ids) : can(regex("^subnet-([0-9a-f]{8}|[0-9a-f]{17})$", id))])
    )
    error_message = "existing_network must contain a VPC ID, at least two distinct private subnet IDs, and distinct public subnet IDs; private and public lists must not overlap."
  }
}

variable "ingress_scheme" {
  description = "Application ingress scheme (also emitted in the Helm values hint). Internet-facing ingress requires supplied public subnets covering all worker AZs. Set internal for private ingress."
  type        = string
  default     = "internet-facing"

  validation {
    condition     = contains(["internet-facing", "internal"], var.ingress_scheme)
    error_message = "ingress_scheme must be internet-facing or internal."
  }
}

variable "create_public_hosted_zone" {
  description = "Create a public zone named ingress_domain_name and its ACM validation record. Requires create_ingress_certificate. Parent delegation is managed separately by the domain owner."
  type        = bool
  default     = false
}

variable "ingress_alb" {
  description = "Post-Helm ALB DNS name and canonical hosted-zone ID for an A alias in our public zone. Null during foundation provisioning; supply after the controller creates the ALB."
  type = object({
    dns_name = string
    zone_id  = string
  })
  default = null

  validation {
    condition = var.ingress_alb == null ? true : (
      can(regex("^[a-zA-Z0-9.-]+\\.elb\\.amazonaws\\.com(\\.cn)?\\.?$", var.ingress_alb.dns_name)) &&
      can(regex("^Z[A-Z0-9]+$", var.ingress_alb.zone_id))
    )
    error_message = "ingress_alb requires the ALB's DNS hostname and its canonical hosted-zone ID (not the application's hosted-zone ID)."
  }
}

variable "availability_zones" {
  description = "Availability zones to use. Leave empty to use the first three available AZs in aws_region."
  type        = list(string)
  default     = []
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs, one per selected AZ. Default carves three /26s (59 usable each) out of the /24 vpc_cidr — holds nodes, pods (warm-pool-tuned CNI), VPC endpoints, and Aurora."
  type        = list(string)
  default     = ["10.80.0.0/26", "10.80.0.64/26", "10.80.0.128/26"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs, one per selected AZ. Required when create_public_subnets is true. Default carves three /28s (11 usable each) for the ALB + NAT — meets the ALB 8-free-IP minimum. Drop to 2 AZs (bigger subnets) if the internet-facing ALB needs more headroom."
  type        = list(string)
  default     = ["10.80.0.192/28", "10.80.0.208/28", "10.80.0.224/28"]
}

variable "create_public_subnets" {
  description = "Create public subnets for internet-facing ALB/NAT. Disable for fully private/customer-routed environments."
  type        = bool
  default     = true
}

variable "enable_nat_gateway" {
  description = "Create NAT gateways for controlled non-private-data egress such as image registry/Sentry."
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "Use one NAT gateway instead of one per AZ. Cheaper for pilots; less HA."
  type        = bool
  default     = true
}

variable "enable_vpc_endpoints" {
  description = "Create VPC endpoints for AWS services carrying private data where available."
  type        = bool
  default     = true
}

variable "interface_endpoint_services" {
  description = "Interface endpoint service short names. Service availability varies by region; remove unsupported names in tfvars."
  type        = set(string)
  default = [
    "sts",
    "secretsmanager",
    "logs",
    "ecr.api",
    "ecr.dkr",
    "bedrock-runtime",
    "bedrock"
  ]
}

variable "cluster_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.35"
}

variable "cluster_endpoint_public_access" {
  description = "Whether the EKS API server has a public endpoint."
  type        = bool
  default     = true
}

variable "cluster_endpoint_private_access" {
  description = "Whether the EKS API server has a private VPC endpoint."
  type        = bool
  default     = true
}

variable "vpc_cni_warm_ip_target" {
  description = "Number of spare pod IPv4 addresses the VPC CNI attempts to keep per node. Larger reserves absorb pod-start bursts but consume more subnet addresses."
  type        = number
  default     = 2

  validation {
    condition     = var.vpc_cni_warm_ip_target == null ? false : var.vpc_cni_warm_ip_target >= 1 && floor(var.vpc_cni_warm_ip_target) == var.vpc_cni_warm_ip_target
    error_message = "vpc_cni_warm_ip_target must be a positive integer."
  }
}

variable "enable_node_launch_template" {
  description = "Attach a launch template to the managed node groups so the required tags propagate to EC2 instances, EBS volumes, and primary ENIs. Off by default; enabling replaces existing node groups. Set true for tag-enforced customer accounts."
  type        = bool
  default     = false
}

variable "general_node_instance_types" {
  description = "Instance types for the general managed node group."
  type        = list(string)
  default     = ["m7i.large", "m6i.large"]
}

variable "general_node_min_size" {
  type        = number
  description = "Minimum general node count."
  default     = 2
}

variable "general_node_desired_size" {
  type        = number
  description = "Desired general node count."
  default     = 2
}

variable "general_node_max_size" {
  type        = number
  description = "Maximum general node count."
  default     = 5
}

variable "gpu_node_instance_types" {
  description = "Instance types for the optional embedder GPU managed node group. g4dn.xlarge is the lower-cost default; use g5/g6 when throughput requires it."
  type        = list(string)
  default     = ["g4dn.xlarge"]
}

variable "gpu_node_ami_type" {
  description = "AMI type for the optional embedder GPU managed node group. Use an EKS accelerated AMI so NVIDIA drivers/runtime are present. AL2 GPU AMIs are unpublished since 2025-11 and absent for k8s 1.33+; use AL2023_x86_64_NVIDIA."
  type        = string
  default     = "AL2023_x86_64_NVIDIA"
}

variable "gpu_node_min_size" {
  type        = number
  description = "Minimum GPU node count. Use 0 for cost-minimal non-ingest environments."
  default     = 1
}

variable "gpu_node_desired_size" {
  type        = number
  description = "Desired GPU node count for the pilot."
  default     = 1
}

variable "gpu_node_max_size" {
  type        = number
  description = "Maximum GPU node count."
  default     = 2
}

# --- Optional dedicated node group for the CaptureLake writer.
# Off by default: desired 0 renders nothing, so an existing deployment sees no change until it opts
# in. The writer's memory is set by how much data its compact re-merges (each run rewrites every
# active person's whole day), so it outgrows a shared general node long before its CPU matters.
variable "lake_node_instance_types" {
  description = "Instance types for the optional CaptureLake writer node group. Memory-optimised on purpose: the writer's compact is memory-bound and barely uses CPU. r6i.2xlarge is 64 GiB / 8 vCPU; m6i.4xlarge is the same memory for ~52% more."
  type        = list(string)
  default     = ["r6i.2xlarge"]
}

variable "lake_node_min_size" {
  type        = number
  description = "Minimum CaptureLake node count."
  default     = 1
}

variable "lake_node_desired_size" {
  type        = number
  description = "Desired CaptureLake node count. 0 (the default) creates no node group — the opt-in switch. The writer is a single pod, so 1 is the working value; >1 only buys a spare for node replacement."
  default     = 0
}

variable "lake_node_max_size" {
  type        = number
  description = "Maximum CaptureLake node count."
  default     = 2
}

variable "enable_nvidia_device_plugin" {
  type        = bool
  description = "Install the NVIDIA Kubernetes device plugin on GPU nodes so pods can request nvidia.com/gpu."
  default     = true
}

variable "nvidia_device_plugin_chart_version" {
  type        = string
  description = "NVIDIA k8s-device-plugin Helm chart version."
  default     = "0.17.1"
}

variable "gpu_time_slicing_replicas" {
  type        = number
  description = "How many pods can share each physical GPU through NVIDIA time-slicing. 1 (the default) is no sharing: each GPU serves one pod. With 2 or more the GPU node advertises that many nvidia.com/gpu per card, which lets the embedder start a new pod beside the old one during a release (set embedder.gpu.shared in the chart values after this is applied). The slices across your GPU nodes must cover the embedder replicas plus one (embedder.replicaCount + 1). To remove sharing, set embedder.gpu.shared to false and release first, then lower this. Time-slicing does not divide GPU memory: the pods share the card's memory and take turns on it, so size the model for the number of copies that run at once. Needs enable_nvidia_device_plugin."
  default     = 1

  validation {
    condition     = var.gpu_time_slicing_replicas == floor(var.gpu_time_slicing_replicas) && var.gpu_time_slicing_replicas >= 1 && var.gpu_time_slicing_replicas <= 16
    error_message = "gpu_time_slicing_replicas must be a whole number from 1 (no sharing) to 16."
  }

  validation {
    condition     = var.gpu_time_slicing_replicas == 1 || var.enable_nvidia_device_plugin
    error_message = "gpu_time_slicing_replicas above 1 is configured on the NVIDIA device plugin; set enable_nvidia_device_plugin = true or leave gpu_time_slicing_replicas at 1."
  }
}

variable "secret_names" {
  description = "Secrets Manager secret containers to create. Values are intentionally not managed by Terraform."
  type        = set(string)
  default = [
    "db",
    "scheduler",
    "scim",
    "sentry",
    "registry",
    "gemini",
    "enrollment",
    "jwt"
  ]
}

variable "secrets_kms_key_id" {
  description = "Optional KMS key ID/ARN for Secrets Manager secret containers. Null uses AWS-managed key."
  type        = string
  default     = null
}

variable "database_name" {
  description = "Initial ChainDB database name."
  type        = string
  default     = "chaindb"
}

variable "aurora_engine_version" {
  description = "Aurora PostgreSQL engine version. Its major picks the parameter group family. Raising the major of an existing cluster is an upgrade: set aurora_allow_major_version_upgrade and plan the outage."
  type        = string
  default     = "17.11"
}

variable "aurora_allow_major_version_upgrade" {
  description = "Allow aurora_engine_version to move to a new major on an existing cluster (planned upgrade window only)."
  type        = bool
  default     = false
}

variable "aurora_serverless_min_acu" {
  description = "Aurora Serverless v2 minimum ACUs."
  type        = number
  default     = 0.5
}

variable "aurora_serverless_max_acu" {
  description = "Aurora Serverless v2 maximum ACUs."
  type        = number
  default     = 4
}

variable "aurora_instance_count" {
  description = "Number of Aurora db.serverless instances."
  type        = number
  default     = 1
}

variable "aurora_backup_retention_days" {
  description = "Aurora backup retention in days."
  type        = number
  default     = 7
}

variable "aurora_deletion_protection" {
  description = "Enable deletion protection for Aurora. Disable only for disposable QA environments."
  type        = bool
  default     = false
}

variable "aurora_skip_final_snapshot" {
  description = "Skip final snapshot on Aurora deletion. Use false for production."
  type        = bool
  default     = true
}

variable "aurora_enable_http_endpoint" {
  description = "Enable the Aurora RDS Data API (HTTPS+SigV4 query endpoint via the AWS Console Query Editor or rds-data: SDK). No VPC connectivity required for callers. Despite the parameter name, all traffic is HTTPS."
  type        = bool
  default     = false
}

variable "aurora_performance_insights_enabled" {
  description = "Turn on RDS Performance Insights for the Aurora database, so a database stall leaves wait-event data to look at. Seven days of retention are free."
  type        = bool
  default     = true
}

variable "aurora_performance_insights_retention_period" {
  description = "Days Performance Insights keeps its data: 7 (free), 731, or a multiple of 31 from 31 to 713 (the last two are paid). Ignored when aurora_performance_insights_enabled is false."
  type        = number
  default     = 7
}

# ─────────────────────────────────────────────────────────────────────────────
# Cluster addons (LBC + ESO) — see addons.tf
# ─────────────────────────────────────────────────────────────────────────────

variable "enable_lb_controller" {
  description = "Install AWS Load Balancer Controller. Required for the Arbium chart's Ingress to become a real ALB."
  type        = bool
  default     = true
}

variable "lb_controller_chart_version" {
  description = "Helm chart version for aws-load-balancer-controller. Track upstream eks-charts release notes before bumping."
  type        = string
  default     = "1.10.0"
}

variable "enable_eso" {
  description = "Install External Secrets Operator + IRSA role for the chart's `eso` KSA. Required if externalSecrets.enabled=true in the ChainDB chart values."
  type        = bool
  default     = true
}

variable "eso_chart_version" {
  description = "Helm chart version for external-secrets. 2.0+ serves the v1 API the ChainDB chart uses; older ESO only serves v1beta1."
  type        = string
  default     = "2.5.0"
}

variable "arbium_namespace" {
  description = "Kubernetes namespace the ChainDB chart installs into. Determines IRSA subject for the `eso` SA."
  type        = string
  default     = "arbium"
}

variable "enable_capturelake" {
  description = "Provision the CaptureLake S3 data bucket + IRSA role for the `chaindb-capturelake` KSA. Set when capturelake.enabled=true in the ChainDB chart values."
  type        = bool
  default     = false
}

variable "capturelake_llm_role_arn" {
  description = "A role in another AWS account that serves this install's models (the chart's BEDROCK_ROLE_ARN). Lets the CaptureLake IRSA role assume it; that role's own trust policy must name the CaptureLake role too. Null = models are reached some other way."
  type        = string
  default     = null
}

variable "enable_factory" {
  description = "Provision the Agent Factory IRSA role (`factory-runner`) scoped to the `factory-artifacts/*` prefix of the CaptureLake bucket. Requires enable_capturelake (the prefix lives in that bucket). Set when factory.enabled=true in the ChainDB chart values."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_factory || var.enable_capturelake
    error_message = "enable_factory requires enable_capturelake — the factory-artifacts/ prefix lives in the CaptureLake bucket."
  }
}

variable "enable_admin_artifacts" {
  description = "Provision the IRSA role for the chart's `admin-ui` KSA, scoped to the `factory-artifacts/*` prefix of the CaptureLake bucket (read and write, plus delete on the version archive — see the s3:DeleteObject note in addons.tf). Requires enable_capturelake, since the prefix lives in that bucket. Set when admin.enabled=true and admin.artifacts.bucket is set in the ChainDB chart values."
  type        = bool
  default     = false

  # Same hard dependency as enable_factory, and the same reason to say so
  # here: without this, the bucket's count=0 surfaces as "Invalid index" in
  # addons.tf rather than naming the variable that is actually wrong.
  validation {
    condition     = !var.enable_admin_artifacts || var.enable_capturelake
    error_message = "enable_admin_artifacts requires enable_capturelake — the factory-artifacts/ prefix lives in the CaptureLake bucket."
  }
}

variable "enable_task_media_speech" {
  description = "Grant the CaptureLake role Amazon Transcribe batch jobs and S3 access to the task media bucket (read under task-media/, write under task-media/.../redacted/, read/write/list/delete under task-media-speech/), for task narration transcripts and redacted video. Requires enable_capturelake and task_media_bucket. Set when capturelake.taskMedia.enabled=true with speech.provider=aws in the ChainDB chart values."
  type        = bool
  default     = false

  validation {
    condition     = !var.enable_task_media_speech || (var.enable_capturelake && var.task_media_bucket != "")
    error_message = "enable_task_media_speech requires enable_capturelake (the grant goes on its role) and task_media_bucket."
  }
}

variable "task_media_bucket" {
  description = "Name of the deployment's private task media bucket (the bucket in capturelake.taskMedia.bucketUri). Used only when enable_task_media_speech is set."
  type        = string
  default     = ""
}

variable "factory_namespace" {
  description = "Kubernetes namespace the factory-runner KSA lives in (matches factory.namespace in the chart)."
  type        = string
  default     = "agent-factory"
}

variable "enable_alb_access_logs" {
  description = "Provision the S3 bucket the ingress ALB writes access logs to. The bucket alone does nothing — also set alb.ingress.kubernetes.io/load-balancer-attributes (access_logs.s3.*) in the chart's ingress.annotations, since the ALB is created by the load balancer controller and not by Terraform."
  type        = bool
  default     = false
}

variable "alb_access_logs_retention_days" {
  description = "Days to keep ingress ALB access logs before expiry. Kept short: the logs are for request-level triage, not archival."
  type        = number
  default     = 30
}

variable "enable_reloader" {
  description = "Install Stakater Reloader (cluster-wide controller that rolls Deployments the ChainDB chart annotates when chaindb-runtime rotates). Required for secret-rotation self-heal; harmless no-op if no workload is annotated."
  type        = bool
  default     = true
}

variable "reloader_chart_version" {
  description = "Helm CHART version for stakater/reloader (note: chart 2.2.x packages app v1.4.x — do not confuse the two). Verify with `helm search repo stakater/reloader --versions` before bumping."
  type        = string
  default     = "2.2.12"
}
