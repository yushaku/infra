// Assume role s3-reader with bob's key, then use the temporary credentials.
// Run: AWS_PROFILE=bob node assume.mjs
import { ListObjectsV2Command, PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { AssumeRoleCommand, GetCallerIdentityCommand, STSClient } from '@aws-sdk/client-sts';

const sts = new STSClient({});
console.log('before  :', (await sts.send(new GetCallerIdentityCommand({}))).Arn);

const { Credentials } = await sts.send(new AssumeRoleCommand({
  RoleArn: 'arn:aws:iam::000000000000:role/s3-reader',
  RoleSessionName: 'bob-node',
  DurationSeconds: 900,
}));
console.log('expires :', Credentials.Expiration.toISOString());

// All three parts are required: key id, secret and session token.
const credentials = {
  accessKeyId: Credentials.AccessKeyId,
  secretAccessKey: Credentials.SecretAccessKey,
  sessionToken: Credentials.SessionToken,
};
const asRole = new STSClient({ credentials });
console.log('after   :', (await asRole.send(new GetCallerIdentityCommand({}))).Arn);

const s3 = new S3Client({ credentials, forcePathStyle: true });
const list = await s3.send(new ListObjectsV2Command({ Bucket: 'iam-lab' }));
console.log('list    :', list.Contents.map((o) => o.Key).join(', '));

try {
  await s3.send(new PutObjectCommand({ Bucket: 'iam-lab', Key: 'hack.txt', Body: 'x' }));
} catch (error) {
  console.log('put     :', error.name);
}
