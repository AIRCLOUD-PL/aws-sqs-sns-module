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

module "this" {
  source = "../../"

  queues = {
    orders = {}
  }

  topics = {
    orders = {
      display_name = "Orders"
    }
  }

  subscriptions = {
    orders_to_orders_queue = {
      topic_key = "orders"
      queue_key = "orders"
    }
  }
}
