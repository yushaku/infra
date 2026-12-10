#!/bin/sh
# Create a lab-only credentials and config file with two profiles:
#   default: the running emulator's key (works)
#   broken:  a key the emulator does not know (fails)
# Usage (from labs/aws-basics, after `source ../../emulators/aws/env.sh`):
#   sh profiles.sh && export AWS_SHARED_CREDENTIALS_FILE=$PWD/.lab/credentials AWS_CONFIG_FILE=$PWD/.lab/config
set -eu

: "${AWS_CONFIG_FILE:?Run: source ../../emulators/aws/env.sh}"
mkdir -p .lab

key=$(aws configure get aws_access_key_id)
secret=$(aws configure get aws_secret_access_key)

cat > .lab/credentials <<EOF
[default]
aws_access_key_id = $key
aws_secret_access_key = $secret

[broken]
aws_access_key_id = AKIABROKEN000000
aws_secret_access_key = not-the-real-secret
EOF

cp "$AWS_CONFIG_FILE" .lab/config
cat >> .lab/config <<EOF

[profile broken]
region = ap-southeast-1
endpoint_url = $AWS_ENDPOINT_URL
ca_bundle = $AWS_CA_BUNDLE
EOF

echo "Created .lab/credentials and .lab/config (profiles: default, broken)"
