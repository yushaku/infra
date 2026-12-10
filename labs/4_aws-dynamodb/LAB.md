# Lab 4: Amazon DynamoDB

## Goal

Thực hành những gì đã đọc trong [THEORY.md](THEORY.md): tạo bảng với khoá ghép, `GetItem`, `Query`, `Scan`, GSI, ghi có điều kiện, bộ đếm, transaction, TTL, và Document Client trong SDK.

Skill DVA-C03: **1.3.2** (chọn khoá và index cho DynamoDB), **1.3.4** (thao tác dữ liệu: query, scan, ghi có điều kiện, nhất quán).

**Cách làm:** bạn tự chạy từng lệnh, điền output vào ô `Kết quả của bạn` và trả lời **Quan sát**. Kết quả khác lý thuyết (hoặc emulator báo `501`) thì ghi lại nguyên văn.

## Prerequisites

Làm xong `3_aws-s3`. Chạy từ thư mục `labs/4_aws-dynamodb`:

```bash
../../emulators/aws/emulator.sh start
source ../../emulators/aws/env.sh
pnpm install
aws sts get-caller-identity --query Account --output text    # phải là 000000000000
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `pnpm install` | Cài `@aws-sdk/client-dynamodb` và `@aws-sdk/lib-dynamodb` cho `sdk.mjs` |

Dữ liệu mẫu: bảng `orders`, partition key `customerId`, sort key `orderId` dạng `<ngày>#<mã>`.

| File | Dùng ở |
| --- | --- |
| `files/create-table.json` | Phần 1 |
| `files/seed.json` | Phần 2: 6 đơn của khách `c1`, `c2` và 2 item `PROFILE` |
| `files/add-gsi.json` | Phần 5 |
| `files/place-order.json` | Phần 7 |
| `sdk.mjs` | Phần 9 |
| `cleanup.sh` | Clean up |

Mở `files/create-table.json` và `files/seed.json` đọc trước khi chạy.

## Run

### Phần 1: Tạo bảng, và vì sao phải chờ

```bash
aws dynamodb create-table --cli-input-json file://files/create-table.json \
  --query 'TableDescription.TableStatus' && \
aws dynamodb put-item --table-name orders \
  --item '{"customerId": {"S": "c0"}, "orderId": {"S": "test"}}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `dynamodb create-table` | Tạo bảng |
| `--cli-input-json file://...` | Lấy **toàn bộ tham số** từ file JSON thay vì gõ từng `--tham-số`. Hợp với lệnh nhiều tham số lồng nhau |
| `--query 'TableDescription.TableStatus'` | Chỉ in trạng thái bảng ngay sau khi tạo |
| `&&` | Chạy `put-item` **ngay lập tức** nếu `create-table` thành công |
| `put-item --item '{...}'` | Ghi một item. Mỗi giá trị phải ghi rõ kiểu: `{"S": "c0"}` là chuỗi, `{"N": "45"}` là số (số cũng viết trong ngoặc kép) |

Kết quả của bạn:

```text

```

Giờ chờ bảng sẵn sàng rồi ghi lại:

```bash
aws dynamodb wait table-exists --table-name orders
aws dynamodb describe-table --table-name orders \
  --query 'Table.[TableStatus,KeySchema,BillingModeSummary.BillingMode]'
aws dynamodb put-item --table-name orders \
  --item '{"customerId": {"S": "c0"}, "orderId": {"S": "test"}}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `wait table-exists` | Hỏi lại liên tục đến khi bảng `ACTIVE`, rồi mới trả về |
| `describe-table` | Xem cấu hình và trạng thái bảng |

Kết quả của bạn:

```text

```

**Quan sát**

1. Trạng thái ngay sau `create-table` là gì? `put-item` đầu tiên báo lỗi gì?
2. Code khởi tạo hạ tầng trong thực tế nên xử lý chuyện này ra sao?

### Phần 2: Nạp dữ liệu, GetItem và nhất quán

```bash
aws dynamodb batch-write-item --request-items file://files/seed.json
aws dynamodb get-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "2026-12-01#A007"}}' \
  --return-consumed-capacity TOTAL
aws dynamodb get-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "2026-12-01#A007"}}' \
  --consistent-read --return-consumed-capacity TOTAL --query ConsumedCapacity
