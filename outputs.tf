# AWS SQS + SNS Module Outputs
#
# Never output a secret value, even marked `sensitive = true`, unless the
# caller genuinely cannot get it any other way. An identifier (ARN, ID,
# self_link) is almost always enough - prefer that to re-exposing a value
# through Terraform state readers that don't need it.

output "queue_arns" {
  description = "Map of logical queue name to its ARN."
  value       = { for k, q in aws_sqs_queue.this : k => q.arn }
}

output "queue_urls" {
  description = "Map of logical queue name to its URL (needed by SQS API clients and IAM resource policies)."
  value       = { for k, q in aws_sqs_queue.this : k => q.url }
}

output "topic_arns" {
  description = "Map of logical topic name to its ARN."
  value       = { for k, t in aws_sns_topic.this : k => t.arn }
}

output "subscription_arns" {
  description = "Map of logical subscription name to its ARN."
  value       = { for k, s in aws_sns_topic_subscription.this : k => s.arn }
}
