variable "app_name" {
  description = "Application name used for resource naming"
  type        = string
  default     = "kronia-app"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "production"
}

variable "ami_id" {
  description = "AMI ID for EC2 instances"
  type        = string
  default     = "ami-0c55b159cbfafe1f0"
}

variable "certificate_arn" {
  description = "Issued ACM certificate ARN for the HTTPS listener"
  type        = string
}