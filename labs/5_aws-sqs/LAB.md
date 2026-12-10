# Lab 5: Amazon SQS

## Goal

Thực hành những gì đã đọc trong [THEORY.md](THEORY.md): vòng đời message và visibility timeout, long polling, delay, dead-letter queue, FIFO với message group và khử trùng, gửi theo lô, viết producer và consumer bằng SDK.

Skill DVA-C03: **1.1.1** (kiến trúc tách rời, bất đồng bộ), **1.1.3** (ứng dụng chịu lỗi: retry, DLQ, idempotency), **4.3.3** (tối ưu xử lý message).

**Cách làm:** bạn tự chạy từng lệnh, điền output vào ô `Kết quả của bạn` và trả lời **Quan sát**. Kết quả khác lý thuyết (hoặc emulator báo `501`) thì ghi lại nguyên văn.

## Prerequisites

Làm xong `4_aws-dynamodb`. Chạy từ thư mục `labs/5_aws-sqs`:

```bash
../../emulators/aws/emulator.sh start
source ../../emulators/aws/env.sh
pnpm install
aws sts get-caller-identity --query Account --output text    # phải là 000000000000
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `pnpm install` | Cài `@aws-sdk/client-sqs` cho `producer.mjs` và `consumer.mjs` |

| File | Dùng ở |
| --- | --- |
| `files/redrive.json` | Phần 5: gắn DLQ |
| `files/batch.json` | Phần 7: gửi theo lô |
| `producer.mjs`, `consumer.mjs` | Phần 8 |
| `cleanup.sh` | Clean up |

Các biến shell (`JOBS`, `DLQ`, `FIFO`...) chỉ sống trong cửa sổ terminal hiện tại. Mở terminal mới thì chạy lại lệnh `get-queue-url` tương ứng.

## Run

### Phần 1: Gửi, nhận, ẩn, xoá

```bash
JOBS=$(aws sqs create-queue --queue-name jobs --attributes VisibilityTimeout=10 \
  --query QueueUrl --output text)
echo "$JOBS"
aws sqs get-queue-attributes --queue-url "$JOBS" --attribute-names All
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sqs create-queue --queue-name jobs` | Tạo standard queue. Trả về `QueueUrl` |
| `--attributes VisibilityTimeout=10` | Ẩn message 10 giây sau khi được nhận (mặc định 30), để bài chạy nhanh |
| `JOBS=$(...)` | Lưu URL vào biến để dùng tiếp |
| `get-queue-attributes --attribute-names All` | Xem toàn bộ cấu hình và số liệu của queue |

Kết quả của bạn:

```text

```

**Quan sát**: tìm `MessageRetentionPeriod`, `MaximumMessageSize`, `ReceiveMessageWaitTimeSeconds`, `SqsManagedSseEnabled`. Đổi giây sang ngày, byte sang KiB, rồi đối chiếu THEORY mục 2, 5, 10.

Gửi một message rồi nhận:

```bash
aws sqs send-message --queue-url "$JOBS" --message-body '{"job": "email", "to": "a@example.com"}'
aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 \
  --message-system-attribute-names ApproximateReceiveCount
aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `send-message --message-body '...'` | Gửi một message. Trả về `MessageId` và `MD5OfMessageBody` |
| `receive-message --wait-time-seconds 2` | Nhận message, chờ tối đa 2 giây nếu queue trống |
| `--message-system-attribute-names ApproximateReceiveCount` | Kèm số lần message này đã được nhận |

Kết quả của bạn:

```text

```

Chờ hết visibility timeout, nhận lại, rồi xoá:

```bash
sleep 11
OUT=$(aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 \
  --message-system-attribute-names ApproximateReceiveCount \
  --query 'Messages[0].[Attributes.ApproximateReceiveCount,ReceiptHandle]' --output text)
echo "$OUT"
RH=$(echo "$OUT" | cut -f2)
aws sqs delete-message --queue-url "$JOBS" --receipt-handle "$RH"
aws sqs get-queue-attributes --queue-url "$JOBS" \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sleep 11` | Chờ quá visibility timeout 10 giây |
| `--query '...[...,ReceiptHandle]' --output text` | In 2 giá trị trên một dòng, cách nhau bằng tab |
| `cut -f2` | Lấy cột thứ 2 (receipt handle) |
| `delete-message --receipt-handle` | Xoá message. Dùng **receipt handle** của lần nhận gần nhất, không phải `MessageId` |
| `ApproximateNumberOfMessages`, `...NotVisible` | Số message đang chờ, số đang in flight |

