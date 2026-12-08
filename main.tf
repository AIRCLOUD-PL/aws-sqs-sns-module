# AWS SQS + SNS Module
# Creates SQS queues and SNS topics (each from a map keyed by logical name),
# SNS->SQS subscriptions, and the SQS queue policy statements each subscribed
# queue needs to accept delivery from its topic(s) - callers never hand-write
# that policy.

locals {
  # queue_key -> distinct list of topic ARNs that are allowed to publish into
  # that queue, derived from var.subscriptions. Used to build one queue
  # policy per subscribed queue instead of requiring callers to write it.
  topic_arns_by_queue = {
    for queue_key in distinct([for k, s in var.subscriptions : s.queue_key]) :
    queue_key => distinct([
      for k, s in var.subscriptions : aws_sns_topic.this[s.topic_key].arn
      if s.queue_key == queue_key
    ])
  }
}

# ===================================================================
# SQS QUEUES
# ===================================================================

resource "aws_sqs_queue" "this" {
  for_each = var.queues

  # Validated in variables.tf: a FIFO queue's name (or key, if name is unset)
  # already ends in ".fifo" - no need to append it here.
  name       = coalesce(each.value.name, each.key)
  fifo_queue = each.value.fifo_queue

  content_based_deduplication = each.value.content_based_deduplication

  delay_seconds              = each.value.delay_seconds
  max_message_size           = each.value.max_message_size
  message_retention_seconds  = each.value.message_retention_seconds
  receive_wait_time_seconds  = each.value.receive_wait_time_seconds
  visibility_timeout_seconds = each.value.visibility_timeout_seconds

  sqs_managed_sse_enabled = each.value.kms_master_key_id == null ? each.value.sqs_managed_sse_enabled : null
  kms_master_key_id       = each.value.kms_master_key_id

  redrive_policy = each.value.redrive == null ? null : jsonencode({
    deadLetterTargetArn = aws_sqs_queue.this[each.value.redrive.dead_letter_queue_key].arn
    maxReceiveCount     = each.value.redrive.max_receive_count
  })

  tags = merge(var.tags, each.value.tags, {
    Name = coalesce(each.value.name, each.key)
  })
}

# One policy per queue that has at least one subscription, granting
# sns:SendMessage only to the specific topic ARN(s) that actually subscribe
# to it (via aws:SourceArn), not to SNS in general.
resource "aws_sqs_queue_policy" "sns_publish" {
  for_each = local.topic_arns_by_queue

  queue_url = aws_sqs_queue.this[each.key].url

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowSnsPublishFromSubscribedTopics"
        Effect    = "Allow"
        Principal = { Service = "sns.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.this[each.key].arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = each.value
          }
        }
      }
    ]
  })
}

# ===================================================================
# SNS TOPICS
# ===================================================================

resource "aws_sns_topic" "this" {
  for_each = var.topics

  # Validated in variables.tf: a FIFO topic's name (or key, if name is unset)
  # already ends in ".fifo" - no need to append it here.
  name       = coalesce(each.value.name, each.key)
  fifo_topic = each.value.fifo_topic

  content_based_deduplication = each.value.content_based_deduplication
  display_name                = each.value.display_name
  kms_master_key_id           = each.value.kms_master_key_id

  tags = merge(var.tags, each.value.tags, {
    Name = coalesce(each.value.name, each.key)
  })
}

# ===================================================================
# SNS -> SQS SUBSCRIPTIONS
# ===================================================================

resource "aws_sns_topic_subscription" "this" {
  for_each = var.subscriptions

  topic_arn = aws_sns_topic.this[each.value.topic_key].arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.this[each.value.queue_key].arn

  raw_message_delivery = each.value.raw_message_delivery
  filter_policy        = each.value.filter_policy
  filter_policy_scope  = each.value.filter_policy_scope

  depends_on = [aws_sqs_queue_policy.sns_publish]
}
