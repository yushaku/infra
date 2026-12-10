// Long-polling worker: process, delete on success, leave failures for retry/DLQ.
// Skips duplicates by business ID (in memory here; use a DynamoDB conditional write in real code).
// Usage: node consumer.mjs   (stops after 45 seconds)
import {
  SQSClient, GetQueueUrlCommand, ReceiveMessageCommand, DeleteMessageCommand,
} from "@aws-sdk/client-sqs";

const sqs = new SQSClient({});
const { QueueUrl } = await sqs.send(new GetQueueUrlCommand({ QueueName: "jobs" }));
const done = new Set();
const stopAt = Date.now() + 45_000;
const t = () => `${Math.round((45_000 - (stopAt - Date.now())) / 1000)}s`.padStart(4);

while (Date.now() < stopAt) {
  const { Messages = [] } = await sqs.send(new ReceiveMessageCommand({
    QueueUrl,
    MaxNumberOfMessages: 10,
    WaitTimeSeconds: 5, // long polling
    MessageSystemAttributeNames: ["ApproximateReceiveCount"],
  }));

  for (const m of Messages) {
    const count = m.Attributes?.ApproximateReceiveCount;
    try {
      const job = JSON.parse(m.Body); // throws on the poison message
      if (done.has(job.orderId)) {
        console.log(t(), `skip duplicate ${job.orderId}`);
      } else {
        done.add(job.orderId);
        console.log(t(), `processed ${job.orderId} (receive #${count})`);
      }
      await sqs.send(new DeleteMessageCommand({ QueueUrl, ReceiptHandle: m.ReceiptHandle }));
    } catch (err) {
      // Not deleted: it becomes visible again after the visibility timeout.
      console.log(t(), `FAILED "${m.Body}" (receive #${count}): ${err.name}`);
    }
  }
}
console.log("stopped");
