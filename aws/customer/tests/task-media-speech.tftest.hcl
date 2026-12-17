# Run with terraform test -filter=tests/task-media-speech.tftest.hcl after backend-disabled init.
# All providers are mocked; these targeted plans never read live state or contact AWS/Kubernetes.
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}
mock_provider "tls" {}
mock_provider "kubernetes" {}
mock_provider "helm" {}
override_module {
  target = module.eks
  outputs = {
    oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/oidc.eks.us-east-1.amazonaws.com/id/TEST"
    oidc_issuer_url   = "https://oidc.eks.us-east-1.amazonaws.com/id/TEST"
    cluster_name      = "test-cluster"
    cluster_endpoint  = "https://example.invalid"
    cluster_ca_data   = "dGVzdA=="
  }
}
variables {
  enable_capturelake = true
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

# Off by default: no policy, no attachment.
run "off_by_default" {
  command = plan
  plan_options { target = [aws_iam_policy.task_media_speech, aws_iam_role_policy_attachment.task_media_speech] }
  assert {
    condition     = length(aws_iam_policy.task_media_speech) == 0 && length(aws_iam_role_policy_attachment.task_media_speech) == 0
    error_message = "The task media speech grant must not exist unless enable_task_media_speech is set."
  }
}

# On: a separate policy on the lake role, reading only task-media/, writing only task-media-speech/ and a
# recording's redacted/ folder, listing only the first, and the three Transcribe job actions.
run "on_grants_the_lake_role_only_its_prefixes" {
  command = plan
  variables {
    enable_task_media_speech = true
    task_media_bucket        = "media-bucket"
  }
  plan_options { target = [aws_iam_policy.task_media_speech, aws_iam_role_policy_attachment.task_media_speech] }
  assert {
    condition     = length(aws_iam_policy.task_media_speech) == 1 && length(aws_iam_role_policy_attachment.task_media_speech) == 1
    error_message = "The grant is one policy attached once."
  }
  assert {
    condition = jsonencode({ for s in data.aws_iam_policy_document.task_media_speech[0].statement : s.sid => sort(tolist(s.resources)) }) == jsonencode({
      ReadTaskMedia       = ["arn:aws:s3:::media-bucket/task-media/*"]
      ListSpeechOutput    = ["arn:aws:s3:::media-bucket"]
      RWSpeechOutput      = ["arn:aws:s3:::media-bucket/task-media-speech/*"]
      CreateRedactedVideo = ["arn:aws:s3:::media-bucket/task-media/*/redacted/*"]
      BatchTranscription  = ["*"]
    })
    error_message = "Each statement must keep to its prefix."
  }
  assert {
    condition = jsonencode({ for s in data.aws_iam_policy_document.task_media_speech[0].statement : s.sid => sort(tolist(s.actions)) }) == jsonencode({
      ReadTaskMedia       = ["s3:GetObject"]
      ListSpeechOutput    = ["s3:ListBucket"]
      RWSpeechOutput      = ["s3:DeleteObject", "s3:GetObject", "s3:PutObject"]
      CreateRedactedVideo = ["s3:PutObject"]
      BatchTranscription  = ["transcribe:DeleteTranscriptionJob", "transcribe:GetTranscriptionJob", "transcribe:StartTranscriptionJob"]
    })
    error_message = "The job reads task media, writes only its output and redacted video, and runs only batch Transcribe jobs."
  }
  assert {
    condition     = jsonencode([for s in data.aws_iam_policy_document.task_media_speech[0].statement : [for c in s.condition : [c.test, c.variable, sort(tolist(c.values))]] if s.sid == "ListSpeechOutput"]) == jsonencode([[["StringLike", "s3:prefix", ["task-media-speech/*"]]]])
    error_message = "Listing must be limited to the job's own output prefix."
  }
}

run "refuses_on_without_a_bucket" {
  command = plan
  variables { enable_task_media_speech = true }
  plan_options { target = [aws_iam_policy.task_media_speech] }
  expect_failures = [var.enable_task_media_speech]
}

run "refuses_on_without_the_lake" {
  command = plan
  variables {
    enable_capturelake       = false
    enable_task_media_speech = true
    task_media_bucket        = "media-bucket"
  }
  plan_options { target = [aws_iam_policy.task_media_speech] }
  expect_failures = [var.enable_task_media_speech]
}
