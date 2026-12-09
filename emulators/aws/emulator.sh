#!/bin/sh
# Build and run the official AWS Emulator (https://github.com/aws/aws-emulator).
# Usage: emulators/aws/emulator.sh build|start|stop|logs
set -eu

DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE=aws-emulator:local
PORT="${AWS_EMULATOR_PORT:-9297}"
# Extra instances on other ports get their own container name.
NAME=aws-emulator
[ "$PORT" = 9297 ] || NAME="aws-emulator-$PORT"

case "$(uname -m)" in
  arm64 | aarch64) ARCH=aarch64 ;;
  *) ARCH=x86_64 ;;
esac

case "${1:-}" in
  build)
    docker build --build-arg EMULATOR_ARCH="$ARCH" -t "$IMAGE" "$DIR"
    ;;
  start)
    docker image inspect "$IMAGE" >/dev/null 2>&1 || "$0" build
    mkdir -p "$HOME/.aws/emulator"
    # The port is written into the generated config and presigned URLs, so the
    # host port, container port and `-p` must match. HOME is the host HOME so
    # paths in the generated config are valid on the host.
    docker run -d --rm --name "$NAME" --memory=2g --memory-swap=2g \
      -p "127.0.0.1:$PORT:$PORT" \
      -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
      "$IMAGE" -p "$PORT" --telemetry off
    i=0
    until curl -sf --cacert "$HOME/.aws/emulator/$PORT/ca.pem" "https://127.0.0.1:$PORT/__admin/health" >/dev/null 2>&1; do
      i=$((i + 1))
      [ "$i" -ge 30 ] && { echo "AWS Emulator not healthy after 30s, see: $0 logs" >&2; exit 1; }
      sleep 1
    done
    echo "AWS Emulator ready on https://127.0.0.1:$PORT"
    echo "Next: source emulators/aws/env.sh"
    ;;
  stop)
    # State is in memory: stopping deletes every emulated resource.
    docker stop "$NAME"
    ;;
  logs)
    docker logs -f "$NAME"
    ;;
  *)
    echo "Usage: $0 build|start|stop|logs" >&2
    exit 1
    ;;
esac
