# Bài 2: IAM, ai được làm gì

Đọc trước lab [LAB.md](LAB.md). Đọc xong bạn sẽ trả lời được:

- IAM có những thành phần nào: user, group, role, policy.
- Đọc và viết được một policy JSON.
- AWS quyết định **cho phép hay từ chối** một request như thế nào.
- Role hoạt động ra sao, khi nào dùng role thay cho user.

## 1. Vấn đề: ai được làm gì trong account

Hãy hình dung account AWS là một **tòa nhà văn phòng**:


| Trong tòa nhà                              | Trong IAM                                                       |
| ------------------------------------------ | --------------------------------------------------------------- |
| Nhân viên có thẻ riêng                     | **User**: một người hoặc một chương trình, có danh tính lâu dài |
| Phòng ban (Kế toán, IT)                    | **Group**: nhóm user để gán quyền chung                         |
| Thẻ khách, mượn trong ngày, trả lại khi về | **Role**: danh tính tạm thời, ai được phép thì "đeo" vào        |
| Quy định "thẻ này mở được phòng nào"       | **Policy**: văn bản JSON ghi rõ được làm gì                     |
| Bảo vệ kiểm tra thẻ ở mỗi cửa              | **IAM** kiểm tra **mọi** request API                            |


Mọi request tới AWS  sau khi qua chữ ký `SigV4` đều phải qua `IAM`:

```mermaid
flowchart LR
    REQ["Request đã ký"] --> AUTHN["1. Xác thực<br/>(authentication)<br/>Bạn là ai?<br/>SigV4"]
    AUTHN --> AUTHZ["2. Phân quyền<br/>(authorization)<br/>Bạn được làm việc này không?<br/>Policy"]
    AUTHZ -->|Allow| OK["Xử lý request"]
    AUTHZ -->|Deny| DENY["AccessDenied"]
```

## 2. Các thành phần của IAM

```mermaid
flowchart TB
    subgraph ID["Danh tính (principal)"]
        U1["User: bob"]
        U2["User: carol"]
        G["Group: developers"]
        R["Role: app-role"]
    end
    subgraph POL["Policy"]
        P1["S3ReadOnly"]
        P2["deploy-lambda"]
    end
    U1 -->|thành viên| G
    U2 -->|thành viên| G
    P1 -->|gắn vào| G
    P2 -->|gắn vào| R
    SVC["Lambda, EC2, user khác"] -.->|assume| R
```


| Thành phần    | Là gì                                                                                        | Ghi nhớ                                                                                                                 |
| ------------- | -------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| **Root user** | Danh tính tạo account                                                                        | Toàn quyền, chỉ dùng cho vài việc đặc biệt (bài 0)                                                                      |
| **User**      | Danh tính lâu dài, có mật khẩu Console và/hoặc access key                                    | Ngày nay ưu tiên IAM Identity Center hoặc role thay cho user                                                            |
| **Group**     | Tập hợp user                                                                                 | **Không** phải danh tính: không đăng nhập được, không ghi được làm `Principal` trong policy, không lồng group vào group |
| **Role**      | Danh tính **không có mật khẩu hay key cố định**, ai được tin thì assume để nhận key tạm thời | Dùng cho dịch vụ AWS, truy cập khác account, SSO                                                                        |
| **Policy**    | Văn bản JSON mô tả quyền                                                                     | Không gắn policy thì không có quyền gì                                                                                  |


---

## 3. Đọc một policy

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadUploads",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::my-app/uploads/*",
      "Condition": {
        "IpAddress": { "aws:SourceIp": "203.0.113.0/24" }
      }
    }
  ]
}
```

Đọc thành câu: **Cho phép** (`Effect`) **đọc và ghi object** (`Action`) **trong thư mục `uploads/` của bucket `my-app`** (`Resource`) **nếu request đến từ dải IP văn phòng** (`Condition`).

```mermaid
flowchart LR
    S["Statement"] --> E["Effect<br/>Allow hoặc Deny"]
    S --> A["Action<br/>làm gì: dịch vụ:API<br/>s3:GetObject"]
    S --> RS["Resource<br/>trên cái gì: ARN"]
    S --> C["Condition (tuỳ chọn)<br/>khi nào"]
    S --> P["Principal<br/>ai (chỉ có trong<br/>resource-based policy)"]