aws dynamodb get-item --table-name orders --key '{"customerId": {"S": "c1"}}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `batch-write-item --request-items file://...` | Ghi nhiều item trong một lần gọi (tối đa 25). File có dạng `{"tên bảng": [{"PutRequest": {"Item": ...}}]}` |
| `get-item --key '{...}'` | Đọc đúng một item, cần **đủ** partition key và sort key |
| `--return-consumed-capacity TOTAL` | Kèm theo số capacity mà lệnh đã tiêu |
| `--consistent-read` | Đọc nhất quán mạnh |

Kết quả của bạn:

```text

```

**Quan sát**

1. `batch-write-item` có trả `UnprocessedItems` không? Nếu có item trong đó, bạn phải làm gì?
2. So `CapacityUnits` của lần đọc thường và lần đọc `--consistent-read`. Có khớp với THEORY mục 6, 7 không?
3. `get-item` cuối (chỉ có `customerId`) báo lỗi gì? Vì sao?

### Phần 3: Query

```bash
aws dynamodb query --table-name orders \
  --key-condition-expression 'customerId = :c' \
  --expression-attribute-values '{":c": {"S": "c1"}}' \
  --query 'Items[].orderId.S'

aws dynamodb query --table-name orders \
  --key-condition-expression 'customerId = :c AND begins_with(orderId, :m)' \
  --expression-attribute-values '{":c": {"S": "c1"}, ":m": {"S": "2026-12"}}' \
  --query 'Items[].[orderId.S,total.N]'

aws dynamodb query --table-name orders \
  --key-condition-expression 'customerId = :c AND orderId < :p' \
  --expression-attribute-values '{":c": {"S": "c1"}, ":p": {"S": "PROFILE"}}' \
  --no-scan-index-forward --max-items 1 \
  --projection-expression 'orderId, total' --query 'Items'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `dynamodb query` | Đọc các item **cùng partition key** |
| `--key-condition-expression 'customerId = :c'` | Điều kiện trên khoá. `:c` là **chỗ giữ giá trị**, giá trị thật nằm ở tham số kế tiếp |
| `--expression-attribute-values '{":c": {"S": "c1"}}'` | Gán giá trị cho các chỗ giữ `:c`, `:m`, `:p` |
| `begins_with(orderId, :m)` | Sort key bắt đầu bằng `2026-12` |
| `orderId < :p` | So sánh chuỗi: mọi ngày `2026-...` đều nhỏ hơn chữ `PROFILE` |
| `--no-scan-index-forward` | Sắp **giảm dần** theo sort key (API: `ScanIndexForward=false`) |
| `--max-items 1` | CLI chỉ in 1 item |
| `--projection-expression 'orderId, total'` | Chỉ lấy 2 thuộc tính này |
| `--query 'Items[].orderId.S'` | `--query` của CLI (lọc output), khác hẳn với API `Query` của DynamoDB |

Kết quả của bạn:

```text

```

**Quan sát**

1. Query đầu trả mấy item? Item `PROFILE` nằm ở vị trí nào, vì sao?
2. Query cuối trả đơn nào? Nó trả lời access pattern gì trong THEORY mục 10?
3. Có cách nào `Query` mọi đơn `PENDING` của **mọi** khách bằng bảng hiện tại không?

### Phần 4: Scan, filter và từ khoá dành riêng

```bash
aws dynamodb scan --table-name orders \
  --filter-expression 'status = :s' \
  --expression-attribute-values '{":s": {"S": "PENDING"}}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `dynamodb scan` | Đọc **toàn bộ** bảng |
| `--filter-expression` | Lọc **sau khi đọc** |

Kết quả của bạn:

```text

```

Lệnh trên có lỗi. Sửa bằng tên giả `#s`:

```bash
aws dynamodb scan --table-name orders \
  --filter-expression '#s = :s' \
  --expression-attribute-names '{"#s": "status"}' \
  --expression-attribute-values '{":s": {"S": "PENDING"}}' \
  --query '{count: Count, scanned: ScannedCount, ids: Items[].orderId.S}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--expression-attribute-names '{"#s": "status"}'` | `#s` là tên giả của thuộc tính `status`. Dùng khi tên trùng **từ khoá dành riêng** của DynamoDB hoặc chứa ký tự đặc biệt |
| `Count`, `ScannedCount` | Số item trả về và số item **đã đọc** |

Kết quả của bạn:

```text

```

**Quan sát**

1. Lỗi đầu tiên nói gì?
2. `count` và `scanned` lệch nhau bao nhiêu? Nếu bảng có 10 triệu item thì bạn trả tiền theo con số nào?

