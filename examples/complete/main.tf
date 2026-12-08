# Each example must independently pass `terraform init -backend=false && terraform validate`
# - this catalog's shared CI only validates the module root, not examples/, so this
# is the only check that catches an example going stale. No real credentials needed.

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
}

# A FIFO order-events topic fanning out to two FIFO queues - one for
# fulfillment (filtered to only "created"/"updated" events, with its own
# dead-letter queue) and one audit queue that receives everything, encrypted
# with a customer-managed KMS key instead of the SQS-managed default.
#
# Every queue subscribed to a FIFO SNS topic must itself be FIFO - this is an
# AWS-level restriction (SNS FIFO topics cannot deliver to standard SQS
# queues), not something this module relaxes.
module "this" {
  source = "../../"

  queues = {
    "order-events.fifo" = {
      fifo_queue                  = true
      content_based_deduplication = true

      redrive = {
        dead_letter_queue_key = "order-events-dlq.fifo"
        max_receive_count     = 5
      }
    }

    "order-events-dlq.fifo" = {
      fifo_queue                  = true
      content_based_deduplication = true
      message_retention_seconds   = 1209600 # 14 days - max retention for investigation
    }

    "order-audit.fifo" = {
      fifo_queue                  = true
      content_based_deduplication = true
      kms_master_key_id           = "alias/order-events"
      sqs_managed_sse_enabled     = false
    }
  }

  topics = {
    "order-events.fifo" = {
      fifo_topic                  = true
      content_based_deduplication = true
      display_name                = "Order events"
    }
  }

  subscriptions = {
    fulfillment = {
      topic_key = "order-events.fifo"
      queue_key = "order-events.fifo"

      filter_policy_scope = "MessageBody"
      filter_policy = jsonencode({
        event_type = ["created", "updated"]
      })
    }

    audit = {
      topic_key = "order-events.fifo"
      queue_key = "order-audit.fifo"
    }
  }

  tags = {
    Environment = "production"
  }
}
