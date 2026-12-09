// Print what the SDK resolved (region, credentials) and who AWS thinks you are.
import { GetCallerIdentityCommand, STSClient } from '@aws-sdk/client-sts';

// No region, endpoint or credentials here: the SDK resolves them itself.
const sts = new STSClient({});

try {
  const region = await sts.config.region();
  const credentials = await sts.config.credentials();
  console.log('region  :', region);
  console.log('key     :', credentials.accessKeyId.slice(0, 8) + '...');

  const me = await sts.send(new GetCallerIdentityCommand({}));
  console.log('account :', me.Account);
  console.log('arn     :', me.Arn);
} catch (error) {
  console.log('error   :', error.name, '-', error.message);
  process.exitCode = 1;
}
