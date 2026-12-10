# Lab 3: Amazon S3

## Goal

Thực hành những gì đã đọc trong [THEORY.md](THEORY.md): key và prefix, metadata, versioning, mã hoá, presigned URL, lifecycle, sự kiện sang SQS.

Skill DVA-C03: **1.3.1** (chọn và dùng kho lưu dữ liệu), **2.1.4** (presigned URL, quyền truy cập), **2.2.1** (mã hoá dữ liệu khi lưu).

**Cách làm:** bạn tự chạy từng lệnh, rồi điền output vào ô `Kết quả của bạn` và trả lời câu hỏi **Quan sát** ngay dưới. Một số tính năng có thể chưa được emulator hỗ trợ đầy đủ. Nếu lệnh trả `501` hoặc không ra kết quả như lý thuyết, ghi lại nguyên văn: đó cũng là một kết quả.

## Prerequisites

Làm xong `2_aws-iam`. Chạy từ thư mục `labs/3_aws-s3`:

```bash
cd labs/3_aws-s3
../../emulators/aws/emulator.sh start
source ../../emulators/aws/env.sh

pnpm install

aws sts get-caller-identity --query Account
```

- account phải là: `000000000000`

## Run

### Phần 1: Bucket, key và prefix

```bash
aws s3api create-bucket --bucket s3-lab
aws s3 cp files/hello.txt s3://s3-lab/uploads/2026/hello.txt
aws s3 cp files/hello.txt s3://s3-lab/uploads/2027/hello.txt
aws s3 cp files/hello.txt s3://s3-lab/README.txt

aws s3api list-objects-v2 --bucket s3-lab --query 'Contents[].Key'
aws s3api list-objects-v2 \
  --bucket s3-lab \
  --prefix uploads/\
  --delimiter / \
  --query 'CommonPrefixes[].Prefix'

aws s3 ls s3://s3-lab/
```

**Đọc lệnh**


| Phần                                    | Ý nghĩa                                                                                                                      |
| --------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `s3api create-bucket --bucket s3-lab`   | Tạo bucket. Ở `us-east-1` không cần thêm gì; region khác phải có `--create-bucket-configuration LocationConstraint=<region>` |
| `aws s3 cp <file> s3://bucket/key`      | Upload file lên đúng key đó. Không cần tạo "thư mục" trước                                                                   |
| `s3api list-objects-v2 --bucket s3-lab` | Liệt kê object (API `ListObjectsV2`)                                                                                         |
| `--query 'Contents[].Key'`              | Chỉ lấy tên key của mỗi object                                                                                               |
| `--prefix uploads/`                     | Chỉ lấy key bắt đầu bằng `uploads/`                                                                                          |
| `--delimiter /`                         | Gom các key có thêm `/` phía sau prefix thành `CommonPrefixes`, trông như thư mục con                                        |
| `aws s3 ls s3://s3-lab/`                | Lệnh tiện lợi, hiện prefix dạng `PRE uploads/`                                                                               |


Kết quả của bạn:**Quan sát**

1. Lệnh liệt kê đầu tiên trả mấy key? Có key nào tên `uploads/` không?

```bash
aws s3api list-objects-v2 --bucket s3-lab --query 'Contents[].Key'

[
    "README.txt",
    "uploads/2026/hello.txt",
    "uploads/2027/hello.txt"
]
```

1. `CommonPrefixes` gồm những gì? Vì sao `hello.txt` không xuất hiện ở đó?

```bash
aws s3api list-objects-v2 \
--bucket s3-lab \
--prefix uploads/ \ 
--delimiter / \
--query 'CommonPrefixes[].Prefix'

# output
[
    "uploads/2026/",
    "uploads/2027/"
]
```

- vì có `delimiter /`  nó gôm các key có prefix `/` , nên nó loại `hello.txt`

### Phần 2: Metadata và mã hoá mặc định

```css
aws s3api put-object \
--bucket s3-lab \
--key docs/note.txt \
--body files/hello.txt \
--content-type text/plain \
--metadata author=me,project=s3-lab

aws s3api head-object --bucket s3-lab --key docs/note.txt
```

**Đọc lệnh**


