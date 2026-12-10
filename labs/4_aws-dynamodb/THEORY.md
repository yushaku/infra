# Bài 4: Amazon DynamoDB

Đọc trước lab [LAB.md](LAB.md). Đọc xong bạn sẽ trả lời được:

- DynamoDB khác database quan hệ (Postgres, MySQL) ở đâu, khi nào nên chọn.
- Chọn partition key, sort key, index thế nào.
- `Query` khác `Scan` ra sao, vì sao thiết kế sai thì vừa chậm vừa tốn tiền.
- Tính RCU, WCU; dùng ghi có điều kiện, transaction, TTL, Streams.

---

## 1. Vấn đề: database chậm dần khi dữ liệu và tải tăng

Postgres rất mạnh khi dữ liệu vừa một máy chủ và câu truy vấn đa dạng. Khi app có hàng triệu người dùng, bạn phải lo nâng cấp máy, chia shard, pool kết nối, fix bugs.

DynamoDB đổi cách chơi: **bạn khai báo trước cách sẽ đọc dữ liệu, đổi lại mọi thao tác theo khoá đều nhanh như nhau** (thường dưới 10 ms), dù bảng có 1 nghìn hay 1 tỷ item. Không có server để quản lý, trả tiền theo request.

| | Postgres, MySQL | DynamoDB |
|---|---|---|
| Thiết kế | Chuẩn hoá bảng, truy vấn gì cũng được nhờ SQL và JOIN | **Thiết kế theo cách đọc** (access pattern) trước, không có JOIN |
| Mở rộng | Nâng máy, read replica, shard thủ công | Tự chia partition, gần như không giới hạn |
| Truy vấn ngoài dự kiến | Viết SQL mới là xong | Phải thêm index hoặc quét cả bảng (chậm, đắt) |
| Vận hành | Bạn hoặc RDS quản lý instance | Serverless hoàn toàn |
| Hợp với | Báo cáo, truy vấn phức tạp, dữ liệu quan hệ chặt | Truy cập theo khoá với tải lớn: giỏ hàng, phiên đăng nhập, đơn hàng theo khách, IoT |

---

## 2. Bảng, item, khoá chính

```mermaid
flowchart TB
    subgraph T["Bảng orders"]
        direction TB
        I1["Item<br/>customerId = c1 | orderId = 2026-11-03#A001<br/>status = SHIPPED, total = 120"]
        I2["Item<br/>customerId = c1 | orderId = 2026-12-01#A007<br/>status = PENDING, total = 45, note = gift"]
        I3["Item<br/>customerId = c2 | orderId = 2026-11-20#A004<br/>status = PENDING, total = 300"]
    end
```

| Khái niệm | Là gì | Ghi nhớ |
|---|---|---|
| **Table** | Tập hợp item | Không có schema cố định ngoài khoá chính |
| **Item** | Một bản ghi | Tối đa **400 KB**. Mỗi item có thể có thuộc tính khác nhau (`note` chỉ có ở I2) |
| **Attribute** | Một trường | Kiểu: `S` chuỗi, `N` số, `B` nhị phân, `BOOL`, `NULL`, `L` list, `M` map, `SS`/`NS`/`BS` tập hợp |
| **Partition key** (HASH) | Phần bắt buộc của khoá chính | Quyết định item nằm ở partition nào |
| **Sort key** (RANGE) | Phần tuỳ chọn | Các item cùng partition key được **sắp xếp** theo nó |

Hai kiểu khoá chính:

| Kiểu | Khoá | Ví dụ | Duy nhất theo |
|---|---|---|---|
| Đơn | Chỉ partition key | `userId` | `userId` |
| Ghép | Partition key + sort key | `customerId` + `orderId` | Cặp (`customerId`, `orderId`) |

Mẹo sort key: ghép thông tin có thứ tự vào đầu chuỗi, ví dụ `2026-12-01#A007`. Sort key sắp theo chuỗi nên đơn hàng tự xếp theo ngày, và lọc được "các đơn tháng 12" bằng `begins_with(orderId, '2026-12')`.

---

## 3. Partition: vì sao chọn khoá quan trọng

DynamoDB băm (hash) partition key để chọn **partition** lưu item. Mỗi partition có giới hạn khoảng **3.000 RCU và 1.000 WCU** mỗi giây.

```mermaid
flowchart LR
    W["PutItem<br/>customerId = c1"] --> H["hash(c1)"]
    H --> P2
    subgraph PS["Các partition (DynamoDB tự quản lý)"]
        P1["Partition 1<br/>c7, c9..."]
        P2["Partition 2<br/>c1 (các đơn sắp theo orderId), c4..."]
        P3["Partition 3<br/>c2, c5..."]
    end
```

