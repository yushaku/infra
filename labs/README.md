# Labs

AWS learning roadmap (Developer Associate DVA-C03): [aws-roadmap.html](aws-roadmap.html).

One folder per lab, named `<topic>-<name>` (for example `terraform-docker`, `aws-s3-basics`).

Each topic may have a `THEORY.md` (concepts with Mermaid diagrams, best practices, self-check). Read it before the lab.

Each lab has a `README.md` with:

- **Goal**: what the lab teaches.
- **Prerequisites**: services, stacks or emulators to start first.
- **Run** and **Clean up**: the exact commands.

| Lab | Goal |
| --- | --- |
| [aws-foundations](aws-foundations/THEORY.md) | Theory only: accounts, Organizations, regions and AZs, resource scope, shared responsibility, pricing |
| [aws-basics](aws-basics/README.md) | How the AWS CLI and SDK resolve credentials, region and endpoint; ARNs; SigV4 errors |
| [aws-iam](aws-iam/README.md) | IAM policies, explicit deny, resource policies, roles and AssumeRole |
| [terraform-docker](terraform-docker/README.md) | Terraform basics with the Docker provider: images, networks, containers |