### Phần 5: GSI cho access pattern mới

```bash
aws dynamodb update-table --cli-input-json file://files/add-gsi.json \
  --query 'TableDescription.GlobalSecondaryIndexes[].[IndexName,IndexStatus]'
aws dynamodb describe-table --table-name orders \
  --query 'Table.GlobalSecondaryIndexes[].[IndexName,IndexStatus]'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `update-table` + `GlobalSecondaryIndexUpdates.Create` | Thêm GSI vào bảng đang chạy. Phải khai báo `AttributeDefinitions` cho các thuộc tính làm khoá của index |
| `describe-table --query 'Table.GlobalSecondaryIndexes[]...'` | Xem trạng thái index: `CREATING` rồi `ACTIVE`. Chạy lại đến khi `ACTIVE` |

Kết quả của bạn:

```text

```

Khi index đã `ACTIVE`:

```bash
aws dynamodb query --table-name orders --index-name status-index \
  --key-condition-expression '#s = :s' \
  --expression-attribute-names '{"#s": "status"}' \
  --expression-attribute-values '{":s": {"S": "PENDING"}}' \
  --query '{count: Count, scanned: ScannedCount, orders: Items[].[customerId.S,orderId.S]}'

aws dynamodb query --table-name orders --index-name status-index \
  --key-condition-expression '#s = :s' \
  --expression-attribute-names '{"#s": "status"}' \
  --expression-attribute-values '{":s": {"S": "PENDING"}}' \
  --consistent-read
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--index-name status-index` | Query trên index thay vì bảng. Khoá lúc này là `status` và `orderId` |

Kết quả của bạn:

```text

```

**Quan sát**

1. So `scanned` với phần 4.
2. Lệnh có `--consistent-read` báo gì? Đối chiếu THEORY mục 5.
3. Item `PROFILE` không có `status`. Nó có xuất hiện trong index không? (Gợi ý: GSI chỉ chứa item **có** thuộc tính khoá của index, gọi là sparse index.)

### Phần 6: Ghi có điều kiện và bộ đếm

```bash
aws dynamodb put-item --table-name orders \
  --item '{"customerId": {"S": "c2"}, "orderId": {"S": "2026-11-20#A004"}, "status": {"S": "PENDING"}, "total": {"N": "1"}}' \
  --condition-expression 'attribute_not_exists(orderId)'

aws dynamodb update-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "2026-12-01#A007"}}' \
  --update-expression 'SET #s = :shipped' \
  --condition-expression '#s = :pending' \
  --expression-attribute-names '{"#s": "status"}' \
  --expression-attribute-values '{":shipped": {"S": "SHIPPED"}, ":pending": {"S": "PENDING"}}' \
  --return-values ALL_NEW
```

Chạy lại **đúng lệnh `update-item`** ở trên lần nữa.

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--condition-expression 'attribute_not_exists(orderId)'` | Chỉ ghi nếu item với khoá này **chưa tồn tại** |
| `update-item --update-expression 'SET #s = :shipped'` | Sửa vài thuộc tính, không ghi đè cả item |
| `--condition-expression '#s = :pending'` | Chỉ sửa khi đơn đang `PENDING` |
| `--return-values ALL_NEW` | Trả về item sau khi sửa |

Kết quả của bạn:

```text

```

Bộ đếm nguyên tử:

```bash
aws dynamodb update-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "PROFILE"}}' \
  --update-expression 'ADD orderCount :one' \
  --expression-attribute-values '{":one": {"N": "1"}}' \
  --return-values UPDATED_NEW
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `ADD orderCount :one` | Cộng 1 ngay trên server, không cần đọc trước |
| `--return-values UPDATED_NEW` | Chỉ trả các thuộc tính vừa đổi, giá trị mới |

Kết quả của bạn:

```text

```

**Quan sát**

1. `put-item` đầu báo lỗi gì? Nếu bỏ `--condition-expression`, chuyện gì xảy ra với đơn `A004` (`total` 300)?
2. `update-item` lần 2 báo gì? Điều kiện này bảo vệ bạn khỏi tình huống nào?
3. Vì sao `ADD` an toàn hơn "đọc `orderCount`, cộng 1 trong code, ghi lại"?

### Phần 7: Transaction

Mở `files/place-order.json`: tạo đơn `A010` cho `c1` **và** tăng `orderCount` của `c1`, tất cả hoặc không gì cả.

```bash
aws dynamodb get-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "PROFILE"}}' --query 'Item.orderCount.N'
aws dynamodb transact-write-items --cli-input-json file://files/place-order.json
aws dynamodb get-item --table-name orders \
  --key '{"customerId": {"S": "c1"}, "orderId": {"S": "PROFILE"}}' --query 'Item.orderCount.N'
