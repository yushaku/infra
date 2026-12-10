# Bài 1 (lý thuyết): Một request AWS gồm những gì

Đọc trước lab [LAB.md](LAB.md). Đọc xong bạn sẽ trả lời được:

- Mỗi lệnh `aws` hoặc mỗi lần gọi SDK cần biết **4 thứ** gì, lấy chúng ở đâu.
- Key dài hạn và key tạm thời khác nhau thế nào, vì sao nên dùng key tạm thời.
- AWS làm sao biết request là của bạn mà **không cần gửi secret key** đi.

---

## 1. Vấn đề: 4 câu hỏi của mọi request

Khi bạn gõ `aws s3 ls`, trước khi gửi đi CLI phải trả lời được 4 câu hỏi:

```mermaid
flowchart LR
    CMD["aws s3 ls"] --> Q1["1. Ai gọi?<br/>credentials"]
    CMD --> Q2["2. Ở vùng nào?<br/>region"]
    CMD --> Q3["3. Gửi tới đâu?<br/>endpoint"]
    Q1 --> Q4["4. Chứng minh là tôi<br/>chữ ký SigV4"]
    Q2 --> Q4
    Q3 --> Q4
    Q4 --> REQ["Request HTTPS<br/>gửi tới AWS"]
```

Ví dụ đời thường: gửi một lá thư bảo đảm. Bạn cần **danh tính người gửi** (credentials), **tỉnh nhận** (region), **địa chỉ bưu cục** (endpoint), và **chữ ký** trên phong bì để bưu cục tin thư là của bạn (SigV4).

Phần lớn lỗi kiểu "máy tôi chạy được, lên server thì không" là do một trong 4 thứ này được lấy từ **nguồn khác** với bạn tưởng.

---

## 2. Credentials: ai đang gọi

### Hai loại key

```mermaid
flowchart TB
    subgraph LONG["Key dài hạn (IAM user)"]
        direction LR
        L1["Access key ID<br/>AKIA..."] --- L2["Secret access key"]
    end
    subgraph TEMP["Key tạm thời (do STS cấp)"]
        direction LR
        T1["Access key ID<br/>ASIA..."] --- T2["Secret access key"] --- T3["Session token"]
    end
    LONG ~~~ TEMP
```


|              | Key dài hạn               | Key tạm thời                                      |
| ------------ | ------------------------- | ------------------------------------------------- |
| Nhận ra bằng | ID bắt đầu bằng `AKIA`    | ID bắt đầu bằng `ASIA`, có thêm **session token** |
| Thời hạn     | Vô hạn, đến khi bị xoá    | Từ vài phút tới vài giờ, tự hết hạn               |
| Ai cấp       | Tạo thủ công cho IAM user | **STS** (Security Token Service)                  |
| Lộ ra thì    | Kẻ xấu dùng mãi           | Chỉ dùng được đến khi hết hạn                     |


**Access key ID** giống tên đăng nhập, không bí mật. **Secret access key** giống mật khẩu, **không bao giờ** được gửi đi (xem mục 6).

### Key tạm thời đến từ đâu

Mọi key tạm thời đều do STS cấp, qua một trong các đường sau:

```mermaid
flowchart LR
    SSO["aws sso login<br/>hoặc aws login<br/>(người, máy dev)"] --> STS
    AR["sts assume-role<br/>(đổi sang role khác)"] --> STS
    SVC["Role gắn vào dịch vụ<br/>(EC2, Lambda, ECS)"] --> STS
    GST["sts get-session-token<br/>(thường để kèm MFA)"] --> STS
    STS["AWS STS"] --> K["Key tạm thời<br/>ASIA... + session token"]
```


| Đường                                          | Dùng khi                                                | Thời hạn mặc định        |
| ---------------------------------------------- | ------------------------------------------------------- | ------------------------ |
| `aws sso login` (IAM Identity Center)          | Dev làm việc trên máy, công ty dùng SSO                 | Theo cấu hình phiên SSO  |
| `aws login` (đăng nhập bằng tài khoản Console) | Dev làm việc trên máy, không có SSO. CLI tự làm mới key | Theo phiên đăng nhập     |
| `sts assume-role`                              | Cần quyền của một role khác, hoặc sang account khác     | 1 giờ                    |
| Role gắn vào dịch vụ                           | Code chạy **trên** AWS                                  | SDK tự lấy và tự làm mới |
| `sts get-session-token`                        | Đổi key dài hạn + mã MFA lấy key tạm thời               | 12 giờ                   |


