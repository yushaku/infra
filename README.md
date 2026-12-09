# Local infrastructure

| Folder | What lives there |
| --- | --- |
| `compose.yml`, `config/` | Shared services that apps connect to: Redis, Postgres, RustFS, MongoDB |
| `stacks/<name>/` | Optional stacks started on demand. Each folder holds its `compose.yml` and every file it mounts |
| `emulators/<name>/` | Cloud emulators run as standalone containers |
| `labs/<name>/` | Learning labs, see [labs/README.md](labs/README.md) |

Keep each stack, emulator and lab self-contained: removing its folder removes it completely.

## Shared services

Every value in `compose.yml` has a default, so `.env` is optional. Start the services you need:

```bash
docker compose up -d rustfs
```

Copy `.env.example` to `.env` only when you want to override a value (ports, credentials, Postgres database names):

RustFS provides:

- S3 API from the host: `http://localhost:9000`
- Web Console: `http://localhost:9001/rustfs/console/`
- S3 API from another service on the `common` Docker network: `http://rustfs:9000`

The default local credentials are `rustfsadmin` / `rustfsadmin`. Change them in `.env` for anything beyond local development. On startup the container creates every bucket listed in `config/rustfs/buckets.json` (default: `app`) and blocks public access to them.

Object data lives in the `rustfs-data` Docker volume. The image runs as UID/GID `10001` and does not change ownership of mounts, so a bind mount (for example `./.docker/rustfs:/data`) needs `chown -R 10001:10001` on the host first.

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

Then configure its S3 client with endpoint `http://rustfs:9000`, the credentials from `.env`, and a bucket from `config/rustfs/buckets.json`.

### S3 client configuration

Use these values in any S3-compatible package:

| Setting | From the host | From a container on `common` |
| --- | --- | --- |
| Endpoint | `http://localhost:9000` | `http://rustfs:9000` |
| Region | `us-east-1` | `us-east-1` |
| Access key ID | `RUSTFS_ACCESS_KEY` | `RUSTFS_ACCESS_KEY` |
| Secret access key | `RUSTFS_SECRET_KEY` | `RUSTFS_SECRET_KEY` |
| Bucket | from `config/rustfs/buckets.json` (default `app`) | from `config/rustfs/buckets.json` (default `app`) |
| TLS/SSL | disabled | disabled |
| Path-style addressing | enabled (`true`) | enabled (`true`) |

The endpoint must be the S3 API on port `9000`; port `9001` is only for the Web Console. Inside a container, `localhost` points back to that container, so use the Docker service name `rustfs` instead.

#### Node.js (`@aws-sdk/client-s3`)

Install the package in the application service:

```bash
npm install @aws-sdk/client-s3
```

Create the client with the endpoint appropriate for where the service runs:

```js
import { PutObjectCommand, S3Client } from '@aws-sdk/client-s3';

const s3 = new S3Client({
  endpoint: process.env.S3_ENDPOINT ?? 'http://rustfs:9000',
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
  Body: Buffer.from('hello RustFS'),
  ContentType: 'text/plain',
}));
```

Recommended application environment:

```dotenv
S3_ENDPOINT=http://rustfs:9000
S3_REGION=us-east-1
S3_ACCESS_KEY_ID=rustfsadmin
S3_SECRET_ACCESS_KEY=rustfsadmin
S3_BUCKET=app
S3_FORCE_PATH_STYLE=true
```

For an application running directly on the host, change only `S3_ENDPOINT` to `http://localhost:9000`. Do not commit real credentials; the values above are for local development only.

### MongoDB

Start it with `docker compose up -d mongodb`. It listens on `127.0.0.1:27017` only (not on `0.0.0.0`), with authentication enabled:

| Setting | From the host | From a container on `common` |
| --- | --- | --- |
| URI | `mongodb://mongo:mongo@localhost:27017/app?authSource=admin` | `mongodb://mongo:mongo@mongodb:27017/app?authSource=admin` |
| User / password | `MONGO_USER` / `MONGO_PASS` | `MONGO_USER` / `MONGO_PASS` |
| Database | `MONGO_DB` (default `app`) | `MONGO_DB` (default `app`) |

`authSource=admin` is required because the root user lives in the `admin` database. Data lives in `.docker/mongodb`; changing `MONGO_USER` or `MONGO_PASS` only takes effect on an empty data directory, so set them in `.env` before the first start (or remove that folder to reinitialize).

## Stacks

Each stack reads its own `.env` next to its `compose.yml` (copy `.env.example` when present).

```bash
docker compose -f stacks/elk/compose.yml up -d          # Elasticsearch + Kibana
docker compose -f stacks/kafka/compose.yml up -d        # Kafka + Kafka UI
docker compose -f stacks/monitoring/compose.yml up -d   # Prometheus, InfluxDB, Grafana, CouchDB
stacks/k6/run.sh                                        # k6 load test with Grafana dashboard
```

## Emulators

- [AWS Emulator](emulators/aws/README.md): official local AWS APIs.