| Partition key | Đánh giá |
|---|---|
| `customerId`, `userId`, `deviceId` | **Tốt**: nhiều giá trị khác nhau, tải trải đều |
| `status` (chỉ vài giá trị) | **Xấu**: mọi đơn `PENDING` dồn vào một chỗ |
| `date` hôm nay | **Xấu**: mọi lượt ghi trong ngày dồn vào một partition (**hot partition**) |

Hot partition gây **throttling** (`ProvisionedThroughputExceededException`) dù tổng capacity của bảng vẫn còn dư.

---

## 4. Ba cách đọc: GetItem, Query, Scan

```mermaid
flowchart TB
    G["GetItem<br/>đúng 1 item<br/>cần đủ khoá chính"] --> GF["Nhanh nhất, rẻ nhất"]
    Q["Query<br/>nhiều item cùng partition key<br/>lọc theo sort key"] --> QF["Nhanh, chỉ đọc đúng phần cần"]
    S["Scan<br/>đọc TOÀN BỘ bảng"] --> SF["Chậm, tốn tiền theo kích thước bảng<br/>tránh dùng trong luồng chính"]
```

| Thao tác | Điều kiện | Ví dụ |
|---|---|---|
| `GetItem` | `customerId = c1` **và** `orderId = 2026-12-01#A007` | Xem chi tiết một đơn |
| `Query` | `customerId = c1`, tuỳ chọn thêm điều kiện sort key: `=`, `<`, `>`, `BETWEEN`, `begins_with` | Các đơn của c1 trong tháng 12, mới nhất trước |
| `Scan` | Không cần khoá | Xuất dữ liệu, chạy job định kỳ |

### Filter expression không làm rẻ đi

```mermaid
flowchart LR
    R["Đọc item theo key condition<br/>(TÍNH TIỀN phần này)"] --> F["Áp FilterExpression<br/>bỏ bớt item"]
    F --> OUT["Trả về client"]
```

`FilterExpression` chạy **sau khi đã đọc**. Scan 1 triệu item để lọc ra 10 item vẫn trả tiền đọc 1 triệu item. Kết quả có `ScannedCount` (đã đọc) và `Count` (trả về) để thấy rõ điều này.

### Phân trang

Mỗi lần `Query` hoặc `Scan` đọc tối đa **1 MB**. Còn dữ liệu thì kết quả có `LastEvaluatedKey`, gửi lại nó trong `ExclusiveStartKey` để đọc trang tiếp. CLI tự phân trang, SDK thì bạn tự lặp (hoặc dùng `paginateQuery`).

---

## 5. Index phụ: đọc theo cách khác

Khoá chính chỉ cho đọc theo `customerId`. Muốn tìm "mọi đơn `PENDING`" mà không Scan, cần **index phụ**.

```mermaid
flowchart LR
    subgraph BASE["Bảng orders (PK customerId, SK orderId)"]
        direction TB
        B1["c1 | 2026-12-01#A007 | PENDING"]
        B2["c2 | 2026-11-20#A004 | PENDING"]
        B3["c1 | 2026-11-03#A001 | SHIPPED"]
    end
    subgraph GSI["GSI status-index (PK status, SK orderId)"]
        direction TB
        G1["PENDING | 2026-11-20#A004 | c2"]
        G2["PENDING | 2026-12-01#A007 | c1"]
        G3["SHIPPED | 2026-11-03#A001 | c1"]
    end
    BASE -->|"DynamoDB tự sao chép<br/>(bất đồng bộ)"| GSI
```

| | LSI (Local Secondary Index) | GSI (Global Secondary Index) |
|---|---|---|
| Partition key | **Giống** bảng | **Khác** tuỳ ý |
| Sort key | Khác | Tuỳ ý |
| Tạo khi nào | **Chỉ lúc tạo bảng** | Bất cứ lúc nào |
| Số lượng | Tối đa 5 | Mặc định tối đa 20 |
| Đọc nhất quán mạnh | Có | **Không**, chỉ eventually consistent |
| Capacity | Dùng chung với bảng | Riêng, GSI thiếu capacity có thể làm **chậm cả việc ghi vào bảng** |

**Projection** quyết định index chứa những thuộc tính nào: `KEYS_ONLY`, `INCLUDE` (chọn vài thuộc tính), `ALL`. Chứa càng nhiều thì đọc càng tiện nhưng lưu càng tốn.

