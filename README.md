<p align="center">
  <a href="https://aircloud.com.pl"><img src=".github/assets/banner.png" alt="AIRCLOUD: DevOps, cloud and AI engineering" width="100%"></a>
</p>

# aws-sqs-sns-module

**AWS SQS + SNS Terraform module — queues, topics and SNS→SQS subscriptions, aws 6.x, CI-validated.**

[![CI](https://github.com/AIRCLOUD-PL/aws-sqs-sns-module/actions/workflows/ci.yml/badge.svg)](https://github.com/AIRCLOUD-PL/aws-sqs-sns-module/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/AIRCLOUD-PL/aws-sqs-sns-module?sort=semver)](https://github.com/AIRCLOUD-PL/aws-sqs-sns-module/releases)

This Terraform module creates SQS queues (`aws_sqs_queue`), SNS topics (`aws_sns_topic`), and SNS→SQS subscriptions (`aws_sns_topic_subscription`) — including the SQS queue policy each subscribed queue needs to accept delivery from its topic(s), so callers never hand-write that policy.

## Features

- **Any number of queues, topics and subscriptions in one call**: `queues`, `topics` and `subscriptions` are all maps keyed by logical name.
- **Dead-letter queues without hand-written JSON**: a queue's `redrive` block references another queue in the same `queues` map by key; the module builds the `redrive_policy` JSON and resolves the dead-letter queue's ARN.
- **Queue policy generated automatically**: every queue that appears as a `queue_key` in `subscriptions` gets an `aws_sqs_queue_policy` scoped to exactly the topic ARN(s) that subscribe to it (via `aws:SourceArn`), not a blanket "any SNS topic can publish" policy.
- **FIFO support with real validation**: `fifo_queue`/`fifo_topic` are checked against the name actually ending in `.fifo`, and `content_based_deduplication` is checked against FIFO being enabled — both AWS-level requirements, caught at `plan` time.
- **Message filtering**: `filter_policy` / `filter_policy_scope` on a subscription let a queue receive only a relevant subset of a topic's messages.

## Usage

Pin the module to a release tag:

```hcl
module "orders" {
  source = "git::https://github.com/AIRCLOUD-PL/aws-sqs-sns-module.git?ref=v1.0.0"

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
```

All inputs and outputs are listed in the generated reference below ([Inputs](#inputs), [Outputs](#outputs)). Worked examples live in [`examples/`](examples/).

## Design notes

### SNS FIFO topics require FIFO queues

This is an AWS-level restriction, not something this module relaxes: an SNS FIFO topic can only deliver to SQS FIFO queues, never to a standard queue. If `subscriptions` pairs a FIFO `topic_key` with a non-FIFO `queue_key`, Terraform will not catch it at `plan` time (that would require a cross-variable check this catalog's minimum Terraform version doesn't support) - it will fail at `apply` against the real API. See the [complete example](./examples/complete/) for a working FIFO topic → FIFO queue(s) setup, including a FIFO dead-letter queue (a FIFO queue's DLQ must also be FIFO).

### Queue policy is additive, not a template you can override

`aws_sqs_queue_policy.sns_publish` is generated entirely from `subscriptions`; there is no escape hatch to add extra statements to it in v1.0.0. If a queue needs other principals or statements beyond SNS delivery, manage a separate `aws_sqs_queue_policy`-equivalent outside this module, or request it as a feature here rather than hand-editing generated state.

## Security Features

- **Encryption on by default**: queues default to `sqs_managed_sse_enabled = true` (SSE-SQS); topics default `kms_master_key_id` to `"alias/aws/sns"`, the AWS-managed SNS key, rather than leaving topics unencrypted.
- **No accidental double-encryption config**: a queue can't set `kms_master_key_id` while leaving `sqs_managed_sse_enabled` at its default `true` — the two are mutually exclusive on AWS's side, and this module requires the caller to explicitly set `sqs_managed_sse_enabled = false` when choosing SSE-KMS, rather than silently picking one.
- **Least-privilege queue policy**: the generated `aws_sqs_queue_policy` grants `sqs:SendMessage` to `sns.amazonaws.com` scoped by `aws:SourceArn` to the specific subscribed topic ARN(s) — never a wildcard principal or resource.

## Examples

See the [examples](./examples/) directory for complete usage examples:

- [Basic](./examples/basic/) — one standard queue, one topic, one subscription.
- [Complete](./examples/complete/) — a FIFO topic fanning out to a FIFO fulfillment queue (with message filtering and its own FIFO dead-letter queue) and a FIFO audit queue encrypted with a customer-managed KMS key.

## Contributing

See the [catalog-wide contribution guide](https://github.com/AIRCLOUD-PL/.github/blob/main/.github/CONTRIBUTING.md) — this repo inherits it automatically and doesn't need its own copy.

## License

MIT — see [LICENSE](LICENSE).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_sns_topic.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_subscription.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [aws_sqs_queue.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue) | resource |
| [aws_sqs_queue_policy.sns_publish](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue_policy) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_queues"></a> [queues](#input\_queues) | Map of SQS queues to create, keyed by a logical name.<br/><br/>Each entry supports:<br/>- name                         (optional, default null) Explicit queue name. Defaults to the<br/>                                map key. Must end in ".fifo" when fifo\_queue is true.<br/>- fifo\_queue                   (optional, default false) Whether this is a FIFO queue.<br/>- content\_based\_deduplication  (optional, default false) Deduplicate by message body content.<br/>                                Only valid when fifo\_queue is true.<br/>- delay\_seconds                (optional, default 0) Delivery delay, in seconds (0-900).<br/>- max\_message\_size             (optional, default 262144) Max message size, in bytes (up to<br/>                                262144, the SQS maximum).<br/>- message\_retention\_seconds    (optional, default 345600) How long SQS retains a message, in<br/>                                seconds (60-1209600).<br/>- receive\_wait\_time\_seconds    (optional, default 0) Long-polling wait time, in seconds (0-20).<br/>- visibility\_timeout\_seconds   (optional, default 30) Visibility timeout, in seconds (0-43200).<br/>- sqs\_managed\_sse\_enabled      (optional, default true) Enable SQS-managed server-side<br/>                                encryption (SSE-SQS). Secure by default - see README.<br/>- kms\_master\_key\_id            (optional, default null) KMS key ID/alias/ARN for SSE-KMS<br/>                                instead of SSE-SQS. When set, sqs\_managed\_sse\_enabled is ignored<br/>                                by AWS (the two are mutually exclusive at the API level).<br/>- redrive                      (optional, default null) Object with dead\_letter\_queue\_key (a<br/>                                key into this same var.queues map) and max\_receive\_count, to<br/>                                attach a dead-letter queue redrive policy.<br/>- tags                         (optional, default {}) Additional tags merged with var.tags. | <pre>map(object({<br/>    name                        = optional(string, null)<br/>    fifo_queue                  = optional(bool, false)<br/>    content_based_deduplication = optional(bool, false)<br/><br/>    delay_seconds              = optional(number, 0)<br/>    max_message_size           = optional(number, 262144)<br/>    message_retention_seconds  = optional(number, 345600)<br/>    receive_wait_time_seconds  = optional(number, 0)<br/>    visibility_timeout_seconds = optional(number, 30)<br/><br/>    sqs_managed_sse_enabled = optional(bool, true)<br/>    kms_master_key_id       = optional(string, null)<br/><br/>    redrive = optional(object({<br/>      dead_letter_queue_key = string<br/>      max_receive_count     = number<br/>    }), null)<br/><br/>    tags = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_subscriptions"></a> [subscriptions](#input\_subscriptions) | Map of SNS-to-SQS subscriptions to create, keyed by a logical name.<br/><br/>Each entry supports:<br/>- topic\_key              (required) Key into var.topics - the topic to subscribe to.<br/>- queue\_key              (required) Key into var.queues - the queue that receives the topic's<br/>                          messages.<br/>- raw\_message\_delivery   (optional, default true) Deliver the raw message body to SQS instead<br/>                          of wrapping it in an SNS JSON envelope.<br/>- filter\_policy          (optional, default null) JSON-encoded SNS filter policy, to receive<br/>                          only a subset of the topic's messages.<br/>- filter\_policy\_scope    (optional, default null) "MessageAttributes" or "MessageBody" - which<br/>                          part of the message filter\_policy is evaluated against.<br/><br/>This module also creates the SQS queue policy statement each subscribed queue needs to let its<br/>topic(s) deliver to it - callers never need to write that policy by hand. | <pre>map(object({<br/>    topic_key = string<br/>    queue_key = string<br/><br/>    raw_message_delivery = optional(bool, true)<br/>    filter_policy        = optional(string, null)<br/>    filter_policy_scope  = optional(string, null)<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every resource created by this module, merged with each queue's/topic's own tags. | `map(string)` | `{}` | no |
| <a name="input_topics"></a> [topics](#input\_topics) | Map of SNS topics to create, keyed by a logical name.<br/><br/>Each entry supports:<br/>- name                         (optional, default null) Explicit topic name. Defaults to the<br/>                                map key. Must end in ".fifo" when fifo\_topic is true.<br/>- fifo\_topic                   (optional, default false) Whether this is a FIFO topic.<br/>- content\_based\_deduplication  (optional, default false) Deduplicate by message body content.<br/>                                Only valid when fifo\_topic is true.<br/>- display\_name                 (optional, default null) Display name shown in SMS deliveries.<br/>- kms\_master\_key\_id             (optional, default "alias/aws/sns") KMS key ID/alias/ARN for<br/>                                server-side encryption. Defaults to the AWS-managed SNS key -<br/>                                secure by default, see README. Set to null for no encryption.<br/>- tags                         (optional, default {}) Additional tags merged with var.tags. | <pre>map(object({<br/>    name                        = optional(string, null)<br/>    fifo_topic                  = optional(bool, false)<br/>    content_based_deduplication = optional(bool, false)<br/>    display_name                = optional(string, null)<br/>    kms_master_key_id           = optional(string, "alias/aws/sns")<br/>    tags                        = optional(map(string), {})<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_queue_arns"></a> [queue\_arns](#output\_queue\_arns) | Map of logical queue name to its ARN. |
| <a name="output_queue_urls"></a> [queue\_urls](#output\_queue\_urls) | Map of logical queue name to its URL (needed by SQS API clients and IAM resource policies). |
| <a name="output_subscription_arns"></a> [subscription\_arns](#output\_subscription\_arns) | Map of logical subscription name to its ARN. |
| <a name="output_topic_arns"></a> [topic\_arns](#output\_topic\_arns) | Map of logical topic name to its ARN. |
<!-- END_TF_DOCS -->
