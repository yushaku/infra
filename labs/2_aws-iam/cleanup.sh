#!/bin/sh
# Remove everything setup.sh and the lab created. Safe to re-run.
set -u
q() { "$@" >/dev/null 2>&1 || true; }

for user in bob carol; do
  for p in $(aws iam list-user-policies --user-name "$user" --query PolicyNames --output text 2>/dev/null); do
    q aws iam delete-user-policy --user-name "$user" --policy-name "$p"
  done
  for a in $(aws iam list-attached-user-policies --user-name "$user" --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null); do
    q aws iam detach-user-policy --user-name "$user" --policy-arn "$a"
  done
  for k in $(aws iam list-access-keys --user-name "$user" --query 'AccessKeyMetadata[].AccessKeyId' --output text 2>/dev/null); do
    q aws iam delete-access-key --user-name "$user" --access-key-id "$k"
  done
  q aws iam delete-user --user-name "$user"
done

for a in $(aws iam list-attached-role-policies --role-name s3-reader --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null); do
  q aws iam detach-role-policy --role-name s3-reader --policy-arn "$a"
done
q aws iam delete-role --role-name s3-reader
q aws iam delete-policy --policy-arn arn:aws:iam::000000000000:policy/ReadObjects
q aws s3 rb s3://iam-lab --force
rm -rf .lab
echo "Cleaned up"
