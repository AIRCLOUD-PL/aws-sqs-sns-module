# AWS SQS + SNS Module Variables
#
# Conventions this catalog follows:
# - A map(object(...)) keyed by a logical name, not a list, for anything the
#   caller might have more than one of - stable keys survive reordering.
# - Validate enums (`validation { condition = contains([...], var.x) }`) instead
#   of discovering a typo at `apply` time against a real API.

variable "queues" {
  description = <<-EOT
    Map of SQS queues to create, keyed by a logical name.

    Each entry supports:
    - name                         (optional, default null) Explicit queue name. Defaults to the
                                    map key. Must end in ".fifo" when fifo_queue is true.
    - fifo_queue                   (optional, default false) Whether this is a FIFO queue.
    - content_based_deduplication  (optional, default false) Deduplicate by message body content.
                                    Only valid when fifo_queue is true.
    - delay_seconds                (optional, default 0) Delivery delay, in seconds (0-900).
    - max_message_size             (optional, default 262144) Max message size, in bytes (up to
                                    262144, the SQS maximum).
    - message_retention_seconds    (optional, default 345600) How long SQS retains a message, in
                                    seconds (60-1209600).
    - receive_wait_time_seconds    (optional, default 0) Long-polling wait time, in seconds (0-20).
    - visibility_timeout_seconds   (optional, default 30) Visibility timeout, in seconds (0-43200).
    - sqs_managed_sse_enabled      (optional, default true) Enable SQS-managed server-side
                                    encryption (SSE-SQS). Secure by default - see README.
    - kms_master_key_id            (optional, default null) KMS key ID/alias/ARN for SSE-KMS
                                    instead of SSE-SQS. When set, sqs_managed_sse_enabled is ignored
                                    by AWS (the two are mutually exclusive at the API level).
    - redrive                      (optional, default null) Object with dead_letter_queue_key (a
                                    key into this same var.queues map) and max_receive_count, to
                                    attach a dead-letter queue redrive policy.
    - tags                         (optional, default {}) Additional tags merged with var.tags.
  EOT
  type = map(object({
    name                        = optional(string, null)
    fifo_queue                  = optional(bool, false)
    content_based_deduplication = optional(bool, false)

    delay_seconds              = optional(number, 0)
    max_message_size           = optional(number, 262144)
    message_retention_seconds  = optional(number, 345600)
    receive_wait_time_seconds  = optional(number, 0)
    visibility_timeout_seconds = optional(number, 30)

    sqs_managed_sse_enabled = optional(bool, true)
    kms_master_key_id       = optional(string, null)

    redrive = optional(object({
      dead_letter_queue_key = string
      max_receive_count     = number
    }), null)

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, q in var.queues : !q.fifo_queue ? true : endswith(coalesce(q.name, k), ".fifo")
    ])
    error_message = "Every FIFO queue (fifo_queue = true) must have a name (or, if name is unset, a map key) ending in \".fifo\"."
  }

  validation {
    condition = alltrue([
      for k, q in var.queues : !q.content_based_deduplication ? true : q.fifo_queue
    ])
    error_message = "content_based_deduplication is only valid when fifo_queue is also true."
  }

  validation {
    condition = alltrue([
      for k, q in var.queues : q.redrive == null ? true : q.redrive.max_receive_count >= 1
    ])
    error_message = "redrive.max_receive_count, when set, must be at least 1."
  }

  validation {
    condition = alltrue([
      for k, q in var.queues : q.kms_master_key_id == null ? true : !q.sqs_managed_sse_enabled
    ])
    error_message = "sqs_managed_sse_enabled and kms_master_key_id are mutually exclusive on AWS's side - set sqs_managed_sse_enabled = false explicitly when kms_master_key_id is set, to make the choice of SSE-KMS over SSE-SQS deliberate rather than accidental."
  }
}

variable "topics" {
  description = <<-EOT
    Map of SNS topics to create, keyed by a logical name.

    Each entry supports:
    - name                         (optional, default null) Explicit topic name. Defaults to the
                                    map key. Must end in ".fifo" when fifo_topic is true.
    - fifo_topic                   (optional, default false) Whether this is a FIFO topic.
    - content_based_deduplication  (optional, default false) Deduplicate by message body content.
                                    Only valid when fifo_topic is true.
    - display_name                 (optional, default null) Display name shown in SMS deliveries.
    - kms_master_key_id             (optional, default "alias/aws/sns") KMS key ID/alias/ARN for
                                    server-side encryption. Defaults to the AWS-managed SNS key -
                                    secure by default, see README. Set to null for no encryption.
    - tags                         (optional, default {}) Additional tags merged with var.tags.
  EOT
  type = map(object({
    name                        = optional(string, null)
    fifo_topic                  = optional(bool, false)
    content_based_deduplication = optional(bool, false)
    display_name                = optional(string, null)
    kms_master_key_id           = optional(string, "alias/aws/sns")
    tags                        = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, t in var.topics : !t.fifo_topic ? true : endswith(coalesce(t.name, k), ".fifo")
    ])
    error_message = "Every FIFO topic (fifo_topic = true) must have a name (or, if name is unset, a map key) ending in \".fifo\"."
  }

  validation {
    condition = alltrue([
      for k, t in var.topics : !t.content_based_deduplication ? true : t.fifo_topic
    ])
    error_message = "content_based_deduplication is only valid when fifo_topic is also true."
  }
}

variable "subscriptions" {
  description = <<-EOT
    Map of SNS-to-SQS subscriptions to create, keyed by a logical name.

    Each entry supports:
    - topic_key              (required) Key into var.topics - the topic to subscribe to.
    - queue_key              (required) Key into var.queues - the queue that receives the topic's
                              messages.
    - raw_message_delivery   (optional, default true) Deliver the raw message body to SQS instead
                              of wrapping it in an SNS JSON envelope.
    - filter_policy          (optional, default null) JSON-encoded SNS filter policy, to receive
                              only a subset of the topic's messages.
    - filter_policy_scope    (optional, default null) "MessageAttributes" or "MessageBody" - which
                              part of the message filter_policy is evaluated against.

    This module also creates the SQS queue policy statement each subscribed queue needs to let its
    topic(s) deliver to it - callers never need to write that policy by hand.
  EOT
  type = map(object({
    topic_key = string
    queue_key = string

    raw_message_delivery = optional(bool, true)
    filter_policy        = optional(string, null)
    filter_policy_scope  = optional(string, null)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, s in var.subscriptions : s.filter_policy_scope == null ? true : contains(["MessageAttributes", "MessageBody"], s.filter_policy_scope)
    ])
    error_message = "filter_policy_scope, when set, must be \"MessageAttributes\" or \"MessageBody\"."
  }
}

variable "tags" {
  description = "Tags applied to every resource created by this module, merged with each queue's/topic's own tags."
  type        = map(string)
  default     = {}
}
