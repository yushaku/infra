# Labs

AWS learning roadmap (Developer Associate DVA-C03): [aws-roadmap.html](aws-roadmap.html).

One folder per lab, named `<topic>-<name>` (for example `terraform-docker`, `aws-s3-basics`).

Each topic may have a `THEORY.md` (concepts with Mermaid diagrams, best practices, self-check). Read it before the lab.

Each lab has a `LAB.md` with:

- **Goal**: what the lab teaches.
- **Prerequisites**: services, stacks or emulators to start first.
- **Run** and **Clean up**: the exact commands.

| Lab | Goal |
| --- | --- |
| [0_aws-foundations](0_aws-foundations/THEORY.md) | Theory only: accounts, Organizations, regions and AZs, resource scope, shared responsibility, pricing |
| [1_aws-basics](1_aws-basics/LAB.md) | How the AWS CLI and SDK resolve credentials, region and endpoint; ARNs; SigV4 errors |
| [2_aws-iam](2_aws-iam/LAB.md) | IAM policies, explicit deny, resource policies, roles and AssumeRole. Theory: [THEORY.md](2_aws-iam/THEORY.md), [COMPANY-DESIGN.md](2_aws-iam/COMPANY-DESIGN.md) |
| [3_aws-s3](3_aws-s3/LAB.md) | S3 keys and prefixes, versioning, SSE-KMS, presigned URLs, lifecycle, events to SQS. Theory: [THEORY.md](3_aws-s3/THEORY.md) |
| [4_aws-dynamodb](4_aws-dynamodb/LAB.md) | DynamoDB keys, Query vs Scan, GSI, consistency and capacity, conditional writes, transactions, TTL. Theory: [THEORY.md](4_aws-dynamodb/THEORY.md) |
| [5_aws-sqs](5_aws-sqs/LAB.md) | SQS message lifecycle and visibility timeout, long polling, delay, DLQ and redrive, FIFO groups and deduplication, idempotent consumers. Theory: [THEORY.md](5_aws-sqs/THEORY.md) |
| [terraform-docker](terraform-docker/LAB.md) | Terraform basics with the Docker provider: images, networks, containers |
