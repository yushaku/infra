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

## S3 client configuration

Use these values in any S3-compatible package:

| Setting | From the host | From a container on `common` |
| --- | --- | --- |
| Endpoint | `http://localhost:9000` | `http://minio:9000` |
| Region | `us-east-1` | `us-east-1` |
| Access key ID | `MINIO_ROOT_USER` | `MINIO_ROOT_USER` |
| Secret access key | `MINIO_ROOT_PASSWORD` | `MINIO_ROOT_PASSWORD` |
| Bucket | `MINIO_BUCKET` (default `app`) | `MINIO_BUCKET` (default `app`) |
| TLS/SSL | disabled | disabled |
| Path-style addressing | enabled (`true`) | enabled (`true`) |

The endpoint must be the S3 API on port `9000`; port `9001` is only for the Web Console. Inside a container, `localhost` points back to that container, so use the Docker service name `minio` instead.

### Node.js (`@aws-sdk/client-s3`)

Install the package in the application service:

```bash
npm install @aws-sdk/client-s3
```

Create the client with the endpoint appropriate for where the service runs:

```js
import { PutObjectCommand, S3Client } from '@aws-sdk/client-s3';

const s3 = new S3Client({
  endpoint: process.env.S3_ENDPOINT ?? 'http://minio:9000',
  region: process.env.S3_REGION ?? 'us-east-1',
  forcePathStyle: process.env.S3_FORCE_PATH_STYLE !== 'false',
  credentials: {
    accessKeyId: process.env.S3_ACCESS_KEY_ID,
    secretAccessKey: process.env.S3_SECRET_ACCESS_KEY,
  },
});

await s3.send(new PutObjectCommand({
  Bucket: process.env.S3_BUCKET ?? 'app',
  Key: 'uploads/example.txt',
  Body: Buffer.from('hello MinIO'),
  ContentType: 'text/plain',
}));
```

Recommended application environment:

```dotenv
S3_ENDPOINT=http://minio:9000
S3_REGION=us-east-1
S3_ACCESS_KEY_ID=minioadmin
S3_SECRET_ACCESS_KEY=minioadmin
S3_BUCKET=app
S3_FORCE_PATH_STYLE=true
```

For an application running directly on the host, change only `S3_ENDPOINT` to `http://localhost:9000`. Do not commit real credentials; the values above are for local development only.

# Other compose stacks

```bash
docker-compose -f docker-compose-ELK.yaml up -d
```
