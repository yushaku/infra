#!/bin/sh
# Delete the queues the lab created. Safe to re-run.
# On real AWS a deleted queue name can only be reused after 60 seconds.
for name in jobs jobs-dlq orders.fifo; do
  url=$(aws sqs get-queue-url --queue-name "$name" --query QueueUrl --output text 2>/dev/null) &&
    aws sqs delete-queue --queue-url "$url" >/dev/null 2>&1
done
echo "Cleaned up"
