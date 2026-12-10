# Bài 5: Amazon SQS, hàng đợi tin nhắn

Đọc trước lab [LAB.md](LAB.md). Đọc xong bạn sẽ trả lời được:

- Vì sao tách hệ thống bằng hàng đợi, khi nào nên dùng.
- Vòng đời một message: gửi, nhận, ẩn, xoá; vì sao message có thể bị xử lý **2 lần**.
- Standard khác FIFO thế nào; long polling, delay, dead-letter queue.
- Viết consumer an toàn: idempotent, xử lý lỗi, mở rộng theo tải.

---

## 1. Vấn đề: người dùng phải chờ mọi bước xử lý

Người dùng đặt hàng. Server phải: lưu đơn, trừ kho, gửi email, xuất hoá đơn PDF. Làm tất cả **trong một request**:

```mermaid
flowchart LR
    subgraph SYNC["Đồng bộ: gọi thẳng"]
        direction LR
        U1["Người dùng"] --> API1["API"] --> E1["Gửi email<br/>chậm 3 giây"]
        API1 --> P1["Tạo PDF<br/>lỗi thì sao?"]
    end
    subgraph ASYNC["Bất đồng bộ: qua hàng đợi"]
        direction LR
        U2["Người dùng"] --> API2["API<br/>lưu đơn, gửi message<br/>trả lời ngay"]
        API2 --> Q[["SQS queue"]]
        Q --> W1["Worker email"]
        Q --> W2["Worker PDF"]
    end
    SYNC ~~~ ASYNC
```

| | Gọi thẳng | Qua hàng đợi |
|---|---|---|
| Người dùng chờ | Tổng thời gian mọi bước | Chỉ phần lưu đơn |
| Dịch vụ email sập | Đặt hàng lỗi theo | Message nằm chờ trong queue, email gửi sau |
| Tải tăng đột biến | Mọi thứ quá tải cùng lúc | Queue **giữ đệm**, worker xử lý theo sức của mình |
| Mở rộng | Phải mở rộng cả khối | Thêm worker là xong |

Đây là ý **decoupling** (tách rời): bên gửi không cần biết bên nhận là ai, có đang chạy không, nhanh hay chậm.

---

## 2. Các thành phần

```mermaid
flowchart LR
    P["Producer<br/>gửi message"] -->|SendMessage| Q[["Queue"]]
    Q -->|ReceiveMessage| C["Consumer<br/>xử lý"]
    C -->|DeleteMessage| Q
```

| Khái niệm | Ghi nhớ |
|---|---|
| **Message** | Body là văn bản (JSON, XML, text), tối đa **1 MiB** (tăng từ 256 KiB vào 8/2025). Tối đa 10 **message attribute** (metadata) |
| **Lưu giữ** | Mặc định **4 ngày**, chỉnh từ 1 phút đến **14 ngày**. Quá hạn thì message bị xoá dù chưa ai xử lý |
| **Queue URL** | Dùng để gọi API: `https://sqs.us-east-1.amazonaws.com/111111111111/jobs` |
| **Queue ARN** | Dùng trong policy: `arn:aws:sqs:us-east-1:111111111111:jobs` |

SQS là **pull**: consumer phải tự hỏi queue. Queue không tự đẩy message đi (khác SNS ở bài sau).

Payload lớn hơn 1 MiB: lưu vào S3, gửi qua SQS chỉ **đường dẫn tới object** (mẫu "claim check").

---

## 3. Vòng đời một message

Đây là phần quan trọng nhất của bài.

```mermaid
flowchart LR
    S["Gửi"] --> V["VISIBLE<br/>chờ trong queue"]
    V -->|"Consumer nhận"| I["IN FLIGHT<br/>bị ẩn trong<br/>visibility timeout"]
    I -->|"Xử lý xong, DeleteMessage"| D["Đã xoá"]
    I -->|"Hết timeout mà chưa xoá<br/>(lỗi, chết, chậm)"| V
    V -->|"Quá thời gian lưu giữ"| X["Bị xoá"]
```