Trong thực tế GSI được dùng nhiều hơn hẳn LSI.

---

## 6. Nhất quán khi đọc

```mermaid
sequenceDiagram
    participant App
    participant DDB as DynamoDB (3 bản sao ở 3 AZ)
    App->>DDB: PutItem total = 50
    DDB-->>App: OK (đã ghi bền vững)
    App->>DDB: GetItem (mặc định: eventually consistent)
    DDB-->>App: Có thể trả total cũ trong khoảnh khắc ngắn
    App->>DDB: GetItem ConsistentRead = true
    DDB-->>App: Luôn trả total = 50
```

| Kiểu đọc | Chi phí | Dùng khi |
|---|---|---|
| Eventually consistent (mặc định) | **Một nửa** | Phần lớn trường hợp |
| Strongly consistent (`ConsistentRead`) | Gấp đôi | Cần chắc chắn đọc bản mới nhất ngay sau khi ghi. Không dùng được với GSI |
| Transactional | Gấp 4 eventually | Đọc trong transaction |

---

## 7. Capacity: tính tiền thế nào

| Chế độ | Cách tính | Hợp với |
|---|---|---|
| **On-demand** | Trả theo số request, tự co giãn | Tải khó đoán, app mới, dev/test. Lựa chọn mặc định hợp lý |
| **Provisioned** | Đặt trước số RCU, WCU mỗi giây, có thể bật auto scaling | Tải ổn định, đoán được, muốn tối ưu chi phí |

Đơn vị (đề thi rất hay bắt tính):

| Đơn vị | Bằng |
|---|---|
| **1 RCU** | 1 lần đọc **strongly consistent** mỗi giây cho item tới **4 KB**, hoặc **2** lần đọc eventually consistent |
| **1 WCU** | 1 lần ghi mỗi giây cho item tới **1 KB** |
| Transaction | Gấp đôi: 2 RCU mỗi lần đọc 4 KB, 2 WCU mỗi lần ghi 1 KB |

Cách tính: **làm tròn kích thước item lên** theo bội số 4 KB (đọc) hoặc 1 KB (ghi), rồi nhân số lần mỗi giây.

| Bài toán | Tính | Kết quả |
|---|---|---|
| 10 lần đọc/giây, item 6 KB, strongly consistent | làm tròn 6 KB lên 8 KB = 2 đơn vị; 2 x 10 | **20 RCU** |
| Như trên nhưng eventually consistent | 20 / 2 | **10 RCU** |
| 5 lần ghi/giây, item 2,5 KB | làm tròn lên 3 KB = 3 đơn vị; 3 x 5 | **15 WCU** |

Vượt capacity thì bị **throttle**: SDK tự thử lại với **exponential backoff**. Lỗi vẫn lặp lại thì tăng capacity, chuyển on-demand, hoặc sửa hot partition.

---

## 8. Ghi an toàn

### Ghi có điều kiện

Mặc định `PutItem` **ghi đè** item cùng khoá mà không báo gì. Thêm `ConditionExpression` để DynamoDB kiểm tra trước khi ghi:

| Mục đích | Condition |
|---|---|
| Chỉ tạo mới, không ghi đè | `attribute_not_exists(orderId)` |
| Chỉ cập nhật khi đơn còn `PENDING` | `#s = :pending` |
| Khoá lạc quan (optimistic locking) | `version = :expected`, đồng thời tăng `version` |

Sai điều kiện thì nhận `ConditionalCheckFailedException`, không có gì bị ghi.

```mermaid
sequenceDiagram
    participant A as Request A
    participant B as Request B
    participant DDB as DynamoDB
    A->>DDB: Get đơn A007 (version 3)
    B->>DDB: Get đơn A007 (version 3)
    A->>DDB: Update ... IF version = 3, SET version = 4
    DDB-->>A: OK
    B->>DDB: Update ... IF version = 3, SET version = 4
    DDB-->>B: ConditionalCheckFailedException
    Note over B: Đọc lại bản mới rồi thử lại,<br/>không ghi đè mất thay đổi của A
```

### Bộ đếm nguyên tử

`UpdateItem` với `ADD orderCount :one` hoặc `SET views = views + :one` cộng ngay trên server, nhiều request cùng lúc vẫn không mất lượt đếm.

### Batch và transaction

