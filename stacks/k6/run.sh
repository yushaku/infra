#!/bin/sh
set -eu
cd "$(dirname "$0")"

docker compose up -d influxdb grafana
docker compose run --rm k6 run /scripts/test.js

echo ""
echo "-------------------------------------------------------------------------------------------------------"
echo "| message" "Load testing with Grafana dashboard 🌐  http://localhost:3000/d/k6/k6-load-testing-results |"
echo "-------------------------------------------------------------------------------------------------------"
