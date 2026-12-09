# terraform-docker

**Goal**: learn the Terraform workflow (`init`, `plan`, `apply`, `destroy`) with the Docker provider. The lab builds an nginx gateway in front of a UI and a Python API, on an `edge` network and an internal `backend` network.

**Prerequisites**: Docker and Terraform >= 1.6.

**Run** (from this folder):

```bash
terraform init
terraform apply
```

Then open `http://localhost:8080` (change with `-var port=...`).

**Clean up**:

```bash
terraform destroy
```
