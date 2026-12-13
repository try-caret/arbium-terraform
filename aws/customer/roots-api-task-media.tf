variable "roots_api_task_media_bucket" {
  description = "Name of the existing private task media bucket. Null leaves the Roots API task media role disabled."
  type        = string
  default     = null

  validation {
    condition     = var.roots_api_task_media_bucket == null ? true : can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.roots_api_task_media_bucket))
    error_message = "roots_api_task_media_bucket must be an S3 bucket name."
  }
}

data "aws_partition" "roots_api_task_media" {
  count = var.roots_api_task_media_bucket == null ? 0 : 1
}

data "aws_iam_policy_document" "roots_api_task_media_assume" {
  count = var.roots_api_task_media_bucket == null ? 0 : 1

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:sub"
      values   = ["system:serviceaccount:${var.arbium_namespace}:roots-api"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "roots_api_task_media" {
  count = var.roots_api_task_media_bucket == null ? 0 : 1

  name               = "${var.name_prefix}-${var.environment}-roots-api-task-media"
  assume_role_policy = data.aws_iam_policy_document.roots_api_task_media_assume[0].json
}

resource "aws_iam_role_policy" "roots_api_task_media" {
  count = var.roots_api_task_media_bucket == null ? 0 : 1

  name = "task-media-objects"
  role = aws_iam_role.roots_api_task_media[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = "arn:${data.aws_partition.roots_api_task_media[0].partition}:s3:::${var.roots_api_task_media_bucket}/task-media/*"
    }]
  })
}

output "roots_api_task_media_role_arn" {
  description = "Use as the eks.amazonaws.com/role-arn annotation on the Roots API service account."
  value       = one(aws_iam_role.roots_api_task_media[*].arn)
}
