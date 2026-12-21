variable "project_name" {
  description = "Project name used for VPC naming tags."
  type        = string
}

variable "aws_region" {
  description = "AWS region for the regional S3 gateway endpoint."
  type        = string
}

variable "vpc_cidr" {
  description = "Primary IPv4 CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Three availability zones for public, app and data subnets."
  type        = list(string)
}

variable "public_cidrs" {
  description = "CIDR blocks for public subnets."
  type        = list(string)
}

variable "app_cidrs" {
  description = "CIDR blocks for private application/EKS subnets."
  type        = list(string)
}

variable "data_cidrs" {
  description = "CIDR blocks for isolated private data subnets."
  type        = list(string)
}
