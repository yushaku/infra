// Upload and download through presigned URLs, the way a browser would.
// Usage: node presign.mjs   (after `source ../../emulators/aws/env.sh`)
import { S3Client, PutObjectCommand, GetObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

const s3 = new S3Client({ forcePathStyle: true });
const Bucket = "s3-lab";
const Key = "uploads/from-browser.txt";

// 1. Backend signs a PUT URL. No network call happens here.
const putUrl = await getSignedUrl(
  s3,
  new PutObjectCommand({ Bucket, Key, ContentType: "text/plain" }),
  { expiresIn: 300 },
);
console.log("PUT URL :", putUrl.split("?")[0] + "?X-Amz-...");

// 2. "Browser" uploads with plain fetch: no AWS keys, no SDK.
let res = await fetch(putUrl, {
  method: "PUT",
  headers: { "Content-Type": "text/plain" },
  body: "uploaded with a presigned URL\n",
});
console.log("PUT     :", res.status);

// 3. Backend signs a GET URL, "browser" downloads it.
const getUrl = await getSignedUrl(s3, new GetObjectCommand({ Bucket, Key }), { expiresIn: 60 });
res = await fetch(getUrl);
console.log("GET     :", res.status, JSON.stringify(await res.text()));
