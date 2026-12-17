# ─────────────────────────────────────────────────────────────────────────────
# Task narration transcripts: the CaptureLake task media job's Transcribe and
# S3 grants (chart: capturelake.taskMedia with speech.provider=aws). Off by
# default; nothing here exists until enable_task_media_speech is set.
#
# The job runs as the chaindb-capturelake KSA, so the grant is a separate policy
# on the lake role (aws_iam_role.capturelake), never an edit of that role's own
# policy (whose replacement would detach the lake's S3 access while it is
# recreated). The media bucket itself is not created here: it is the deployment's
# private task media bucket, written by roots-api under task-media/. This root
# grants the job:
#   • read only under task-media/ (audio parts and the manifest);
#   • read, write, list and delete only under task-media-speech/, its own output
#     root (Transcribe writes there with the caller's permissions);
#   • Start/Get/DeleteTranscriptionJob;
#   • write only under task-media/.../redacted/ (the redacted video that takes the place of the
#     uploaded one; roots-api removes both).
# The bucket's owner adds the lifecycle rule on task-media-speech/ (a backstop
# for output the job could not delete; an S3 bucket has one lifecycle
# configuration, so it cannot be added from here without taking it over).
# ─────────────────────────────────────────────────────────────────────────────

locals {
  task_media_bucket_arn = "arn:${data.aws_partition.current.partition}:s3:::${var.task_media_bucket}"
}

data "aws_partition" "current" {}

data "aws_iam_policy_document" "task_media_speech" {
  count = var.enable_task_media_speech ? 1 : 0

  statement {
    sid       = "ReadTaskMedia"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${local.task_media_bucket_arn}/task-media/*"]
  }

  statement {
    sid       = "ListSpeechOutput"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [local.task_media_bucket_arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["task-media-speech/*"]
    }
  }

  statement {
    sid       = "RWSpeechOutput"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.task_media_bucket_arn}/task-media-speech/*"]
  }

  statement {
    sid       = "CreateRedactedVideo"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${local.task_media_bucket_arn}/task-media/*/redacted/*"]
  }

  # Transcribe's job actions are granted on "*": job names are made per attempt by the job
  # (arbium-<job id>-a<attempt>), and the resource-level form for transcription jobs has not been
  # checked against a real account yet.
  statement {
    sid    = "BatchTranscription"
    effect = "Allow"
    actions = [
      "transcribe:StartTranscriptionJob",
      "transcribe:GetTranscriptionJob",
      "transcribe:DeleteTranscriptionJob",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "task_media_speech" {
  count       = var.enable_task_media_speech ? 1 : 0
  name        = "${var.name_prefix}-${var.environment}-capturelake-task-media-speech"
  description = "Transcribe batch jobs and S3 on task-media/ (read) and task-media-speech/ (read/write/delete) for the CaptureLake task media job"
  policy      = data.aws_iam_policy_document.task_media_speech[0].json
}

resource "aws_iam_role_policy_attachment" "task_media_speech" {
  count      = var.enable_task_media_speech ? 1 : 0
  role       = aws_iam_role.capturelake[0].name
  policy_arn = aws_iam_policy.task_media_speech[0].arn
}
