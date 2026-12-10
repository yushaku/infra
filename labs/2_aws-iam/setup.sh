#!/bin/sh
# Create the lab's bucket, objects, users bob and carol, and lab-only profiles:
#   default: emulator admin    bob: IAM user bob (no permissions yet)
#   reader:  assumes role s3-reader using bob's key (the role is created in Phần 6)
# Usage (from labs/aws-iam, after `source ../../emulators/aws/env.sh`):
#   sh setup.sh && export AWS_SHARED_CREDENTIALS_FILE=$PWD/.lab/credentials AWS_CONFIG_FILE=$PWD/.lab/config
set -eu

: "${AWS_CONFIG_FILE:?Run: source ../../emulators/aws/env.sh}"
mkdir -p .lab

aws s3api create-bucket --bucket iam-lab >/dev/null
for key in public/readme.txt users/bob/notes.txt users/carol/notes.txt secret/plan.txt; do
  echo "content of $key" | aws s3 cp - "s3://iam-lab/$key" >/dev/null
done

aws iam create-user --user-name bob >/dev/null
aws iam create-user --user-name carol >/dev/null
set -- $(aws iam create-access-key --user-name bob \
  --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)

cat > .lab/credentials <<EOF
[default]
aws_access_key_id = $(aws configure get aws_access_key_id)
aws_secret_access_key = $(aws configure get aws_secret_access_key)

[bob]
aws_access_key_id = $1
aws_secret_access_key = $2
EOF

cp "$AWS_CONFIG_FILE" .lab/config
cat >> .lab/config <<EOF

[profile bob]
region = us-east-1
endpoint_url = $AWS_ENDPOINT_URL
ca_bundle = $AWS_CA_BUNDLE

[profile reader]
role_arn = arn:aws:iam::000000000000:role/s3-reader
source_profile = bob
role_session_name = bob-cli-$(date +%s)
region = us-east-1
endpoint_url = $AWS_ENDPOINT_URL
ca_bundle = $AWS_CA_BUNDLE
EOF

echo "Ready: bucket iam-lab, users bob and carol, profiles default, bob, reader"