| Phần                                  | Ý nghĩa                                                                                   |
| ------------------------------------- | ----------------------------------------------------------------------------------------- |
| `s3api put-object`                    | API `PutObject`: ghi một object, cho chỉnh từng tham số                                   |
| `--body files/hello.txt`              | File nội dung. Ở đây **không** có `file://`, vì body là file nhị phân chứ không phải JSON |
| `--content-type text/plain`           | Metadata hệ thống, trình duyệt dựa vào nó để hiển thị file                                |
| `--metadata author=me,project=s3-lab` | Metadata tự đặt, lưu thành header `x-amz-meta-author`...                                  |
| `\` cuối dòng                         | Lệnh còn tiếp ở dòng dưới                                                                 |
| `s3api head-object`                   | Lấy metadata **không tải nội dung**                                                       |


Kết quả của bạn:

```bash
aws s3api put-object \
--bucket s3-lab \
--key docs/note.txt \
--body files/hello.txt \
--content-type text/plain \
--metadata author=me,project=s3-lab

{
    "ETag": "\"b1ab832517cee866b75965e5e8f7c81c\"",
    "ChecksumCRC64NVME": "QeHzcn2X3n4=",
    "ChecksumType": "FULL_OBJECT",
    "ServerSideEncryption": "AES256"
}
```

**Quan sát**

1. `ContentType`, `Metadata`, `ETag` là gì?
2. Bạn không yêu cầu mã hoá. Trường `ServerSideEncryption` có giá trị gì? Đối chiếu THEORY mục 5.

### Phần 3: Block Public Access

```bash
aws s3api get-public-access-block --bucket s3-lab
```

Kết quả của bạn:

```text
{
    "PublicAccessBlockConfiguration": {
        "BlockPublicAcls": true,
        "IgnorePublicAcls": true,
        "BlockPublicPolicy": true,
        "RestrictPublicBuckets": true
    }
}
```

**Quan sát**

1. 4 công tắc đang `true` hay `false`? Có khớp với "mặc định bật từ 4/2023" không?

- tẩt cả đều true và khớp với mặc định



### Phần 4: Versioning và delete marker

```bash
aws s3api put-bucket-versioning \
 --bucket s3-lab \
 --versioning-configuration Status=Enabled

aws s3api get-bucket-versioning --bucket s3-lab
# {
#    "Status": "Enabled"
# }

echo "v1" | aws s3 cp - s3://s3-lab/report.txt
echo "v2" | aws s3 cp - s3://s3-lab/report.txt
aws s3api list-object-versions \
  --bucket s3-lab \
  --prefix report.txt \
  --query 'Versions[].[VersionId,IsLatest]' \
  --output json
```

**kết quả**

```json
[
    ["SEqyu6tQXV8H4GY2Cnli3G4SheoK1jc7",true],
    ["XLwGq0ecrbFA7oIh3deBCjkdcOipS0p9",false]
]
```

Giờ xoá file rồi thử đọc lại:

```bash
aws s3 rm s3://s3-lab/report.txt

aws s3 cp s3://s3-lab/report.txt -
# download failed: s3://s3-lab/report.txt to - An error occurred (404) when calling the HeadObject operation: Not Found

aws s3api list-object-versions \
  --bucket s3-lab \
  --prefix report.txt \
  --query '{versions: Versions[].VersionId, markers: DeleteMarkers[].[VersionId,IsLatest]}'
```

**Đọc lệnh**


| Phần                                      | Ý nghĩa                                                                                                                                                                                                                         |
| ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `aws s3 rm s3://...`                      | Xoá object, **không** chỉ định version: S3 chỉ thêm một delete marker                                                                                                                                                           |
| `aws s3 cp s3://... -`                    | Tải object về; đích `-` nghĩa là in nội dung ra màn hình thay vì lưu file. Lệnh gọi `HeadObject` trước để kiểm tra object. Ở đây **lỗi 404 là kết quả đúng**: bản mới nhất là delete marker nên S3 coi như object không tồn tại |
| `--query '{versions: ..., markers: ...}'` | Tạo một object JSON mới gồm 2 trường tự đặt tên, lấy từ 2 danh sách khác nhau                                                                                                                                                   |