Nhận message **không** xoá nó. SQS chỉ **ẩn** message trong một khoảng thời gian gọi là **visibility timeout** (mặc định 30 giây, tối đa 12 giờ). Consumer phải **chủ động xoá** sau khi xử lý xong, bằng **receipt handle** nhận được lúc receive.

Vì sao thiết kế như vậy? Để không mất việc khi consumer chết giữa chừng:

```mermaid
sequenceDiagram
    participant Q as SQS
    participant A as Worker A
    participant B as Worker B
    A->>Q: ReceiveMessage
    Q-->>A: Message M (ẩn 30 giây)
    Note over A: Đang xử lý thì bị crash
    Note over Q: 30 giây trôi qua, chưa ai xoá M,<br/>M hiện lại (ApproximateReceiveCount = 2)
    B->>Q: ReceiveMessage
    Q-->>B: Message M
    B->>B: Xử lý xong
    B->>Q: DeleteMessage(receipt handle của B)
```

Mặt trái: nếu worker xử lý **lâu hơn** visibility timeout, message hiện lại và **một worker khác xử lý trùng**.

| Tình huống | Cách xử lý |
|---|---|
| Việc thường mất 2 phút | Đặt visibility timeout lớn hơn thời gian xử lý tối đa, ví dụ 5 phút |
| Thời gian xử lý thất thường | Trong lúc xử lý, gọi `ChangeMessageVisibility` để gia hạn |
| Xử lý lỗi, muốn thử lại ngay | `ChangeMessageVisibility` về 0 để message hiện lại liền |

---

## 4. Standard và FIFO

```mermaid
flowchart TB
    subgraph STD["Standard queue"]
        direction LR
        A1["1"] --> A2["2"] --> A3["3"] --> AO["Nhận: 2, 1, 3, 3<br/>có thể lệch thứ tự,<br/>có thể trùng"]
    end
    subgraph FIFO["FIFO queue (tên kết thúc .fifo)"]
        direction LR
        B1["1"] --> B2["2"] --> B3["3"] --> BO["Nhận: 1, 2, 3<br/>đúng thứ tự trong group,<br/>không trùng"]
    end
    STD ~~~ FIFO
```

| | Standard | FIFO |
|---|---|---|
| Giao nhận | **Ít nhất một lần** (at-least-once): đôi khi nhận trùng | **Đúng một lần** (exactly-once processing) trong cửa sổ khử trùng 5 phút |
| Thứ tự | Cố gắng giữ, không đảm bảo | Đảm bảo trong cùng **message group** |
| Thông lượng | Gần như không giới hạn | 300 lời gọi API mỗi giây (3.000 message nếu gửi theo lô 10). Bật **high throughput mode** để cao hơn nhiều |
| Tên | Tuỳ ý | Bắt buộc kết thúc bằng `.fifo` |
| Dùng khi | Phần lớn trường hợp: gửi email, resize ảnh | Thứ tự quan trọng: các bước của một đơn hàng, giao dịch tài khoản |

### Message group và khử trùng trong FIFO

```mermaid
flowchart LR
    subgraph Q["orders.fifo"]
        direction TB
        GA["Group order-1:<br/>created, paid, shipped"]
        GB["Group order-2:<br/>created, cancelled"]
    end
    GA --> W1["Worker 1<br/>xử lý lần lượt order-1"]
    GB --> W2["Worker 2<br/>xử lý song song order-2"]
```

| Khái niệm | Ghi nhớ |
|---|---|
| **MessageGroupId** | Bắt buộc với FIFO. Thứ tự chỉ đảm bảo **trong một group**. Group khác nhau xử lý **song song**. Message đầu của group đang in flight thì các message sau của group đó bị giữ lại |
| **MessageDeduplicationId** | Gửi 2 message cùng ID trong vòng **5 phút**: lần 2 được chấp nhận nhưng **không giao lại** |
| **ContentBasedDeduplication** | Bật thì SQS tự lấy SHA-256 của body làm dedup ID |

Chọn group ID như chọn partition key ở DynamoDB: dùng `orderId`, `userId` để vừa giữ thứ tự từng thực thể vừa xử lý song song được. Dùng **một** group ID cho mọi message thì FIFO chỉ chạy được một worker.

