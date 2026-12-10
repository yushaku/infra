# IAM cho một công ty: thiết kế và best practice

Đọc sau [THEORY.md](THEORY.md). Bài này áp các khái niệm IAM vào một công ty thật: chia account, cấp quyền cho người, cho app, cho CI/CD.

**Nguyên tắc giống nhau ở mọi công ty.** Startup 5 người hay công ty 500 người đều dùng cùng một khung. Điểm khác nhau chỉ là **làm bao nhiêu phần ngay từ đầu**. Startup nên dựng đúng khung từ ngày đầu, vì dựng lại về sau (gom key rải rác, tách account khi đã có dữ liệu prod) đắt hơn rất nhiều.

## 1. Năm trụ cột

1. **Nhiều account**, tách theo môi trường (mục 2).
2. **Một cửa đăng nhập** cho người: IAM Identity Center (mục 3).
3. **Máy dùng role**, không có key dài hạn (mục 4).
4. **Rào chắn chung** bằng SCP (mục 5).
5. **Ghi log và rà soát** định kỳ (mục 6).

## 2. Cấu trúc account

```mermaid
flowchart TB
    MGMT["Management account<br/>CHỈ dùng cho Organizations, hoá đơn, Identity Center<br/>không chạy app"]
    MGMT --> SEC["OU Security"]
    MGMT --> WL["OU Workloads"]
    MGMT --> SBX["OU Sandbox"]
    SEC --> LOG["log-archive<br/>CloudTrail của cả tổ chức,<br/>không ai được xoá"]
    SEC --> AUD["security<br/>GuardDuty, Access Analyzer"]
    WL --> DEV["dev"]
    WL --> STG["staging"]
    WL --> PROD["prod"]
    SBX --> SB["sandbox-tên-người<br/>thử nghiệm tự do, có budget"]
```

| Giai đoạn | Tối thiểu nên có |
|---|---|
| **Startup mới** | management, dev, prod. Thêm log-archive ngay khi có thể, vì nó rẻ |
| **Khi có khách hàng, có dữ liệu thật** | Thêm staging và security. Bật CloudTrail cho cả tổ chức, đổ vào log-archive |
| **Công ty lớn, nhiều team** | Mỗi team hoặc mỗi sản phẩm có bộ account dev/staging/prod riêng. Dùng **AWS Control Tower** để tự động tạo account theo mẫu |

## 3. Con người: một cửa đăng nhập

Không tạo IAM user cho người. Mọi người đăng nhập qua **IAM Identity Center**, nối với hệ thống tài khoản công ty (Google Workspace, Microsoft Entra ID, Okta) nếu có. Người nghỉ việc thì khoá **một chỗ**, mất quyền ở mọi account.

```mermaid
flowchart LR
    subgraph IDP["Danh bạ công ty"]
        G1["Group: backend"]
        G2["Group: platform"]
        G3["Group: finance"]
    end
    subgraph IC["IAM Identity Center: permission set"]
        PS1["Developer"]
        PS2["ReadOnly"]
        PS3["Admin"]
        PS4["Billing"]
    end
    subgraph ACC["Account"]
        A1["dev"]
        A2["prod"]
    end
    G1 --> PS1 --> A1
    G1 --> PS2 --> A2
    G2 --> PS3 --> A2
    G3 --> PS4
```

**Permission set** là một bộ quyền có tên, gán cho group trên từng account. 

Một ma trận khởi đầu hợp lý:

| Group | dev | staging | prod |
|---|---|---|---|
| Developer | Developer (rộng) | Developer | **ReadOnly** |
| Platform / DevOps | Admin | Admin | Admin, **có duyệt và ghi log** |
| Finance | Billing | Billing | Billing |
| Mọi người | | | Không mặc định có gì |

Quy tắc với prod:

- **Đọc là mặc định, ghi là ngoại lệ.** Thay đổi prod đi qua CI/CD, không qua tay người.
- Khi cần sửa tay (sự cố), dùng quyền **tạm thời có duyệt** (just-in-time): xin quyền, có người duyệt, tự hết hạn sau vài giờ, mọi thao tác được ghi lại.
- Có một **tài khoản khẩn cấp** (break-glass) cất kỹ, dùng khi Identity Center gặp sự cố. Mỗi lần dùng đều gửi cảnh báo.

## 4. Máy móc: role, không có key

```mermaid
flowchart TB
    subgraph AWS["Chạy trên AWS"]
        L["Lambda orders-api"] --> R1["Role orders-api-prod<br/>chỉ table orders"]
        E["ECS task worker"] --> R2["Role worker-prod<br/>chỉ queue jobs"]
    end
    subgraph OUT["Chạy ngoài AWS"]
        GH["GitHub Actions"] -->|"OIDC, không lưu key"| R3["Role deploy-prod<br/>chỉ repo và nhánh main"]
    end
    AWS ~~~ OUT
```