| | Batch (`BatchWriteItem`, `BatchGetItem`) | Transaction (`TransactWriteItems`, `TransactGetItems`) |
|---|---|---|
| Mục đích | Gửi nhiều thao tác trong một lần gọi cho nhanh | **Tất cả hoặc không gì cả** |
| Giới hạn | Ghi 25 item, đọc 100 item mỗi lần | Tới 100 thao tác mỗi lần |
| Một phần lỗi | Trả `UnprocessedItems`, bạn tự gửi lại | Huỷ toàn bộ: `TransactionCanceledException` |
| Chi phí | Như thao tác đơn | Gấp đôi |

Ví dụ transaction: tạo đơn mới **và** tăng `orderCount` của khách. Nếu đơn đã tồn tại, cả hai đều không xảy ra.

---

## 9. Các tính năng đi kèm

```mermaid
flowchart LR
    T[("Bảng DynamoDB")] --> TTL["TTL<br/>tự xoá item hết hạn"]
    T --> ST["Streams<br/>luồng thay đổi 24 giờ"]
    ST --> L["Lambda<br/>gửi email, đồng bộ search"]
    T --> DAX["DAX<br/>cache trong bộ nhớ, micro giây"]
    T --> GT["Global tables<br/>bản sao nhiều region"]
    T --> PITR["PITR<br/>khôi phục về bất kỳ giây nào<br/>trong 35 ngày"]
```

| Tính năng | Ghi nhớ |
|---|---|
| **TTL** | Đặt một thuộc tính kiểu **Number**, giá trị là **Unix epoch giây**. Item hết hạn bị xoá **trong vòng vài ngày**, không tốn WCU. Trước khi bị xoá vẫn đọc được, nên lọc bằng filter |
| **Streams** | Ghi lại mọi thay đổi trong 24 giờ, theo thứ tự với mỗi item. Chọn view: `KEYS_ONLY`, `NEW_IMAGE`, `OLD_IMAGE`, `NEW_AND_OLD_IMAGES`. Kích hoạt Lambda qua event source mapping |
| **DAX** | Cache đặt trước DynamoDB, dùng cùng API. Hợp với đọc lặp lại nhiều. Không giúp gì cho ghi |
| **Global tables** | Bản sao ở nhiều region, ghi ở đâu cũng được |
| **PITR** | Point-in-time recovery: khôi phục bảng về một thời điểm trong 35 ngày gần nhất |

---

## 10. Thiết kế dữ liệu: bắt đầu từ cách đọc

Với SQL bạn thiết kế bảng trước, nghĩ truy vấn sau. Với DynamoDB làm **ngược lại**:

```mermaid
flowchart LR
    A["1. Liệt kê access pattern<br/>'lấy đơn của khách theo ngày'<br/>'lấy mọi đơn PENDING'"] --> B["2. Chọn partition key, sort key<br/>phục vụ pattern chính"]
    B --> C["3. Thêm GSI cho<br/>pattern còn lại"]
    C --> D["4. Kiểm tra: pattern nào<br/>còn phải Scan?"]
```

| Access pattern | Đáp ứng bằng |
|---|---|
| Lấy một đơn | `GetItem` trên bảng |
| Các đơn của khách, mới nhất trước | `Query customerId`, `ScanIndexForward = false` |
| Các đơn của khách trong tháng 12 | `Query` với `begins_with(orderId, '2026-12')` |
| Mọi đơn `PENDING` | `Query` trên GSI `status-index` |

Nâng cao hơn là **single-table design**: lưu nhiều loại thực thể (khách, đơn, sản phẩm) trong **một bảng**, dùng khoá dạng `CUSTOMER#c1`, `ORDER#A007` để một `Query` lấy được cả khách lẫn đơn. Lab có một bước nhỏ theo hướng này (item `PROFILE` nằm chung bảng với đơn).

---

## 11. Bảo mật

| Lớp | Ghi nhớ |
|---|---|
| IAM | Quyền theo action và ARN bảng, ARN index (`.../table/orders/index/*`) |
| Phân quyền theo hàng | Condition `dynamodb:LeadingKeys` = `${aws:userid}` hoặc ID người dùng: mỗi người chỉ đọc được item có partition key của mình |
| Resource-based policy | DynamoDB hỗ trợ policy gắn vào bảng và stream (từ 3/2024), dùng cho truy cập khác account |
| Mã hoá khi lưu | Luôn bật. Chọn khoá AWS owned (mặc định), AWS managed, hoặc customer managed trong KMS |
| Mạng | VPC endpoint (gateway) để truy cập từ VPC mà không ra internet |

---

## 12. Best practice

