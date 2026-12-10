#!/bin/sh
# Remove everything the lab created. Safe to re-run.
aws dynamodb delete-table --table-name orders >/dev/null 2>&1 &&
  aws dynamodb wait table-not-exists --table-name orders
echo "Cleaned up"