Code chạy trên AWS (Lambda, EC2, ECS) **không cần ai đưa key**: bạn gắn role vào dịch vụ, SDK tự hỏi dịch vụ đó để lấy key tạm thời.

```mermaid
sequenceDiagram
    participant Code as Code trong Lambda
    participant SDK as AWS SDK
    participant Env as Môi trường Lambda
    participant S3 as Amazon S3
    Code->>SDK: new S3Client() rồi gửi GetObject
    SDK->>Env: Có key không?
    Note over Env: Lambda đã assume execution role<br/>và đặt key tạm thời vào biến môi trường
    Env-->>SDK: ASIA... + secret + session token
    SDK->>S3: GetObject (đã ký)
    S3-->>Code: Dữ liệu
```

### Chuỗi tìm credentials (credential provider chain)

CLI và SDK **thử lần lượt** từng nguồn, gặp nguồn đầu tiên có key thì dừng. Thứ tự của CLI (rút gọn):

```mermaid
flowchart TB
    S1["1. Tham số dòng lệnh<br/>--profile"] -->|không có| S2
    S2["2. Biến môi trường<br/>AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY,<br/>AWS_SESSION_TOKEN"] -->|không có| S3
    S3["3. Profile trong file<br/>(chọn bằng AWS_PROFILE, mặc định là default):<br/>role_arn, sso_..., hoặc key trong ~/.aws/credentials"] -->|không có| S4
    S4["4. Container (ECS)"] -->|không có| S5
    S5["5. EC2 instance metadata"] -->|không có| ERR["Lỗi: Unable to locate credentials"]
```

Điểm hay gây nhầm:

- `--profile` (bước 1) **thắng** key trong biến môi trường (bước 2).
- `AWS_PROFILE` chỉ **chọn profile ở bước 3**, nên key trong biến môi trường (bước 2) vẫn thắng nó.
- SDK JS v3 xử lý trường hợp có cả `AWS_PROFILE` và key trong env **khác** CLI. Lab phần 2 cho bạn tự kiểm chứng.