Kết quả của bạn:

```text

```

**Quan sát**

1. Lần `receive-message` thứ 2 (ngay sau lần 1) trả gì? Vì sao?
2. Sau `sleep 11`, `ApproximateReceiveCount` là mấy? Receipt handle có giống lần đầu không?
3. Nếu dùng receipt handle **cũ** của lần nhận đầu để xoá thì sao? (Thử nếu muốn, rồi ghi lại.)

### Phần 2: Gia hạn và trả lại message

```bash
aws sqs send-message --queue-url "$JOBS" --message-body 'retry me'
RH=$(aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 \
  --query 'Messages[0].ReceiptHandle' --output text)
aws sqs change-message-visibility --queue-url "$JOBS" --receipt-handle "$RH" --visibility-timeout 0
aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 --query 'Messages[0].Body'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `change-message-visibility --visibility-timeout 0` | Đổi thời gian ẩn của **một** message đang in flight. `0` là trả lại queue ngay; số lớn hơn là gia hạn thêm |

Kết quả của bạn:

```text

```

Dọn queue trước khi sang phần sau:

```bash
aws sqs purge-queue --queue-url "$JOBS"
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `purge-queue` | Xoá **mọi** message trong queue. Trên AWS thật mỗi queue chỉ purge được 1 lần mỗi 60 giây |

**Quan sát**

1. Message có hiện lại ngay sau khi đặt timeout về 0 không?
2. Worker xử lý một job thường mất 1 phút nhưng đôi khi 20 phút. Bạn dùng lệnh nào, lúc nào?

### Phần 3: Short polling và long polling

```bash
time aws sqs receive-message --queue-url "$JOBS"
time aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 5

(sleep 2; aws sqs send-message --queue-url "$JOBS" --message-body 'late job' >/dev/null) &
time aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 10 --query 'Messages[0].Body'
aws sqs purge-queue --queue-url "$JOBS"
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `time <lệnh>` | Đo thời gian chạy của lệnh (dòng `real`) |
| `( ... ) &` | Chạy khối lệnh **ở nền**: 2 giây sau mới gửi message, trong khi lệnh kế tiếp đang chờ |

Kết quả của bạn:

```text

```

**Quan sát**

1. Queue trống: short polling mất bao lâu, long polling 5 giây mất bao lâu?
2. Lệnh cuối chờ đủ 10 giây hay trả về sớm? Vì sao long polling vừa rẻ vừa nhanh?

### Phần 4: Delay

```bash
aws sqs send-message --queue-url "$JOBS" --message-body 'later' --delay-seconds 5
aws sqs receive-message --queue-url "$JOBS" --query 'Messages[0].Body'
sleep 6
aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 --query 'Messages[0].Body'
aws sqs purge-queue --queue-url "$JOBS"
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--delay-seconds 5` | Message timer: message chỉ hiện sau 5 giây (tối đa 900 giây = 15 phút) |

Kết quả của bạn:

```text

```

**Quan sát**: delay khác visibility timeout ở điểm nào?

### Phần 5: Dead-letter queue

Mở `files/redrive.json`: `RedrivePolicy` viết dưới dạng **chuỗi** JSON, trỏ tới `jobs-dlq` với `maxReceiveCount` 3.

```bash
DLQ=$(aws sqs create-queue --queue-name jobs-dlq --attributes MessageRetentionPeriod=1209600 \
  --query QueueUrl --output text)
aws sqs set-queue-attributes --queue-url "$JOBS" --attributes file://files/redrive.json
aws sqs get-queue-attributes --queue-url "$JOBS" --attribute-names RedrivePolicy

aws sqs send-message --queue-url "$JOBS" --message-body 'poison'
for i in 1 2 3 4; do
  echo "receive #$i:"
  aws sqs receive-message --queue-url "$JOBS" --wait-time-seconds 2 --visibility-timeout 1 \
    --message-system-attribute-names ApproximateReceiveCount \
    --query 'Messages[0].[Body,Attributes.ApproximateReceiveCount]' --output text
  sleep 2