| Nên | Vì sao |
|---|---|
| Viết danh sách access pattern **trước** khi tạo bảng | Đổi khoá chính về sau phải tạo bảng mới và chuyển dữ liệu |
| Chọn partition key có **nhiều giá trị**, tải trải đều | Tránh hot partition và throttle |
| Dùng `Query`, `GetItem`; hạn chế `Scan` trong luồng chính | Scan tốn tiền theo kích thước bảng |
| Dùng `ConditionExpression` khi tạo mới hoặc cập nhật quan trọng | Không ghi đè mất dữ liệu khi có nhiều request cùng lúc |
| Chỉ dùng strongly consistent khi thật sự cần | Đắt gấp đôi |
| Bắt đầu bằng **on-demand**, chuyển provisioned khi tải ổn định | Không phải đoán capacity |
| Dùng `ProjectionExpression` lấy đúng thuộc tính cần | Giảm dữ liệu truyền đi (lưu ý: **không** giảm RCU) |
| Lưu file lớn trên S3, DynamoDB chỉ giữ key S3 | Item tối đa 400 KB, item to thì mỗi lần đọc ghi đều đắt |
| Bật **PITR** cho bảng quan trọng | Khôi phục được khi xoá hoặc ghi nhầm |
| Dùng TTL cho dữ liệu có hạn: phiên đăng nhập, mã OTP, log tạm | Tự dọn, không tốn WCU |

---

## 13. Bẫy hay gặp và góc thi DVA-C03

- `put-item` ngay sau `create-table` báo `ResourceNotFoundException`: bảng còn `CREATING`. Chờ bằng `aws dynamodb wait table-exists` hoặc waiter trong SDK.
- `Invalid ... Attribute name is a reserved keyword; reserved keyword: status`: dùng tên giả `#s` trong `ExpressionAttributeNames`.
- `ValidationException` khi query GSI với `ConsistentRead`: GSI chỉ hỗ trợ eventually consistent.
- Muốn truy vấn theo thuộc tính khác partition key, cần sort key khác: **GSI**. Cùng partition key, sort key khác, và còn kịp lúc tạo bảng: **LSI**.
- "Cần đọc micro giây cho dữ liệu đọc nhiều": **DAX**. "Phản ứng khi item thay đổi": **Streams + Lambda**. "Tự xoá dữ liệu cũ không tốn tiền ghi": **TTL**.
- Tính RCU, WCU: nhớ làm tròn kích thước **lên** trước khi nhân.
- `BatchWriteItem` thành công nhưng thiếu dữ liệu: quên xử lý `UnprocessedItems`.

---

## 14. Tự kiểm tra

1. Bảng `sessions` với partition key là `createdDate` (ngày tạo). Tải cao thì bị throttle dù capacity tổng còn dư. Vì sao, sửa thế nào?
2. Cần lấy 5 đơn mới nhất của khách `c1`. Viết `Query` thế nào (nói ý, không cần cú pháp đầy đủ)?
3. Scan bảng 10 GB với filter `status = PENDING`, kết quả trả về 2 item. Bạn trả tiền đọc bao nhiêu dữ liệu?
4. Item 9 KB, 20 lần đọc eventually consistent mỗi giây. Cần bao nhiêu RCU? Nếu strongly consistent?
5. Hai nhân viên cùng sửa một đơn hàng, người lưu sau ghi đè mất thay đổi của người trước. Dùng kỹ thuật gì?
6. Đặt TTL `expiresAt` cho item phiên đăng nhập. Đã quá hạn 1 giờ, `GetItem` vẫn trả item. Lỗi à? App nên làm gì?

<details><summary>Đáp án</summary>

1. Mọi phiên trong ngày cùng một partition key, dồn vào một partition (hot partition). Đổi partition key thành giá trị phân tán như `sessionId` hoặc `userId`.
2. `Query` với `customerId = c1`, `ScanIndexForward = false` (sắp giảm dần theo sort key), `Limit = 5`. Sort key phải bắt đầu bằng ngày.
3. **Cả 10 GB.** Filter chạy sau khi đọc. Nên tạo GSI theo `status` để `Query`.
4. 9 KB làm tròn lên 12 KB = 3 đơn vị. Strongly: 3 x 20 = **60 RCU**. Eventually: **30 RCU**.
5. **Optimistic locking**: thuộc tính `version`, cập nhật kèm điều kiện `version = giá trị đã đọc` và tăng `version`. Người đến sau nhận `ConditionalCheckFailedException` và phải đọc lại.
6. **Không phải lỗi.** TTL xoá trong vòng vài ngày. App nên lọc: bỏ qua item có `expiresAt` nhỏ hơn thời điểm hiện tại (filter expression hoặc kiểm tra trong code).
</details>