Danh sách đầy đủ: [Configuration and credential precedence](https://docs.aws.amazon.com/cli/latest/userguide/cli-chap-authentication.html#cli-chap-authentication-precedence).

---

## 3. Profile: nhiều danh tính trên một máy

Profile là **một bộ cấu hình có tên**, nằm trong 2 file:

```mermaid
flowchart LR
    subgraph CRED["~/.aws/credentials"]
        C1["[default]<br/>aws_access_key_id<br/>aws_secret_access_key"]
        C2["[work]<br/>..."]
    end
    subgraph CONF["~/.aws/config"]
        F1["[default]<br/>region = ap-southeast-1"]
        F2["[profile work]<br/>region = us-east-1<br/>output = json"]
        F3["[profile prod-reader]<br/>role_arn = arn:aws:iam::...:role/reader<br/>source_profile = work"]
    end
```


|                 | `credentials`                 | `config`                                                        |
| --------------- | ----------------------------- | --------------------------------------------------------------- |
| Chứa            | Key (bí mật)                  | Region, output, role, SSO                                       |
| Tên mục         | `[work]`                      | `[profile work]` (có chữ `profile`), riêng `[default]` không có |
| Đổi vị trí file | `AWS_SHARED_CREDENTIALS_FILE` | `AWS_CONFIG_FILE`                                               |


Profile `prod-reader` ở trên là **profile assume role**: dùng key của `work` để gọi `AssumeRole`, rồi chạy lệnh bằng key tạm thời của role. Bạn sẽ gặp lại nó ở bài IAM.

---

## 4. Region: tài nguyên ở vùng nào

Region được tìm theo thứ tự:

```mermaid
flowchart LR
    R1["--region"] -->|không có| R2["AWS_REGION"]
    R2 -->|không có| R3["AWS_DEFAULT_REGION<br/>(chỉ CLI đọc, SDK JS v3 bỏ qua)"]
    R3 -->|không có| R4["region trong profile"]
    R4 -->|không có| R5["Lỗi: region is missing"]
```

Region **sai** thường không báo lỗi mà gây ra kết quả khó hiểu: bạn tạo queue ở `ap-southeast-1`, sau đó liệt kê ở `us-east-1` và **không thấy gì**, vì tài nguyên theo region (bài 0, mục 4).

Best practice: trong code, dùng `AWS_REGION` (cả CLI và mọi SDK đều đọc), không dựa vào `AWS_DEFAULT_REGION`.

---

## 5. Endpoint: gửi tới địa chỉ nào

Mặc định SDK **tự ghép** địa chỉ từ tên dịch vụ và region:

```text
https://<dịch vụ>.<region>.amazonaws.com
https://sqs.ap-southeast-1.amazonaws.com
https://dynamodb.us-east-1.amazonaws.com
```

Muốn gửi đi chỗ khác (emulator, MinIO) thì ghi đè:


| Cách                                                      | Phạm vi                       |
| --------------------------------------------------------- | ----------------------------- |
| `--endpoint-url https://127.0.0.1:9297`                   | Một lệnh                      |
| `AWS_ENDPOINT_URL`                                        | Mọi dịch vụ                   |
| `AWS_ENDPOINT_URL_<DỊCH_VỤ>`, ví dụ `AWS_ENDPOINT_URL_S3` | Một dịch vụ, thắng biến chung |
| `endpoint_url` trong profile                              | Mọi lệnh dùng profile đó      |


Đây chính là cách `emulators/aws/env.sh` hoạt động: đặt `AWS_ENDPOINT_URL` nên **code không cần sửa gì** khi đổi giữa emulator và AWS thật.

---

## 6. ARN: tên đầy đủ của tài nguyên

**ARN** (Amazon Resource Name) là "địa chỉ đầy đủ" giúp chỉ đúng một tài nguyên trên toàn AWS, dùng nhiều nhất trong IAM policy.

```text
arn:partition:service:region:account-id:resource
arn:aws:sqs:ap-southeast-1:111111111111:orders
arn:aws:iam::111111111111:user/bob              (IAM toàn cầu: bỏ trống region)
arn:aws:s3:::avatars                            (bucket: bỏ trống region và account)
arn:aws:s3:::avatars/2026/me.png                (object trong bucket)
```

Trường bỏ trống vẫn giữ dấu `:`. Nhìn số dấu hai chấm liền nhau là biết tài nguyên đó có phạm vi gì.

---

## 7. SigV4: chứng minh "đây là tôi" mà không gửi mật khẩu

Secret key **không bao giờ đi qua mạng**.

 SDK dùng nó để **sign key** cho request. AWS có bản sao secret nên tự tính lại và so sánh.

```mermaid
sequenceDiagram
    participant SDK as SDK / CLI
    participant AWS as Dịch vụ AWS
    Note over SDK: Ghép nội dung request: method, đường dẫn,<br/>header, body, thời gian, region, dịch vụ
    Note over SDK: Chữ ký = HMAC-SHA256(secret key, nội dung trên)
    SDK->>AWS: Request + header Authorization<br/>(access key ID + chữ ký, KHÔNG có secret)
    Note over AWS: Tìm secret theo access key ID,<br/>tự tính lại chữ ký
    alt Hai chữ ký khớp và thời gian hợp lệ
        AWS-->>SDK: Kiểm tra IAM, rồi xử lý request
    else Không khớp
        AWS-->>SDK: SignatureDoesNotMatch
    end
```

Hệ quả cần nhớ:


| Tình huống                                | Kết quả                                                                                |
| ----------------------------------------- | -------------------------------------------------------------------------------------- |
| Kẻ xấu sửa request trên đường đi          | Chữ ký không còn khớp, AWS từ chối                                                     |
| Kẻ xấu chép lại request cũ để gửi lại sau | Request có thời gian; thường phải tới AWS trong khoảng **5 phút**, quá hạn bị từ chối  |
| Đồng hồ máy bạn lệch nhiều                | Request đúng vẫn bị từ chối. Máy mới dựng, container, VM lâu không đồng bộ giờ hay gặp |
| Access key ID không tồn tại               | `InvalidClientTokenId` (S3 báo `InvalidAccessKeyId`)                                   |
| Key ID đúng, secret sai                   | `SignatureDoesNotMatch`                                                                |
| Key tạm thời hết hạn                      | `ExpiredToken`                                                                         |


Chữ ký còn gắn với **region và dịch vụ**, nên chữ ký cho STS ở `us-east-1` không dùng được cho S3 ở region khác. **Presigned URL** của S3 cũng là SigV4: chữ ký nằm trong URL thay vì header.

Bạn hầu như không bao giờ tự ký: SDK và CLI làm hết. Hiểu cơ chế để **đọc được lỗi**.

---

## 8. Best practice


| Nên                                                                                        | Vì sao                                          |
| ------------------------------------------------------------------------------------------ | ----------------------------------------------- |
| Trên máy dev: `aws sso login` hoặc `aws login` thay cho key dài hạn                        | Key tạm thời, tự hết hạn                        |
| Code chạy trên AWS: gắn role vào dịch vụ, **không** đặt key trong code hay biến môi trường | Không có key nào để lộ, SDK tự làm mới          |
| Không bao giờ commit key vào git                                                           | Bot quét GitHub tìm key chỉ trong vài phút      |
| Kiểm tra danh tính bằng `aws sts get-caller-identity` trước khi làm việc quan trọng        | Biết chắc đang ở account nào, với vai trò gì    |
| Dùng `aws configure list` khi nghi lấy sai nguồn                                           | Cho biết key và region lấy từ đâu               |
| Đặt region rõ ràng bằng `AWS_REGION`                                                       | Mọi SDK đều đọc, tránh tạo tài nguyên nhầm vùng |
| Bắt buộc phải dùng key dài hạn thì xoay vòng định kỳ, cấp quyền tối thiểu                  | Giảm thiệt hại khi bị lộ                        |


---

## 9. Bẫy hay gặp và góc thi DVA-C03

- Đề hỏi "cách **an toàn nhất** để app trên EC2/Lambda truy cập S3" thì đáp án là **IAM role**. Các đáp án đặt key trong code, file config, hay biến môi trường đều sai.
- `ExpiredToken` khi chạy CLI trên máy dev: phiên SSO hoặc key tạm thời hết hạn, đăng nhập lại.
- `SignatureDoesNotMatch` dù chắc chắn key đúng: kiểm tra đồng hồ máy, hoặc có ký tự thừa (dấu cách, xuống dòng) khi copy secret.
- Code chạy được trên máy dev nhưng lỗi `AccessDenied` khi deploy: trên máy dev dùng key của bạn (quyền rộng), trên server dùng role của dịch vụ (quyền hẹp hơn). Cùng code, khác danh tính.
- Tạo tài nguyên xong "biến mất": kiểm tra region.

---

## 10. Tự kiểm tra

1. Shell có `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` trong env và `AWS_PROFILE=work`. Chạy `aws sts get-caller-identity`. CLI dùng key nào?
2. Cũng shell đó, chạy `aws sts get-caller-identity --profile work`. Lần này dùng key nào?
3. Nhìn access key ID `ASIAXXXXXXXX`, bạn biết gì về key này? Ngoài ID và secret, request cần thêm gì?
4. Vì sao kẻ nghe lén request HTTPS (giả sử giải mã được) vẫn không lấy được secret key của bạn?
5. App Node.js chạy trên Lambda cần ghi vào DynamoDB. Bạn đặt key ở đâu?
6. ARN `arn:aws:iam::111111111111:role/reader` không có region. Vì sao?

<details class="orca-details" open>
<summary>Đáp án</summary>

1. **Key trong env.** `AWS_PROFILE` chỉ chọn profile ở bước 3, biến môi trường (bước 2) đứng trước.
2. **Key của profile `work`.** `--profile` là tham số dòng lệnh (bước 1), thắng tất cả.
3. Là **key tạm thời** do STS cấp, sẽ hết hạn. Request cần thêm **session token** (`AWS_SESSION_TOKEN`).
4. Secret **không có trong request**, chỉ có chữ ký tính từ nó. Chữ ký còn gắn thời gian nên không dùng lại được lâu.
5. **Không đặt key nào.** Gắn execution role có quyền ghi DynamoDB vào Lambda, SDK tự lấy key tạm thời.
6. IAM là dịch vụ **toàn cầu** (bài 0, mục 4), role dùng được ở mọi region.

</details>