Kết quả của bạn:

```text
{
    "versions": [
        "SEqyu6tQXV8H4GY2Cnli3G4SheoK1jc7",
        "XLwGq0ecrbFA7oIh3deBCjkdcOipS0p9"
    ],
    "markers": [
        [
            "Ma0TvVOybDnBGFSKCM9KBbbgU9y4DxnK",
            true
        ]
    ]
}
```

Khôi phục bằng cách xoá delete marker. Thay `<MARKER_ID>` bằng `VersionId` của marker ở trên:

```bash
aws s3api delete-object  \
  --bucket s3-lab \
  --key report.txt \
  --version-id <MARKER_ID>
aws s3 cp s3://s3-lab/report.txt -
```

Kết quả của bạn:

```text

```

**Quan sát**

1. Sau `aws s3 rm`, các version `v1`, `v2` còn không?
2. Sau khi xoá marker, nội dung đọc được là `v1` hay `v2`? Vì sao?
3. Muốn xoá **vĩnh viễn** `v1` thì chạy lệnh gì?

### Phần 5: Mã hoá bằng SSE-KMS

```bash
KEY_ID=$(aws kms create-key --description s3-lab --query KeyMetadata.KeyId --output text)
aws kms create-alias --alias-name alias/s3-lab --target-key-id "$KEY_ID"

aws s3api put-object \
  --bucket s3-lab \
  --key secret/kms.txt \
  --body files/hello.txt \
  --server-side-encryption aws:kms \
  --ssekms-key-id alias/s3-lab

aws s3api head-object \
  --bucket s3-lab \
  --key secret/kms.txt \
  --query '[ServerSideEncryption,SSEKMSKeyId]'
```

**Đọc lệnh**


| Phần                                         | Ý nghĩa                                                       |
| -------------------------------------------- | ------------------------------------------------------------- |
| `KEY_ID=$(aws kms create-key ...)`           | Tạo khoá KMS, lưu `KeyId` vào biến shell `KEY_ID`             |
| `kms create-alias --alias-name alias/s3-lab` | Đặt tên dễ nhớ cho khoá. Alias luôn bắt đầu bằng `alias/`     |
| `--server-side-encryption aws:kms`           | Yêu cầu S3 mã hoá object bằng KMS                             |
| `--ssekms-key-id alias/s3-lab`               | Dùng khoá nào. Bỏ trống thì S3 dùng khoá AWS managed `aws/s3` |


Kết quả của bạn:

```css
aws s3api put-object \
  --bucket s3-lab \
  --key secret/kms.txt \
  --body files/hello.txt \
  --server-side-encryption aws:kms \
  --ssekms-key-id alias/s3-lab

{
    "ETag": "\"b6ff9cb4d861c9d7b45949f4c78550e6\"",
    "ChecksumCRC64NVME": "QeHzcn2X3n4=",
    "ChecksumType": "FULL_OBJECT",
    "ServerSideEncryption": "aws:kms",
    "VersionId": "RFscpLD50FR3WLcmXwH9AQymtYMhMdc8",
    "SSEKMSKeyId": "arn:aws:kms:us-east-1:000000000000:key/d6c0df89-00fe-4fe0-8820-4c64e0137193"
}

aws s3api head-object \
  --bucket s3-lab \
  --key secret/kms.txt \
  --query '[ServerSideEncryption,SSEKMSKeyId]'
[
    "aws:kms",
    "arn:aws:kms:us-east-1:000000000000:key/d6c0df89-00fe-4fe0-8820-4c64e0137193"
]
```

**Quan sát**

1. So `ServerSideEncryption` với phần 2.
2. `SSEKMSKeyId` hiện alias hay ARN của khoá?
3. Theo THEORY mục 5, một role chỉ có `s3:GetObject` đọc được object này không?

**Thử thêm (tuỳ chọn): thấy ổ khoá thứ hai hoạt động.** Tạo user `s3-reader` chỉ có `s3:GetObject` (xem `files/get-object-only.json`), rồi đọc một object SSE-S3 và một object SSE-KMS:

```bash
aws iam create-user --user-name s3-reader

aws iam put-user-policy --user-name s3-reader --policy-name get-object-only \
  --policy-document file://files/get-object-only.json

KEYS=$(aws iam create-access-key --user-name s3-reader \
  --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)
AK=$(echo "$KEYS" | cut -f1); SK=$(echo "$KEYS" | cut -f2)

AWS_ACCESS_KEY_ID=$AK AWS_SECRET_ACCESS_KEY=$SK \
  aws s3api get-object --bucket s3-lab --key docs/note.txt /dev/stdout

AWS_ACCESS_KEY_ID=$AK AWS_SECRET_ACCESS_KEY=$SK \
  aws s3api get-object --bucket s3-lab --key secret/kms.txt /dev/stdout
```

**Đọc lệnh**


| Phần                                                      | Ý nghĩa                                                                                      |
| --------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| `iam create-access-key ... --output text`                 | Tạo key cho `s3-reader`, in ID và secret trên một dòng, cách nhau bằng tab                   |
| `AWS_ACCESS_KEY_ID=$AK AWS_SECRET_ACCESS_KEY=$SK aws ...` | Chạy lệnh bằng key của `s3-reader`. Key trong biến môi trường thắng file credentials (bài 1) |
| `docs/note.txt`                                           | Object mã hoá SSE-S3 từ phần 2                                                               |
| `secret/kms.txt`                                          | Object mã hoá SSE-KMS vừa tạo                                                                |


Kết quả của bạn:

```text

```

**Quan sát**

4. Object nào đọc được, object nào bị từ chối? Thông báo lỗi có nhắc tới `kms:Decrypt` không?
5. Nếu cả hai đều đọc được: emulator có thể chưa kiểm tra quyền KMS. Ghi lại, đây là chỗ cần đối chiếu với AWS thật.
6. Muốn `s3-reader` đọc được `secret/kms.txt`, cần thêm quyền gì, trên tài nguyên nào?

### Phần 6: Presigned URL

```bash
URL=$(aws s3 presign s3://s3-lab/uploads/2026/hello.txt --expires-in 60)
echo "$URL"
curl -s --cacert "$AWS_CA_BUNDLE" "$URL"
```

**Đọc lệnh**


| Phần                                      | Ý nghĩa                                                           |
| ----------------------------------------- | ----------------------------------------------------------------- |
| `aws s3 presign <s3-uri> --expires-in 60` | Ký sẵn một URL `GET` cho object, sống 60 giây. Không gọi mạng     |
| `curl -s "$URL"`                          | Tải bằng HTTP thường, **không có key AWS**: giống người nhận link |
| `--cacert "$AWS_CA_BUNDLE"`               | Tin cert tự ký của emulator. Với AWS thật không cần               |


Kết quả của bạn:

```text
hello from s3-lab
```

Thử phá URL:

```bash
curl -s --cacert "$AWS_CA_BUNDLE" "${URL/2026/2027}"
# SignatureDoesNotMatch - The request signature we calculated does not match the signature you provided. Check your key and signing method.

sleep 61; curl -s --cacert "$AWS_CA_BUNDLE" "$URL"
#AccessDenied - Request has expired
```

**Đọc lệnh**


| Phần                 | Ý nghĩa                                                                                               |
| -------------------- | ----------------------------------------------------------------------------------------------------- |
| `"${URL/2026/2027}"` | Cú pháp bash và zsh: thay `2026` bằng `2027` trong URL, tức đổi sang object khác mà giữ nguyên chữ ký |
| `sleep 61`           | Chờ 61 giây cho URL hết hạn                                                                           |

Cuối cùng, luồng upload kiểu trình duyệt bằng code:

```bash
node presign.mjs
```

**Đọc lệnh**


| Phần               | Ý nghĩa                                                                                              |
| ------------------ | ---------------------------------------------------------------------------------------------------- |
| `node presign.mjs` | Ký URL `PUT`, upload bằng `fetch` không có key, rồi ký URL `GET` và tải lại. Đọc code để thấy 3 bước |


Kết quả của bạn:

```text
PUT URL : https://127.0.0.1:9297/s3-lab/uploads/from-browser.txt?X-Amz-...
PUT     : 200
GET     : 200 "uploaded with a presigned URL"
```

**Quan sát**

1. Lỗi khi đổi key trong URL là gì? Khi URL hết hạn là gì?
2. Trong `presign.mjs`, bước nào gọi mạng tới S3: lúc ký URL hay lúc `fetch`?
3. Nếu bỏ header `Content-Type` trong `fetch` của bước PUT thì sao? Thử sửa và chạy lại.

### Phần 7: Lifecycle

Mở `files/lifecycle.json` và đọc 2 rule trước khi chạy.

```bash
aws s3api put-bucket-lifecycle-configuration \
  --bucket s3-lab \
  --lifecycle-configuration file://files/lifecycle.json
# {
#    "TransitionDefaultMinimumObjectSize": "all_storage_classes_128K"
# }


aws s3api get-bucket-lifecycle-configuration \
  --bucket s3-lab \
  --query 'Rules[].ID'

# [
#    "logs-tiering",
#    "housekeeping"
# ]
```

**Đọc lệnh**


| Phần                                   | Ý nghĩa                                                        |
| -------------------------------------- | -------------------------------------------------------------- |
| `put-bucket-lifecycle-configuration`   | Ghi **toàn bộ** cấu hình lifecycle của bucket, thay cho cái cũ |
| `--lifecycle-configuration file://...` | Nội dung JSON gồm danh sách `Rules`                            |




**Quan sát**

1. Rule `logs-tiering` làm gì với object trong `logs/` ở ngày 30, 90, 365?
2. Rule `housekeeping` dọn 2 thứ gì? Vì sao bucket có versioning (phần 4) cần rule này?
3. Bạn không thể chờ 30 ngày trong lab. Để kiểm chứng lifecycle trên AWS thật, bạn sẽ làm gì?

### Phần 8: Sự kiện S3 sang SQS

```bash
QUEUE_URL=$(aws sqs create-queue --queue-name s3-events --query QueueUrl --output text)

aws sqs set-queue-attributes --queue-url "$QUEUE_URL" --attributes file://files/queue-attributes.json

aws s3api put-bucket-notification-configuration \
  --bucket s3-lab \
  --notification-configuration file://files/notification.json
```

**Đọc lệnh**


| Phần                                               | Ý nghĩa                                                                                                                                                                                        |
| -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sqs create-queue --queue-name s3-events`          | Tạo queue nhận sự kiện                                                                                                                                                                         |
| `sqs set-queue-attributes --attributes file://...` | Gắn **queue policy** cho phép `s3.amazonaws.com` gửi message, chỉ khi đến từ bucket `s3-lab`. Mở file sẽ thấy policy bị viết thành một **chuỗi** JSON, vì thuộc tính `Policy` của SQS là chuỗi |
| `put-bucket-notification-configuration`            | Bảo bucket gửi sự kiện `ObjectCreated` của prefix `uploads/` sang queue                                                                                                                        |


Upload 2 file, một trong `uploads/`, một ngoài, rồi đọc queue:

```bash
aws s3 cp files/hello.txt s3://s3-lab/uploads/event.txt
aws s3 cp files/hello.txt s3://s3-lab/other/no-event.txt
aws sqs receive-message --queue-url "$QUEUE_URL" --max-number-of-messages 10 \
  --wait-time-seconds 5 --query 'Messages[].Body' --output text
```

**Đọc lệnh**


| Phần                          | Ý nghĩa                                               |
| ----------------------------- | ----------------------------------------------------- |
| `sqs receive-message`         | Lấy message từ queue (bài SQS sẽ học kỹ)              |
| `--max-number-of-messages 10` | Lấy tối đa 10 message một lần                         |
| `--wait-time-seconds 5`       | Chờ tối đa 5 giây nếu queue đang trống (long polling) |
| `--query 'Messages[].Body'`   | Chỉ in phần nội dung, là JSON sự kiện của S3          |


Kết quả của bạn:

```json
{
  "Service": "Amazon S3",
  "Event": "s3:TestEvent",
  "Time": "2026-12-10T04:09:57.025Z",
  "Bucket": "s3-lab",
  "RequestId": "001N2F2HQWLCLRDQ",
  "HostId": "HKZMLuv.../UMz4SCvOIe.../hpRGQ"
}
{
  "Records": [
    {
      "eventVersion": "2.1",
      "eventSource": "aws:s3",
      "awsRegion": "us-east-1",
      "eventTime": "2026-12-10T04:10:40.580Z",
      "eventName": "ObjectCreated:Put",
      "userIdentity": {
        "principalId": "f7b..."
      },
      "requestParameters": {
        "sourceIPAddress": "127.0.0.1"
      },
      "responseElements": {
        "x-amz-request-id": "001NDDNUGGSVS6JX",
        "x-amz-id-2": "3t5FAT.../qrS06o.../EN6CgDuT+9O9"
      },
      "s3": {
        "s3SchemaVersion": "1.0",
        "configurationId": "uploads-to-sqs",
        "bucket": {
          "name": "s3-lab",
          "ownerIdentity": {
            "principalId": "f7b..."
          },
          "arn": "arn:aws:s3:::s3-lab"
        },
        "object": {
          "key": "uploads/event.txt",
          "sequencer": "18EFC90E874E4FE3",
          "size": 18,
          "eTag": "b1ab832517cee866b75965e5e8f7c81c",
          "versionId": "L9ilaN3rCwHoA2tlSeH2olht5jEcxKQR"
        }
      }
    }
  ]
}
```

**Quan sát**

1. Có message nào là `s3:TestEvent` không? AWS gửi message này khi bạn cấu hình notification.
2. Trong JSON sự kiện, tìm `eventName`, `s3.bucket.name`, `s3.object.key`. Có sự kiện cho `other/no-event.txt` không? Vì sao?
3. Gỡ queue policy (`aws sqs set-queue-attributes --queue-url "$QUEUE_URL" --attributes Policy=""`) rồi chạy lại lệnh `put-bucket-notification-configuration`. Lỗi gì? Nếu không lỗi, ghi lại để đối chiếu với AWS thật.

## Clean up

```bash
sh cleanup.sh
```

## Câu hỏi kiểu đề thi

1. **(2.1.4)** App mobile cần cho người dùng upload ảnh tối đa 20 MB lên S3. Không muốn ảnh đi qua server, không muốn app chứa key AWS. Giải pháp?
2. **(2.2.1)** Công ty yêu cầu mọi object phải mã hoá bằng khoá công ty kiểm soát, và mọi lần dùng khoá phải có log. Chọn kiểu mã hoá nào? Người đọc cần quyền gì?
3. **(1.3.1)** Người dùng vô tình ghi đè file hợp đồng quan trọng. Lẽ ra nên bật gì từ trước? Bật xong, chi phí tăng ở đâu và xử lý thế nào?
4. **(1.3.1)** Lambda xử lý ảnh được kích hoạt khi có object mới trong bucket, và ghi ảnh thumbnail vào cùng bucket. Chi phí Lambda tăng vọt. Chuyện gì xảy ra, sửa thế nào?
5. **(2.1.4)** Presigned URL do Lambda tạo với `expiresIn` 7 ngày nhưng người dùng báo lỗi sau vài giờ. Mã lỗi khả năng cao là gì, nguyên nhân và cách sửa?

Trả lời vào đây rồi gửi để chấm:

```text
1. dùng pre-sign method
2. SSE-C
3.nên bật versioning trước, các files sẽ không xoá, không update, các action đó chỉ tạo thêm version mới -> nhiều data cần lưu trữ hơn -> tăng chi phí
4. lambda sử lý image và lưu vào cùng bucket s3 -> event -> lambda lại sử lý images đó -> loop
5. có thể private key đã sign presign-url hết hạn
```

## Tóm tắt

Điền sau khi làm xong, mỗi dòng một câu bằng lời của bạn:


| Chủ đề        | Điều mình rút ra |
| ------------- | ---------------- |
| Key và prefix |                  |
| Versioning    |                  |
| Mã hoá        |                  |
| Presigned URL |                  |
| Lifecycle     |                  |
| Sự kiện       |                  |
