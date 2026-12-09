# AWS Emulator

The official [AWS Emulator](https://github.com/aws/aws-emulator) runs AWS APIs (S3, SQS, DynamoDB, ...) locally, with no AWS account. It runs as a standalone container (`docker run`), not through Compose. AWS publishes no prebuilt image, so the script builds `aws-emulator:local` from `Dockerfile` in this folder on first start.

From the repository root:

```bash
emulators/aws/emulator.sh start   # build if needed, run, wait until healthy
source emulators/aws/env.sh       # point AWS CLI/SDKs in this shell at the emulator
aws sts get-caller-identity       # must show Account 000000000000
emulators/aws/emulator.sh stop    # stop; all emulated resources are lost
```

Other commands: `emulators/aws/emulator.sh build` (rebuild to update the emulator) and `emulators/aws/emulator.sh logs`. Set `AWS_EMULATOR_PORT` to use a port other than `9297` for both scripts.

How it works:

- Endpoint: `https://127.0.0.1:9297`, HTTPS with a self-signed certificate, bound to localhost only.
- Each start generates new credentials, an SDK `config` and `ca.pem` in `~/.aws/emulator/9297/`. Old keys stop working after a restart, so source the env script again.
- State lives in memory. Stopping the container deletes every bucket, queue and table.
- Telemetry is turned off (`--telemetry off`).
- Unsupported operations return `501 Not Implemented`. See the fidelity report on the [releases page](https://github.com/aws/aws-emulator/releases).

The env script unsets `AWS_PROFILE` and `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY`/`AWS_SESSION_TOKEN`, and overrides `AWS_CONFIG_FILE`/`AWS_SHARED_CREDENTIALS_FILE` for the current shell only. Open a new shell to use real AWS again. If `aws sts get-caller-identity` shows your real account ID, requests are going to AWS.

Use `127.0.0.1`, not `localhost`, in the endpoint: with `localhost` the JavaScript, Java and Go SDKs put the S3 bucket name in the host name, which the emulator rejects.

## Node.js (`@aws-sdk/client-s3`)

After `source emulators/aws/env.sh`, the SDK reads the endpoint, region and credentials from the environment. The script also sets `NODE_EXTRA_CA_CERTS` so Node.js trusts the certificate.

```js
import { ListBucketsCommand, S3Client } from '@aws-sdk/client-s3';

const s3 = new S3Client({ disableHostPrefix: true });
console.log((await s3.send(new ListBucketsCommand({}))).Buckets);
```