done
aws sqs receive-message --queue-url "$DLQ" --wait-time-seconds 2 \
  --message-system-attribute-names ApproximateReceiveCount \
  --query 'Messages[0].[Body,Attributes.ApproximateReceiveCount]' --output text
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--attributes MessageRetentionPeriod=1209600` | DLQ giữ message 14 ngày (tối đa), dài hơn queue gốc |
| `set-queue-attributes --attributes file://files/redrive.json` | Gắn redrive policy vào queue `jobs` |
| `for i in 1 2 3 4; do ... done` | Nhận 4 lần liên tiếp mà **không xoá**, giả lập consumer lỗi |
| `receive-message --visibility-timeout 1` | Ghi đè visibility timeout cho lần nhận này: ẩn chỉ 1 giây để bài chạy nhanh |

Kết quả của bạn:

```text

```

Đưa message về queue gốc (redrive):

```bash
DLQ_ARN=$(aws sqs get-queue-attributes --queue-url "$DLQ" --attribute-names QueueArn \
  --query Attributes.QueueArn --output text)
sleep 30   # chờ message trong DLQ hết bị ẩn sau lần receive ở trên
aws sqs start-message-move-task --source-arn "$DLQ_ARN"
sleep 3
aws sqs get-queue-attributes --queue-url "$JOBS" --attribute-names ApproximateNumberOfMessages
aws sqs purge-queue --queue-url "$JOBS"
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `start-message-move-task --source-arn` | Chuyển message từ DLQ về queue nguồn ban đầu (không ghi đích thì về nơi chúng đến từ đó) |

Kết quả của bạn:

```text

```

**Quan sát**

1. Lần nhận thứ mấy thì `jobs` không còn trả `poison`? Khớp `maxReceiveCount` 3 không?
2. Trong DLQ, `ApproximateReceiveCount` của message là bao nhiêu?
3. Trên AWS thật, bạn đặt alarm gì để biết có message rơi vào DLQ?

### Phần 6: FIFO, message group và khử trùng

```bash
FIFO=$(aws sqs create-queue --queue-name orders.fifo \
  --attributes FifoQueue=true,VisibilityTimeout=5 --query QueueUrl --output text)

send() {
  aws sqs send-message --queue-url "$FIFO" --message-group-id "$1" \
    --message-deduplication-id "$2" --message-body "$1 $3" --query MessageId --output text
}
send order-1 o1-created created
send order-1 o1-paid    paid
send order-1 o1-paid    paid
send order-2 o2-created created
send order-1 o1-shipped shipped
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--queue-name orders.fifo` | Tên FIFO **bắt buộc** kết thúc bằng `.fifo` |
| `--attributes FifoQueue=true,VisibilityTimeout=5` | Tạo FIFO queue (chỉ đặt được lúc tạo), ẩn message 5 giây |
| `send() { ... }` | Định nghĩa một hàm shell ngắn. `$1`, `$2`, `$3` là tham số thứ 1, 2, 3 khi gọi hàm |
| `--message-group-id` | Group: thứ tự đảm bảo trong cùng group |
| `--message-deduplication-id` | ID khử trùng: trùng trong 5 phút thì không giao lại |

Kết quả của bạn:

```text

```

Nhận theo 3 bước:

```bash
echo "A:"; aws sqs receive-message --queue-url "$FIFO" --max-number-of-messages 1 \
  --wait-time-seconds 2 --query 'Messages[].Body' --output text
echo "B:"; aws sqs receive-message --queue-url "$FIFO" --max-number-of-messages 10 \
  --wait-time-seconds 2 --query 'Messages[].Body' --output text
sleep 6
echo "C:"; aws sqs receive-message --queue-url "$FIFO" --max-number-of-messages 10 \
  --wait-time-seconds 2 --query 'Messages[].Body' --output text
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--max-number-of-messages 1` | Nhận tối đa 1 message (tối đa cho phép là 10) |

Kết quả của bạn:

```text