| Quy tắc | Ví dụ |
|---|---|
| Mỗi app, mỗi môi trường một role | `orders-api-prod` khác `orders-api-dev` |
| Role chỉ có quyền app thật sự cần | Đọc ghi bảng `orders`, không phải `dynamodb:*` |
| CI/CD dùng **OIDC** (GitHub Actions, GitLab) để assume role | Không lưu access key trong secret của CI |
| Trust policy của role CI giới hạn đúng repo và nhánh | `token.actions.githubusercontent.com:sub` = `repo:my-org/api:ref:refs/heads/main` |
| Hệ thống bên thứ ba truy cập account của bạn: dùng role có **External ID** | Tránh bị bên khác lợi dụng (confused deputy) |

```mermaid
sequenceDiagram
    participant GH as GitHub Actions
    participant OIDC as GitHub OIDC
    participant STS as AWS STS
    participant AWS as Account prod
    GH->>OIDC: Xin token cho job này
    OIDC-->>GH: Token ghi repo, nhánh, workflow
    GH->>STS: AssumeRoleWithWebIdentity(role deploy-prod, token)
    Note over STS: Trust policy: đúng repo my-org/api, nhánh main?
    STS-->>GH: Key tạm thời (hết hạn sau khi job xong)
    GH->>AWS: Deploy
```

## 5. Rào chắn chung bằng SCP

SCP đặt ở cấp OU, áp lên **mọi người kể cả admin và root** trong các account con (không áp lên management account, thêm một lý do để không chạy app ở đó). Bộ SCP khởi đầu phổ biến:

| SCP | Chặn điều gì |
|---|---|
| Cấm rời tổ chức | `organizations:LeaveOrganization` |
| Bảo vệ log | Cấm tắt hoặc xoá CloudTrail, GuardDuty, AWS Config |
| Giới hạn region | Chỉ cho dùng region công ty chọn, ví dụ `ap-southeast-1` (trừ dịch vụ toàn cầu) |
| Cấm tạo IAM user và access key | Buộc mọi người đi qua Identity Center và role |
| Bảo vệ role nền tảng | Không ai sửa được role do platform team quản lý |

Khi developer được phép **tự tạo role** cho app ở dev, gắn **permissions boundary**: role họ tạo ra không thể có quyền lớn hơn ranh giới đó.

## 6. Root, log và rà soát

| Việc | Cách làm |
|---|---|
| Root của management account | MFA phần cứng, không có access key, cất mật khẩu theo quy trình khẩn cấp |
| Root của các account con | Bật **centralized root access** trong Organizations để xoá hẳn mật khẩu root của account con |
| Log | Một **CloudTrail cho cả tổ chức**, đổ vào account log-archive, bật chống xoá |
| Phát hiện quyền mở ra ngoài | IAM Access Analyzer cho cả tổ chức |
| Dọn quyền thừa | Xem "last accessed" và finding "unused access" của Access Analyzer, rà soát định kỳ (ví dụ mỗi quý) |
| Thay đổi IAM | Viết bằng **IaC** (Terraform), thay đổi qua pull request có người review |
| Tag | Bắt buộc `team`, `env`, `app` để tính chi phí và làm ABAC |

## 7. Lộ trình cho startup

```mermaid
flowchart LR
    D1["Tuần đầu<br/>Organizations, 3 account,<br/>MFA root, Identity Center,<br/>Budgets"] --> D2["Trước khi có khách<br/>CI dùng OIDC, mỗi app một role,<br/>CloudTrail tổ chức, SCP cơ bản"]
    D2 --> D3["Khi lớn lên<br/>log-archive, security account,<br/>quyền prod có duyệt,<br/>Control Tower, rà soát định kỳ"]
```

Điều **không** nên làm dù công ty nhỏ:

- Dùng chung một account cho dev và prod.
- Chia nhau một IAM user admin, hoặc đăng nhập bằng root.
- Đặt access key dài hạn trong code, file `.env` trên server, hay secret của CI.
- Gắn `AdministratorAccess` cho role của app "cho nhanh".

---

## 8. Tự kiểm tra

1. Startup 4 người, một account AWS, mỗi người một IAM user có access key, GitHub Actions deploy bằng key của một user admin. Kể 3 thay đổi nên làm trước tiên.
2. Developer cần sửa gấp một bảng DynamoDB ở prod lúc 2 giờ sáng. Theo thiết kế ở mục 3, họ làm thế nào?
3. Vì sao không nên chạy app trong management account?
4. Một nhân viên nghỉ việc. Với thiết kế ở mục 3, cần thu hồi quyền ở bao nhiêu nơi?

<details open><summary>Đáp án</summary>

1. Ví dụ: tách thành Organizations với account dev và prod; chuyển người sang IAM Identity Center rồi xoá IAM user và access key; GitHub Actions dùng OIDC assume role deploy chỉ cho đúng repo và nhánh. Kèm theo: MFA cho root, bật Budgets và CloudTrail.
2. Xin quyền ghi **tạm thời có duyệt** (just-in-time), có người duyệt, quyền tự hết hạn, mọi thao tác được ghi CloudTrail. Sau sự cố, đưa thay đổi vào code và CI/CD.
3. SCP không áp lên management account, và account này có quyền quản lý cả tổ chức. App bị hack ở đây là nguy hiểm nhất.
4. **Một nơi**: khoá tài khoản trong danh bạ công ty hoặc Identity Center. Không có IAM user hay key dài hạn nào rải rác để sót.
</details>
