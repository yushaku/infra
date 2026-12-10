// Same table, through the Document Client: plain JS values instead of {"S": ...}.
// Usage: node sdk.mjs   (after `source ../../emulators/aws/env.sh` and the CLI parts of LAB.md)
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, QueryCommand, PutCommand } from "@aws-sdk/lib-dynamodb";

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));

// 1. Latest 2 orders of c1 (sort key descending), skipping the PROFILE item.
const latest = await ddb.send(new QueryCommand({
  TableName: "orders",
  KeyConditionExpression: "customerId = :c AND begins_with(orderId, :y)",
  ExpressionAttributeValues: { ":c": "c1", ":y": "2026-" },
  ScanIndexForward: false,
  Limit: 2,
}));
console.log("latest  :", latest.Items.map((i) => `${i.orderId} ${i.status} ${i.total}`));

// 2. Create-only write: the second run fails with ConditionalCheckFailedException.
try {
  await ddb.send(new PutCommand({
    TableName: "orders",
    Item: { customerId: "c3", orderId: "2026-12-09#A011", status: "PENDING", total: 10 },
    ConditionExpression: "attribute_not_exists(orderId)",
  }));
  console.log("put c3  : created");
} catch (err) {
  console.log("put c3  :", err.name);
}