```

**Quan sát**

1. `send` lần 3 (dedup ID `o1-paid` lặp lại) trả `MessageId` gì so với lần 2? Ở bước C có mấy message `paid`?
2. Bước A nhận message nào? Bước B nhận được những gì, vì sao **không** có message nào của `order-1`?
3. Bước C nhận các message của `order-1` theo thứ tự nào?
4. Nếu mọi message đều dùng group `all`, chuyện gì xảy ra khi có 10 worker?

### Phần 7: Gửi theo lô

```bash
aws sqs send-message-batch --queue-url "$JOBS" --entries file://files/batch.json
aws sqs receive-message --queue-url "$JOBS" --max-number-of-messages 10 --wait-time-seconds 2 \
  --message-attribute-names All --query 'Messages[].[Body,MessageAttributes.priority.StringValue]'
aws sqs purge-queue --queue-url "$JOBS"
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `send-message-batch --entries file://...` | Gửi tối đa 10 message một lần. Mỗi mục có `Id` riêng để đối chiếu kết quả |
| `--message-attribute-names All` | Kèm message attribute tự đặt (ở đây là `priority`) |

Kết quả của bạn:

```text

```

**Quan sát**

1. Kết quả chia thành `Successful` và `Failed`. Nếu một mục nằm trong `Failed`, code của bạn phải làm gì?
2. Lần nhận có đủ 3 message không? Message `b.jpg` (có `DelaySeconds` 5) thì sao?

### Phần 8: Producer và consumer bằng code

Đọc `producer.mjs` và `consumer.mjs` trước. Queue `jobs` vẫn có DLQ từ phần 5, visibility timeout 10 giây.

```bash
node producer.mjs
node consumer.mjs
aws sqs get-queue-attributes --queue-url "$DLQ" --attribute-names ApproximateNumberOfMessages
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `node producer.mjs` | Gửi 5 job theo một lô: có một message hỏng (`this is not json`) và một job trùng `orderId` |
| `node consumer.mjs` | Long poll trong 45 giây: xử lý, xoá khi thành công, **không xoá** khi lỗi, bỏ qua job trùng |

Kết quả của bạn:

```text

```

**Quan sát**

1. Message hỏng được nhận mấy lần, cách nhau khoảng bao lâu? Cuối cùng nó ở đâu?
2. Job trùng `A001` bị phát hiện thế nào? Vì sao trong code thật không nên giữ danh sách đã xử lý trong bộ nhớ như `consumer.mjs`?
3. Consumer xoá message **sau** khi xử lý. Nếu xoá **trước** khi xử lý thì rủi ro gì?

## Clean up

```bash
sh cleanup.sh
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sh cleanup.sh` | Xoá 3 queue `jobs`, `jobs-dlq`, `orders.fifo`. Chạy lại nhiều lần không lỗi |

## Câu hỏi kiểu đề thi

1. **(1.1.1)** Trang upload video phải trả lời người dùng ngay, còn việc chuyển định dạng mất 10 phút và tải đổ dồn vào buổi tối. Thiết kế thế nào?
2. **(1.1.3)** Consumer thỉnh thoảng xử lý một message 2 lần. Visibility timeout 30 giây, thời gian xử lý trung bình 20 giây, cao nhất 50 giây. Nêu 2 thay đổi.
3. **(1.1.3)** Một số message chứa dữ liệu sai làm worker lỗi mãi, chiếm tài nguyên. Cấu hình gì để cách ly và vẫn giữ lại chúng để điều tra?
4. **(4.3.3)** Hoá đơn SQS cao dù lưu lượng thấp; log cho thấy hàng triệu `ReceiveMessage` trả rỗng. Sửa thế nào?
5. **(1.1.1)** Hệ thống xử lý lệnh chứng khoán: lệnh của cùng một tài khoản phải đúng thứ tự và không được trùng, tổng tải vài nghìn lệnh mỗi giây. Chọn queue và cấu hình nào?

Trả lời vào đây rồi gửi để chấm:

```text
1.
2.
3.
4.
5.
```

## Tóm tắt

Điền sau khi làm xong, mỗi dòng một câu bằng lời của bạn:

| Chủ đề | Điều mình rút ra |
| --- | --- |
| Visibility timeout | |
| Long polling | |
| DLQ | |
| Standard và FIFO | |
| Idempotency | |