```


| Trường      | Ý nghĩa                     | Lưu ý                                                                                        |
| ----------- | --------------------------- | -------------------------------------------------------------------------------------------- |
| `Version`   | Phiên bản ngôn ngữ policy   | Luôn ghi `2012-10-17`. Đây không phải ngày bạn viết                                          |
| `Sid`       | Tên tuỳ ý của statement     | Không bắt buộc, giúp đọc dễ hơn                                                              |
| `Effect`    | `Allow` hoặc `Deny`         |                                                                                              |
| `Action`    | Tên API, dạng `dịch vụ:Tên` | Dùng được `*`: `s3:Get*`, `s3:*`                                                             |
| `Resource`  | ARN tài nguyên              | Phải **khớp đúng loại**: `s3:ListBucket` áp lên ARN bucket, `s3:GetObject` áp lên ARN object |
| `Condition` | Điều kiện thêm              | Ví dụ IP, có MFA chưa, tag, prefix                                                           |
| `Principal` | Ai                          | **Chỉ** xuất hiện trong resource-based policy và trust policy                                |


Bẫy kinh điển của S3, bạn sẽ làm thử ở lab phần 2:

```text
arn:aws:s3:::my-app      bucket  ->  s3:ListBucket
arn:aws:s3:::my-app/*    object  ->  s3:GetObject, s3:PutObject, s3:DeleteObject
```

## 4. Các loại policy

```mermaid
flowchart TB
    subgraph IDP["Identity-based: gắn vào user, group, role"]
        direction LR
        AM["AWS managed<br/>AWS viết sẵn<br/>AmazonS3ReadOnlyAccess"]
        CM["Customer managed<br/>bạn viết, dùng chung<br/>được nhiều nơi"]
        IN["Inline<br/>viết riêng, sống chết<br/>cùng một danh tính"]
    end
    subgraph RBP["Resource-based: gắn vào tài nguyên"]
        direction LR
        BP["Bucket policy (S3)"]
        QP["Queue policy (SQS)"]
        LP["Lambda resource policy"]
        TP["Trust policy (role)"]
    end
    subgraph GUARD["Rào chắn: chỉ giới hạn, không tự cấp quyền"]
        direction LR
        SCP["SCP<br/>(Organizations)"]
        PB["Permissions boundary"]
        SP["Session policy"]
    end
    IDP ~~~ RBP ~~~ GUARD
```


| Loại                                  | Trả lời câu hỏi                      | Có `Principal`?                                 |
| ------------------------------------- | ------------------------------------ | ----------------------------------------------- |
| **Identity-based**                    | "Người này được làm gì?"             | Không, vì principal chính là danh tính được gắn |
| **Resource-based**                    | "Ai được làm gì với tài nguyên này?" | Có                                              |
| **Rào chắn** (SCP, boundary, session) | "Tối đa được làm tới đâu?"           | Không cấp quyền: chỉ cắt bớt                    |


**Managed hay inline?** 

- Ưu tiên **customer managed**: dùng lại được, có phiên bản, sửa một chỗ áp dụng mọi nơi. 
- Inline chỉ dùng khi **policy** chắc chắn chỉ thuộc về một danh tính. 
- AWS managed tiện để bắt đầu nhưng thường rộng hơn mức cần.

---

## 5. AWS quyết định thế nào

Ba quy tắc nền tảng:

1. **Mặc định là từ chối** (implicit deny). Không có `Allow` nào thì không được làm.
2. **`Allow` mở quyền.**
3. `Deny` **rõ ràng thắng tất cả** (`explicit deny`). Có một `Deny` khớp thì bao nhiêu `Allow` cũng vô nghĩa.

```mermaid
flowchart TB
    START["Request"] --> D{"Có Deny nào khớp?<br/>(trong bất kỳ policy nào)"}
    D -->|Có| X1["TỪ CHỐI<br/>explicit deny"]
    D -->|Không| G{"Rào chắn (SCP, boundary,<br/>session policy) có cho phép?"}
    G -->|Không| X2["TỪ CHỐI"]
    G -->|Có hoặc không áp dụng| A{"Có Allow nào khớp?<br/>identity-based hoặc resource-based"}
    A -->|Không| X3["TỪ CHỐI<br/>implicit deny"]
    A -->|Có| OK["CHO PHÉP"]
```

### Cùng account và khác account

```mermaid
flowchart LR
    subgraph SAME["Cùng account"]
        direction TB
        S1["Identity policy Allow"] --> SOR(("HOẶC"))
        S2["Resource policy Allow"] --> SOR
        SOR --> SOK["Đủ"]
    end
    subgraph CROSS["Khác account"]
        direction TB
        C1["Identity policy Allow<br/>(account người gọi)"] --> CAND(("VÀ"))
        C2["Resource policy Allow<br/>(account chủ tài nguyên)"] --> CAND
        CAND --> COK["Mới đủ"]
    end
    SAME ~~~ CROSS
```

- **Cùng account**: chỉ cần **một** bên cho phép (với đa số dịch vụ).
- **Khác account**: cần **cả hai** bên cho phép. Chủ nhà A cho người của mình đi, chủ nhà B mở cửa đón (bài 0, mục 6).

Ngoại lệ hay gặp: KMS key và trust policy của role có luật riêng (khoá KMS bắt buộc key policy cho phép).

---

## 6. Role: đeo thẻ khách

Một role có **hai policy**, trả lời hai câu hỏi khác nhau:

```mermaid
flowchart LR
    subgraph ROLE["Role: s3-reader"]
        direction TB
        TRUST["Trust policy<br/>AI được assume role này?<br/>Principal: user bob, dịch vụ lambda..."]
        PERM["Permission policy<br/>Assume xong được LÀM GÌ?<br/>s3:GetObject trên bucket X"]
    end
    BOB["bob"] -->|"sts:AssumeRole"| TRUST
    TRUST -->|"khớp"| KEY["Key tạm thời<br/>mang quyền của role"]
    PERM -.-> KEY
```

Luồng assume role:

```mermaid
sequenceDiagram
    participant Bob as bob (key dài hạn)
    participant STS as AWS STS
    participant S3 as Amazon S3
    Bob->>STS: AssumeRole(role s3-reader, session "bob1")
    Note over STS: Trust policy có tin bob không?<br/>Identity policy của bob có cho sts:AssumeRole không (nếu cần)?
    STS-->>Bob: Key tạm thời ASIA... (mặc định 1 giờ)
    Bob->>S3: GetObject bằng key tạm thời
    Note over S3: IAM kiểm tra permission policy của ROLE,<br/>không phải của bob
    S3-->>Bob: Dữ liệu
```

Khi đã assume role, bạn **chỉ có quyền của role**, quyền cũ của bob không cộng thêm vào.

### Ai assume role


| Principal trong trust policy                  | Dùng khi                                                     |
| --------------------------------------------- | ------------------------------------------------------------ |
| `"Service": "lambda.amazonaws.com"`           | **Execution role** của Lambda: quyền của code trong function |
| `"Service": "ec2.amazonaws.com"`              | Role cho máy EC2, gắn qua **instance profile**               |
| `"AWS": "arn:aws:iam::222222222222:root"`     | Cho account khác (account đó tự chia quyền cho người của họ) |
| `"AWS": "arn:aws:iam::111111111111:user/bob"` | Cho một user cụ thể                                          |
| `"Federated": ...`                            | Đăng nhập qua SSO, GitHub Actions (OIDC), Cognito            |


### Hai câu hỏi khác nhau với Lambda

Đề thi rất hay trộn hai thứ này:

```mermaid
flowchart LR
    CALLER["API Gateway, S3, user khác"] -->|"Ai được GỌI function?<br/>resource-based policy của Lambda"| FN["Lambda function"]
    FN -->|"Function được LÀM GÌ?<br/>execution role"| DB["DynamoDB, S3..."]
```

---

## 7. Condition và biến

Condition làm policy linh hoạt hơn. Vài mẫu hay gặp:


| Mục đích                         | Condition                                                              |
| -------------------------------- | ---------------------------------------------------------------------- |
| Chỉ từ IP văn phòng              | `"IpAddress": {"aws:SourceIp": "203.0.113.0/24"}`                      |
| Bắt buộc đã xác thực MFA         | `"Bool": {"aws:MultiFactorAuthPresent": "true"}`                       |
| Chỉ liệt kê trong một thư mục S3 | `"StringLike": {"s3:prefix": "public/*"}`                              |
| Chỉ ở region cho phép            | `"StringEquals": {"aws:RequestedRegion": "ap-southeast-1"}`            |
| Bắt buộc dùng HTTPS              | `"Bool": {"aws:SecureTransport": "false"}` kèm `Deny`                  |
| Theo tag (ABAC)                  | `"StringEquals": {"aws:ResourceTag/team": "${aws:PrincipalTag/team}"}` |


**Biến policy** cho phép viết một policy dùng chung cho nhiều người:

```json
"Resource": "arn:aws:s3:::home/${aws:username}/*"
```

bob chỉ thấy `home/bob/`, carol chỉ thấy `home/carol/`, mà chỉ cần một policy.

---

## 8. Best practice


| Nên                                                                               | Vì sao                                                                   |
| --------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| **Least privilege**: bắt đầu từ ít quyền, thêm dần khi cần                        | Lộ key hoặc code lỗi thì thiệt hại nhỏ                                   |
| Ưu tiên **role và key tạm thời** thay cho user có key dài hạn                     | Không có gì để lộ lâu dài                                                |
| Gán quyền cho **group** hoặc **role**, không gắn trực tiếp từng user              | Dễ quản lý khi người vào, người ra                                       |
| Dùng **customer managed policy** thay cho inline                                  | Dùng lại, có phiên bản, sửa một nơi                                      |
| Ghi `Resource` cụ thể, hạn chế `"*"`                                              | `"Action": "s3:*", "Resource": "*"` là cho toàn quyền mọi bucket         |
| Dùng `Deny` rõ ràng cho điều **tuyệt đối cấm**                                    | Không ai vô tình `Allow` đè lên được                                     |
| Kiểm tra policy trước khi dùng: **IAM Policy Simulator**, **IAM Access Analyzer** | IAM **không** báo lỗi khi bạn gõ sai tên action, policy sai vẫn được lưu |
| Mỗi app một role riêng                                                            | Một app bị hack không kéo theo app khác                                  |
| Rà soát quyền không dùng (Access Analyzer, "last accessed")                       | Quyền thừa là rủi ro                                                     |


Áp dụng các quy tắc trên cho cả một công ty (nhiều account, Identity Center, CI/CD, SCP): xem [COMPANY-DESIGN.md](COMPANY-DESIGN.md).

---

## 9. Bẫy hay gặp và góc thi DVA-C03

- **`AccessDenied` khi đọc object** dù đã có `s3:GetObject`: ARN viết `arn:aws:s3:::bucket` thay vì `arn:aws:s3:::bucket/*`.
- **Lambda không ghi được DynamoDB**: thiếu quyền trong **execution role**, không phải trong policy của user deploy.
- **API Gateway hoặc S3 không gọi được Lambda**: thiếu **resource-based policy** trên function (`lambda add-permission`).
- **Đã cho quyền mà vẫn bị chặn**: tìm `Deny` ở nơi khác (SCP, permissions boundary, bucket policy).
- **Lỗi có thông báo mã hoá** (`Encoded authorization failure message`): giải mã bằng `aws sts decode-authorization-message`.
- Đề có đáp án "gắn `AdministratorAccess`" hoặc `"Action": "*"` để sửa lỗi quyền: gần như luôn sai, vi phạm least privilege.
- Group không thể là `Principal` trong resource-based policy.

---

## 10. Tự kiểm tra

1. bob có policy `Allow s3:*` trên mọi tài nguyên, và một policy khác `Deny s3:DeleteObject` trên `arn:aws:s3:::data/*`. bob xoá được `data/a.txt` không?
2. carol không có policy nào. Bucket `reports` (cùng account) có bucket policy `Allow` carol `s3:GetObject`. carol đọc được không? Nếu carol ở account khác thì sao?
3. Policy `Allow s3:ListBucket` với `Resource: arn:aws:s3:::logs/*`. Vì sao `aws s3 ls s3://logs/` vẫn bị từ chối?
4. Code trong Lambda cần đọc SQS queue. Quyền đặt ở đâu? Còn API Gateway cần gọi Lambda thì quyền đặt ở đâu?
5. bob (quyền admin) assume role `s3-reader` (chỉ có quyền đọc S3). Với key tạm thời đó, bob tạo được bucket không?
6. Role `app-role` có trust policy chỉ tin `lambda.amazonaws.com`. bob (quyền admin) chạy `aws sts assume-role` vào role này. Kết quả?

<details class="orca-details" open>
<summary>Đáp án</summary>

1. **Không.** Explicit deny thắng mọi Allow.
2. **Đọc được.** Cùng account thì một bên Allow (ở đây là bucket policy) là đủ. Khác account: **không**, vì account của carol cũng phải cho carol quyền `s3:GetObject`.
3. `s3:ListBucket` áp lên **bucket** (`arn:aws:s3:::logs`), không phải object (`logs/*`).
4. Đọc SQS: **execution role** của Lambda. API Gateway gọi Lambda: **resource-based policy** của function.
5. **Không.** Sau khi assume, bob chỉ mang quyền của role, quyền admin cũ không cộng thêm.
6. **`AccessDenied`.** Trust policy quyết định ai được vào role. bob không có trong đó, quyền admin của bob không thay thế được trust policy.

</details>