```

Chạy lại **cả 3 lệnh** lần nữa.

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `transact-write-items` | Gửi nhiều thao tác (`Put`, `Update`, `Delete`, `ConditionCheck`) chạy nguyên tử |

Kết quả của bạn:

```text

```

**Quan sát**

1. Lần 1, `orderCount` tăng bao nhiêu?
2. Lần 2 báo lỗi gì? Trong `CancellationReasons`, thao tác nào thất bại? `orderCount` có tăng không?

### Phần 8: TTL

```bash
aws dynamodb update-time-to-live --table-name orders \
  --time-to-live-specification Enabled=true,AttributeName=expiresAt
aws dynamodb describe-time-to-live --table-name orders

PAST=$(( $(date +%s) - 3600 ))
aws dynamodb put-item --table-name orders \
  --item "{\"customerId\": {\"S\": \"c9\"}, \"orderId\": {\"S\": \"cart\"}, \"expiresAt\": {\"N\": \"$PAST\"}}"
aws dynamodb get-item --table-name orders \
  --key '{"customerId": {"S": "c9"}, "orderId": {"S": "cart"}}'
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `update-time-to-live --time-to-live-specification Enabled=true,AttributeName=expiresAt` | Bật TTL, dùng thuộc tính `expiresAt` làm thời điểm hết hạn |
| `PAST=$(( $(date +%s) - 3600 ))` | `date +%s` là Unix epoch giây hiện tại; trừ 3600 là 1 giờ trước |
| `--item "{\"customerId\": ...}"` | Dùng ngoặc **kép** để shell chèn được `$PAST`, nên phải viết `\"` cho dấu ngoặc kép bên trong JSON |

Kết quả của bạn:

```text

```

**Quan sát**

1. Item đã hết hạn 1 giờ, `get-item` còn trả về không? Đối chiếu THEORY mục 9.
2. Viết `--filter-expression` để một `Scan` bỏ qua item đã hết hạn (gợi ý: so `expiresAt` với `:now`).

### Phần 9: Làm lại bằng code

```bash
node sdk.mjs
node sdk.mjs
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `node sdk.mjs` | Query 2 đơn mới nhất của `c1`, rồi tạo đơn cho `c3` với điều kiện chỉ tạo mới. Chạy 2 lần để thấy lần 2 bị chặn |

Kết quả của bạn:

```text

```

**Quan sát**

1. Trong code, giá trị viết là `"c1"` chứ không phải `{"S": "c1"}`. Thư viện nào làm việc chuyển đổi?
2. Lần chạy 2, tên lỗi (`err.name`) là gì? Code thật nên làm gì khi bắt được lỗi này?

## Clean up

```bash
sh cleanup.sh
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sh cleanup.sh` | Xoá bảng `orders` (kèm GSI), chờ đến khi xoá xong. Chạy lại nhiều lần không lỗi |

## Câu hỏi kiểu đề thi

1. **(1.3.2)** App game lưu điểm: cần lấy điểm của một người chơi, và top 10 điểm cao nhất của **mỗi màn chơi**. Thiết kế khoá chính và index thế nào?
2. **(1.3.4)** Item 3 KB, cần 100 lần đọc strongly consistent và 20 lần ghi mỗi giây ở chế độ provisioned. Cần bao nhiêu RCU, WCU?
3. **(1.3.4)** Dev viết `Scan` có `FilterExpression` để tìm đơn của một khách, chạy chậm dần khi bảng lớn lên. Nguyên nhân và cách sửa?
4. **(1.3.2)** Sau khi tạo bảng 3 tháng, cần thêm truy vấn theo thuộc tính `email`. Dùng LSI hay GSI? Vì sao?
5. **(1.3.4)** Hai Lambda chạy song song cùng trừ tồn kho của một sản phẩm, đôi khi tồn kho bị âm. Sửa thế nào?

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
| Khoá chính | |
| Query và Scan | |
| GSI | |
| Nhất quán và capacity | |
| Ghi có điều kiện, transaction | |
| TTL | |
