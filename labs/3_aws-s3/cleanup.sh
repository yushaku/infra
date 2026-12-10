#!/bin/sh
# Remove everything the lab created. Safe to re-run.
set -u
B=s3-lab
q() { "$@" >/dev/null 2>&1 || true; }

# A versioned bucket must be emptied version by version, delete markers included.
for what in Versions DeleteMarkers; do
  aws s3api list-object-versions --bucket "$B" --query "$what[].[Key,VersionId]" --output text 2>/dev/null |
    while read -r key vid; do
      [ -n "$key" ] && [ "$key" != None ] && q aws s3api delete-object --bucket "$B" --key "$key" --version-id "$vid"
    done
done
q aws s3 rm "s3://$B" --recursive
q aws s3api delete-bucket --bucket "$B"

url=$(aws sqs get-queue-url --queue-name s3-events --query QueueUrl --output text 2>/dev/null) &&
  q aws sqs delete-queue --queue-url "$url"

key=$(aws kms list-aliases --query "Aliases[?AliasName=='alias/s3-lab'].TargetKeyId" --output text 2>/dev/null)
q aws kms delete-alias --alias-name alias/s3-lab
[ -n "$key" ] && [ "$key" != None ] && q aws kms schedule-key-deletion --key-id "$key" --pending-window-in-days 7

# Optional user from part 5.
for k in $(aws iam list-access-keys --user-name s3-reader --query 'AccessKeyMetadata[].AccessKeyId' --output text 2>/dev/null); do
  q aws iam delete-access-key --user-name s3-reader --access-key-id "$k"
done
q aws iam delete-user-policy --user-name s3-reader --policy-name get-object-only
q aws iam delete-user --user-name s3-reader

echo "Cleaned up"