Standard queue cũng có thể gửi kèm `MessageGroupId` để bật **fair queues**: một "khách hàng ồn ào" không làm chậm message của các khách khác.

---

## 5. Long polling

```mermaid
sequenceDiagram
    participant C as Consumer
    participant Q as SQS (queue đang trống)
    Note over C,Q: Short polling (WaitTimeSeconds = 0)
    C->>Q: Receive
    Q-->>C: Rỗng (ngay lập tức)
    C->>Q: Receive
    Q-->>C: Rỗng
    Note over C: Tốn request, tốn tiền
    Note over C,Q: Long polling (WaitTimeSeconds = 20)
    C->>Q: Receive, chờ tối đa 20 giây
    Note over Q: Giữ kết nối đến khi có message
    Q-->>C: Message (ngay khi có)
```

| | Short polling | Long polling |
|---|---|---|
| Cài đặt | `WaitTimeSeconds = 0` (mặc định) | `WaitTimeSeconds` từ 1 đến **20** giây, trên request hoặc thuộc tính queue `ReceiveMessageWaitTimeSeconds` |
| Queue trống | Trả rỗng ngay | Chờ đến khi có message hoặc hết thời gian |
| Chi phí | Nhiều request rỗng | Ít request hơn hẳn |

Gần như luôn dùng **long polling 20 giây**. Mỗi lần nhận tối đa **10 message** (`MaxNumberOfMessages`).

---

## 6. Hoãn giao: delay queue và message timer

| | Phạm vi | Tối đa |
|---|---|---|
| **Delay queue** (`DelaySeconds` của queue) | Mọi message gửi vào | 15 phút |
| **Message timer** (`DelaySeconds` khi gửi) | Một message, chỉ standard queue | 15 phút |

Message bị hoãn thì **không nhìn thấy** cho đến khi hết thời gian. Dùng khi muốn "xử lý sau một lúc", ví dụ gửi email nhắc sau 10 phút. Cần hoãn lâu hơn 15 phút thì dùng EventBridge Scheduler hoặc Step Functions.

Phân biệt: **delay** ẩn message **trước** lần nhận đầu tiên, **visibility timeout** ẩn message **sau** khi được nhận.

---

## 7. Dead-letter queue (DLQ)

Có những message **không bao giờ** xử lý được: JSON hỏng, dữ liệu sai. Không có DLQ, chúng quay vòng mãi, tốn tiền và chặn worker (với FIFO là chặn cả group).

```mermaid
flowchart LR
    Q[["jobs<br/>maxReceiveCount = 3"]] -->|"Nhận lần 1, 2, 3<br/>đều không xoá được"| C["Consumer<br/>lỗi"]
    C -.-> Q
    Q -->|"Lần nhận thứ 4:<br/>SQS chuyển sang DLQ"| DLQ[["jobs-dlq"]]
    DLQ --> OPS["Báo động, người xem,<br/>sửa lỗi, redrive về queue gốc"]
```

| Ghi nhớ | Chi tiết |
|---|---|
| Cấu hình | **Redrive policy** trên queue nguồn: ARN của DLQ + `maxReceiveCount` |
| Loại | DLQ của FIFO phải là FIFO, của standard phải là standard |
| Lưu giữ | Đặt thời gian lưu giữ của DLQ **dài hơn** queue nguồn. Tuổi message tính từ lúc gửi vào queue **gốc** |
| Theo dõi | CloudWatch alarm trên `ApproximateNumberOfMessagesVisible` của DLQ lớn hơn 0 |
| Xử lý xong | **Redrive**: chuyển message từ DLQ về queue gốc (Console hoặc `StartMessageMoveTask`) |
| `maxReceiveCount` | Đừng đặt 1: một lỗi mạng thoáng qua cũng đẩy message vào DLQ. Thường 3 đến 5 |

---

## 8. Idempotency: chịu được message trùng

Message có thể được xử lý **hơn một lần** (standard queue, hết visibility timeout, consumer chết sau khi xử lý nhưng trước khi xoá). Consumer phải **idempotent**: chạy 2 lần cho kết quả như chạy 1 lần.

