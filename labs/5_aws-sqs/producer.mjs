// Send 5 jobs in one batch. One of them is not valid JSON (a "poison" message).
// Usage: node producer.mjs
import { SQSClient, GetQueueUrlCommand, SendMessageBatchCommand } from "@aws-sdk/client-sqs";

const sqs = new SQSClient({});
const { QueueUrl } = await sqs.send(new GetQueueUrlCommand({ QueueName: "jobs" }));

const bodies = [
  { orderId: "A001", job: "email" },
  { orderId: "A002", job: "email" },
  "this is not json",
  { orderId: "A003", job: "email" },
  { orderId: "A001", job: "email" }, // same business ID as the first one: a duplicate
];

const res = await sqs.send(new SendMessageBatchCommand({
  QueueUrl,
  Entries: bodies.map((b, i) => ({
    Id: `m${i}`,
    MessageBody: typeof b === "string" ? b : JSON.stringify(b),
  })),
}));
console.log("sent:", res.Successful?.length ?? 0, "failed:", res.Failed?.length ?? 0);
