# Point the AWS CLI/SDKs in the current shell at the local AWS Emulator.
# Usage: source scripts/aws-emulator-env.sh
# Undo:  open a new shell (real AWS settings are not restored here).

AWS_EMULATOR_PORT="${AWS_EMULATOR_PORT:-9297}"
_aws_emulator_dir="$HOME/.aws/emulator/$AWS_EMULATOR_PORT"

if [ ! -f "$_aws_emulator_dir/emulator_credentials" ]; then
  echo "AWS Emulator files not found in $_aws_emulator_dir." >&2
  echo "Start it first: scripts/aws-emulator.sh start" >&2
  unset _aws_emulator_dir
  return 1 2>/dev/null || exit 1
fi

# Real credentials in env vars take precedence over the credentials file.
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE AWS_DEFAULT_PROFILE

# Use 127.0.0.1, not localhost: with localhost some SDKs switch S3 to
# virtual-host addressing, which the emulator rejects.
export AWS_ENDPOINT_URL="https://127.0.0.1:$AWS_EMULATOR_PORT"
export AWS_SHARED_CREDENTIALS_FILE="$_aws_emulator_dir/emulator_credentials"
export AWS_CONFIG_FILE="$_aws_emulator_dir/config"
export AWS_CA_BUNDLE="$_aws_emulator_dir/ca.pem"
export NODE_EXTRA_CA_CERTS="$_aws_emulator_dir/ca.pem"
export AWS_EC2_METADATA_DISABLED=true
export AWS_DISABLE_HOST_PREFIX_INJECTION=true
export AWS_REGION=us-east-1
export AWS_DEFAULT_REGION=us-east-1

unset _aws_emulator_dir
echo "AWS CLI/SDK now point at $AWS_ENDPOINT_URL (check: aws sts get-caller-identity -> 000000000000)"