```mermaid
sequenceDiagram
    participant W as Worker
    participant DB as DynamoDB
    participant Q as SQS
    W->>DB: PutItem processed#msg-123<br/>IF attribute_not_exists
    alt Lần đầu
        DB-->>W: OK
        W->>W: Gửi email
        W->>Q: DeleteMessage
    else Đã xử lý rồi (message trùng)
        DB-->>W: ConditionalCheckFailedException
        W->>Q: DeleteMessage, bỏ qua
    end
```

| Cách | Ví dụ |
|---|---|
| Ghi nhớ ID đã xử lý | Ghi có điều kiện vào DynamoDB (bài 4) với khoá là ID nghiệp vụ, kèm TTL để tự dọn |
| Thao tác vốn idempotent | `SET status = 'PAID'` thay vì `ADD balance :amount` |
| Gửi kèm idempotency key cho bên thứ ba | API thanh toán thường nhận `Idempotency-Key` |

Dùng **ID nghiệp vụ** (`orderId`) thay vì `MessageId` khi có thể: producer gửi lại cùng một việc thì `MessageId` khác nhau.

---

## 9. SQS với Lambda

```mermaid
flowchart LR
    Q[["SQS queue"]] -->|"Lambda tự long poll<br/>(event source mapping)"| L["Lambda<br/>nhận lô tới 10 message<br/>(hoặc hơn với batching window)"]
    L -->|"Thành công: Lambda tự xoá"| Q
    L -->|"Lỗi: cả lô hiện lại,<br/>trừ khi trả về batchItemFailures"| Q
```

| Ghi nhớ | Chi tiết |
|---|---|
| Ai poll | Lambda tự poll, bạn không viết vòng lặp receive |
| Visibility timeout | Đặt ít nhất **6 lần** timeout của function |
| Lỗi một phần | Bật `ReportBatchItemFailures` và trả về ID các message lỗi, để không xử lý lại cả lô |
| Mở rộng | Lambda tăng số instance theo độ dài queue. Giới hạn bằng **maximum concurrency** của event source mapping |

Bài Lambda sẽ đi sâu phần này.

---

## 10. Bảo mật

| Lớp | Ghi nhớ |
|---|---|
| IAM | `sqs:SendMessage` cho producer, `sqs:ReceiveMessage` + `sqs:DeleteMessage` + `sqs:GetQueueAttributes` cho consumer |
| **Queue policy** | Resource-based policy. Bắt buộc khi S3, SNS, EventBridge gửi vào queue, hoặc khi account khác dùng queue. Kèm điều kiện `aws:SourceArn` (bạn đã làm ở bài S3) |
| Mã hoá khi lưu | **SSE-SQS** bật mặc định cho queue mới. Chọn SSE-KMS khi cần kiểm soát khoá. Producer khi đó cần thêm `kms:GenerateDataKey`, consumer cần `kms:Decrypt` |
| Mạng | VPC endpoint (interface) để gọi SQS từ subnet private |

---

## 11. Mở rộng consumer theo tải

```mermaid
flowchart LR
    Q[["Queue<br/>ApproximateNumberOfMessagesVisible"]] --> CW["CloudWatch metric"]
    CW --> AS["Auto Scaling<br/>số message tồn đọng / mỗi worker"]
    AS --> W1["Worker"]
    AS --> W2["Worker"]
    AS --> W3["Worker ..."]
```

Metric hay dùng:

| Metric | Ý nghĩa |
|---|---|
| `ApproximateNumberOfMessagesVisible` | Số message đang chờ (backlog) |
| `ApproximateNumberOfMessagesNotVisible` | Số message đang in flight |
| `ApproximateAgeOfOldestMessage` | Message cũ nhất đã chờ bao lâu: dấu hiệu worker không theo kịp |

---

## 12. Best practice

