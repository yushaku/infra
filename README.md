# Local infrastructure

Copy `.env.example` to `.env`, then start the services you need:

```bash
cp .env.example .env
docker compose up -d minio minio-init
```

MinIO provides:

- S3 API from the host: `http://localhost:9000`
- Web Console: `http://localhost:9001`
- S3 API from another service on the `common` Docker network: `http://minio:9000`

The default local credentials are `minioadmin` / `minioadmin`. Change them in `.env` for anything beyond local development. The `minio-init` service creates the bucket configured by `MINIO_BUCKET` (default: `app`) and then exits successfully.

To let a service from another Compose project connect, attach it to the existing network:

```yaml
services:
  app:
    networks:
      - common

networks:
  common:
    external: true
    name: common
```

Then configure its S3 client with endpoint `http://minio:9000`, the credentials from `.env`, and `MINIO_BUCKET`.

# Other compose stacks

```bash
docker-compose -f docker-compose-ELK.yaml up -d
```
