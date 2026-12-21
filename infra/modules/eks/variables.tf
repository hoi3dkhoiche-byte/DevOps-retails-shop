variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
}

variable "kubernetes_version" {
  description = "Pinned EKS Kubernetes version."
  type        = string
  default     = "1.36"
}

variable "app_subnet_ids" {
  description = "Private application subnet IDs for the EKS control plane."
  type        = list(string)
}

variable "worker_subnet_ids" {
  description = "Private application subnet IDs ready with NAT and S3 gateway routes for worker nodes."
  type        = list(string)
}

variable "node_security_group_id" {
  description = "Shared worker node security group ID."
  type        = string
}

variable "admin_cidrs" {
  description = "Public IPv4 /32 CIDRs allowed to reach the EKS API endpoint."
  type        = list(string)
}

variable "admin_role_arn" {
  description = "Administration IAM role ARN granted cluster-admin via EKS Access Entry."
  type        = string
}

variable "workload_boundary_arn" {
  description = "Admin-owned permissions boundary ARN enforced on control-plane and node roles."
  type        = string
}

variable "lab_profile" {
  description = "Whether the lab deployment profile is active."
  type        = bool
}

variable "node_groups" {
  description = "Managed node group definitions keyed by workload role (management, dev, prod)."
  type = map(object({
    instance = string
    disk     = number
    maximum  = number
    subnets  = list(number)
  }))
}

variable "addon_versions" {
  description = "Pinned EKS add-on versions for vpc-cni, coredns and kube-proxy."
  type = object({
    vpc_cni    = string
    coredns    = string
    kube_proxy = string
  })
}