| Nên | Vì sao |
|---|---|
| Luôn dùng **long polling** (20 giây) | Ít request rỗng, rẻ hơn, nhận nhanh hơn |
| Visibility timeout **lớn hơn** thời gian xử lý tối đa (Lambda: 6 lần timeout) | Tránh xử lý trùng do message hiện lại giữa chừng |
| Consumer **idempotent** | Trùng lặp là chuyện bình thường của SQS |
| Mọi queue chính đều có **DLQ** + alarm | Không để message độc quay vòng mãi, biết ngay khi có lỗi |
| Xoá message **sau** khi xử lý xong, không phải trước | Xoá trước mà xử lý lỗi là mất việc |
| Gửi, nhận, xoá theo **lô 10** khi có thể | Giảm số request, giảm chi phí |
| Chỉ chọn FIFO khi thật sự cần thứ tự hoặc chống trùng | Standard rẻ hơn, nhanh hơn |
| Chọn `MessageGroupId` phân tán theo thực thể | Giữ thứ tự từng thực thể mà vẫn xử lý song song |
| Payload lớn: lưu S3, gửi đường dẫn | Message nhỏ gọn, không đụng giới hạn 1 MiB |

---

## 13. Bẫy hay gặp và góc thi DVA-C03

- **Message bị xử lý 2 lần**: visibility timeout ngắn hơn thời gian xử lý, hoặc standard queue giao trùng. Tăng timeout và làm consumer idempotent.
- **Nhiều request rỗng, chi phí cao**: bật long polling (`WaitTimeSeconds` 20).
- **Cần đúng thứ tự và không trùng**: FIFO, `MessageGroupId`, dedup ID hoặc content-based deduplication.
- **FIFO xử lý chậm, chỉ một worker bận**: mọi message dùng chung một `MessageGroupId`.
- **Message lỗi lặp vô hạn**: thêm DLQ với `maxReceiveCount`.
- **Hoãn xử lý vài phút**: delay queue hoặc `DelaySeconds`. Hơn 15 phút: không dùng SQS delay.
- **S3 hoặc SNS không gửi được vào queue**: thiếu queue policy cho principal dịch vụ.
- **Payload 5 MB**: lưu S3, gửi pointer qua SQS.

---

## 14. Tự kiểm tra

1. Worker nhận message rồi mất 45 giây để xử lý. Visibility timeout là 30 giây. Chuyện gì xảy ra?
2. Bạn nhận message nhưng quên gọi `DeleteMessage`. Message sẽ ra sao?
3. Hệ thống ngân hàng cần xử lý giao dịch của mỗi tài khoản đúng thứ tự, nhưng các tài khoản khác nhau xử lý song song. Thiết kế queue thế nào?
4. Queue trống phần lớn thời gian, consumer gọi `ReceiveMessage` liên tục. Hoá đơn SQS cao bất thường. Sửa gì?
5. Một message có JSON hỏng làm consumer crash mỗi lần nhận. Không có DLQ. Hậu quả, cách sửa?
6. Consumer gửi email xác nhận đơn hàng. Khách thỉnh thoảng nhận 2 email giống nhau. Vì sao, sửa thế nào?

<details><summary>Đáp án</summary>

1. Sau 30 giây message hiện lại, worker khác nhận và **xử lý trùng**. Tăng visibility timeout lên trên 45 giây (có dư), hoặc gia hạn bằng `ChangeMessageVisibility` trong lúc xử lý.
2. Hết visibility timeout thì message **hiện lại** và được giao tiếp. Lặp đến khi bị xoá, chuyển sang DLQ, hoặc hết thời gian lưu giữ.
3. **FIFO queue**, `MessageGroupId` = mã tài khoản. Thứ tự đảm bảo trong từng tài khoản, các tài khoản khác nhau xử lý song song.
4. Bật **long polling**: `WaitTimeSeconds` = 20.
5. Message quay vòng mãi đến khi hết thời gian lưu giữ, tốn tiền, chiếm worker (FIFO thì chặn cả group). Thêm **DLQ** với `maxReceiveCount` khoảng 3 đến 5, kèm alarm.
6. Standard queue giao **ít nhất một lần**, hoặc visibility timeout quá ngắn. Làm consumer **idempotent**: ghi có điều kiện "đã gửi email cho đơn X" vào DynamoDB trước khi gửi.
</details>
