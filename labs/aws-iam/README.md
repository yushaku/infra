# aws-iam: ai được làm gì, trên tài nguyên nào

## Goal

Bài 1 trả lời câu "bạn là ai" (xác thực). Bài này trả lời câu "bạn **được làm gì**" (phân quyền). Học xong bạn sẽ:

- Đọc và viết được policy JSON, phân biệt policy gắn vào người với policy gắn vào tài nguyên.
- Giải thích được vì sao một request bị `AccessDenied`, dựa trên quy tắc Deny, Allow và mặc định từ chối.
- Tạo role, viết trust policy, assume role và dùng key tạm thời, bằng cả CLI lẫn code.

Skill DVA-C03: **2.1.2** (kiểm soát truy cập, security token), **2.1.6** (định nghĩa quyền cho principal và tài nguyên), **2.1.7** (assume role).

## Prerequisites

Làm xong `aws-basics`. Chạy từ thư mục `labs/aws-iam`:

```bash
../../emulators/aws/emulator.sh start
source ../../emulators/aws/env.sh
pnpm install
sh setup.sh
export AWS_SHARED_CREDENTIALS_FILE=$PWD/.lab/credentials AWS_CONFIG_FILE=$PWD/.lab/config
```

`setup.sh` tạo bucket `iam-lab` gồm 4 object (`public/readme.txt`, `users/bob/notes.txt`, `users/carol/notes.txt`, `secret/plan.txt`), 2 user `bob` và `carol`, và 3 profile chỉ dùng cho bài này:

| Profile | Là ai | Dùng để |
| --- | --- | --- |
| `default` | Admin của emulator | Bạn đóng vai **người quản trị**, gắn quyền cho bob |
| `bob` | IAM user `bob`, ban đầu không có quyền gì | Bạn đóng vai **bob** để thử quyền vừa gắn |
| `reader` | bob assume role `s3-reader` | Dùng ở phần 7 |

Quy ước trong bài: lệnh **không có** `--profile` là admin đang cấu hình, lệnh có `--profile bob` là bob đang thử.

> **Emulator có chặn quyền thật không?** Có. Mình đã kiểm tra: user không có policy gọi S3 hay SQS đều bị `AccessDenied`, kèm lý do giống AWS thật. Chỉ có một chỗ khác AWS, được ghi rõ ở phần 6.

## Run

### Phần 1: Mặc định là từ chối

Các khái niệm cần nắm:

| Khái niệm | Là gì | Ví dụ |
| --- | --- | --- |
| **Principal** | Thực thể gọi API | User `bob`, role `s3-reader`, dịch vụ `lambda.amazonaws.com` |
| **Identity-based policy** | Gắn vào user hoặc role, nói "người này được làm gì" | "bob được đọc object trong `iam-lab`" |
| **Resource-based policy** | Gắn vào tài nguyên, nói "ai được làm gì với tôi" | Bucket policy, trust policy của role, SQS queue policy |

Quy tắc quan trọng nhất của IAM: **không có gì được cho phép thì bị từ chối**. Một user mới tạo không làm được gì cả.

```bash
aws sts get-caller-identity --profile bob --query Arn --output text
# arn:aws:iam::000000000000:user/bob          xác thực được: AWS biết bob là ai

aws s3 cp s3://iam-lab/public/readme.txt - --profile bob
# download failed: ... An error occurred (403) when calling the HeadObject operation: Forbidden
```

Xác thực thành công nhưng phân quyền thất bại. Đây là khác biệt giữa bài 1 và bài 2.

Để ý lỗi chỉ ghi `403 Forbidden`, không có lý do. Nguyên nhân: `aws s3 cp` gọi `HeadObject` trước, mà response của HEAD không có body để chứa thông báo lỗi. Muốn biết lý do, hãy gọi API cấp thấp `s3api`:

```bash
aws s3api get-object --bucket iam-lab --key public/readme.txt /dev/stdout --profile bob
# AccessDenied ... User: arn:aws:iam::000000000000:user/bob is not authorized to perform:
# s3:GetObject on resource: "arn:aws:s3:::iam-lab/public/readme.txt"
# because no identity-based policy allows the s3:GetObject action
```

Mẹo debug: lệnh cấp cao (`aws s3 ...`) báo lỗi mơ hồ thì thử lại bằng lệnh cấp thấp (`aws s3api ...`).

### Phần 2: Cấu trúc policy, bucket và object

Mở `policies/read-objects.json`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::iam-lab/*"
    }
  ]
}
```

| Trường | Ý nghĩa |
| --- | --- |
| `Version` | Luôn là `"2012-10-17"`, đây là phiên bản ngôn ngữ policy chứ không phải ngày của bạn |
| `Effect` | `Allow` hoặc `Deny` |
| `Action` | Tên API dạng `dịch-vụ:Thao-tác`, có thể dùng `*` |
| `Resource` | ARN của tài nguyên bị tác động |
| `Condition` | Tuỳ chọn, điều kiện thêm (phần 4) |

Gắn cho bob dưới dạng **inline policy** (policy viết riêng, gắn trực tiếp vào một user):

```bash
aws iam put-user-policy --user-name bob --policy-name read-objects \
  --policy-document file://policies/read-objects.json

aws s3 cp s3://iam-lab/public/readme.txt - --profile bob
# content of public/readme.txt

aws s3 ls s3://iam-lab/ --profile bob
# AccessDenied ... not authorized to perform: s3:ListBucket on resource: "arn:aws:s3:::iam-lab"
```

Đọc được object nhưng không liệt kê được bucket. Lý do: **liệt kê là thao tác trên bucket** (`arn:aws:s3:::iam-lab`), còn **đọc là thao tác trên object** (`arn:aws:s3:::iam-lab/*`). Hai ARN khác nhau thì cần hai câu lệnh cho phép khác nhau:

```bash
aws iam put-user-policy --user-name bob --policy-name list-bucket \
  --policy-document file://policies/list-bucket.json

aws s3 ls s3://iam-lab/ --profile bob
#                            PRE public/
#                            PRE secret/
#                            PRE users/
```

Đây là lỗi viết policy phổ biến nhất khi làm với S3, và đề thi rất hay hỏi.

### Phần 3: Deny luôn thắng

Gắn thêm 2 policy: một cái cho phép **mọi** thao tác S3, một cái cấm đọc `secret/`:

```bash
aws iam put-user-policy --user-name bob --policy-name s3-all --policy-document file://policies/s3-all.json
aws iam put-user-policy --user-name bob --policy-name deny-secret --policy-document file://policies/deny-secret.json

aws s3api get-object --bucket iam-lab --key secret/plan.txt /dev/stdout --profile bob
# AccessDenied ... with an explicit deny in an identity-based policy
```

Cách AWS quyết định, áp dụng cho **mọi** request:

1. Có câu `Deny` nào khớp không? Có thì **từ chối**, dừng ở đây (explicit deny).
2. Có câu `Allow` nào khớp không? Có thì **cho phép**.
3. Không có gì khớp thì **từ chối** (implicit deny, mặc định).

Không thể "Allow mạnh hơn" để thắng một `Deny`. Đó là lý do các tổ chức dùng `Deny` làm rào chắn cho những thứ tuyệt đối không được phép.

Kiểm tra quyền mà không cần gọi thật, bằng **policy simulator**:

```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::000000000000:user/bob \
  --action-names s3:GetObject s3:DeleteObject \
  --resource-arns arn:aws:s3:::iam-lab/secret/plan.txt \
  --query "EvaluationResults[].[EvalActionName,EvalDecision]" --output text
# s3:GetObject     explicitDeny
# s3:DeleteObject  allowed
```

Thấy lỗ hổng chưa? bob không **đọc** được `secret/plan.txt` nhưng lại **xoá** được, vì `deny-secret.json` chỉ cấm `GetObject`. Simulator giúp bạn tìm những lỗ như thế trước khi chúng thành sự cố.

Dọn để sang phần sau:

```bash
for p in read-objects list-bucket s3-all deny-secret; do
  aws iam delete-user-policy --user-name bob --policy-name $p
done
```

### Phần 4: Condition, mỗi người một thư mục

Yêu cầu: bob chỉ được liệt kê thư mục của chính mình, `users/bob/`. Xem `policies/home-prefix.json`:

```json
"Action": "s3:ListBucket",
"Resource": "arn:aws:s3:::iam-lab",
"Condition": { "StringLike": { "s3:prefix": "users/bob/*" } }
```

```bash
aws iam put-user-policy --user-name bob --policy-name home-prefix --policy-document file://policies/home-prefix.json

aws s3 ls s3://iam-lab/users/bob/ --profile bob      # notes.txt
aws s3 ls s3://iam-lab/users/carol/ --profile bob    # AccessDenied
aws s3 ls s3://iam-lab/ --profile bob                # AccessDenied (prefix rỗng không khớp)

aws iam delete-user-policy --user-name bob --policy-name home-prefix
```

`Condition` cho phép phân quyền chi tiết theo ngữ cảnh: prefix, IP, có MFA hay không (`aws:MultiFactorAuthPresent`), có dùng HTTPS không (`aws:SecureTransport`), tag của tài nguyên.

### Phần 5: Resource-based policy

Lúc này bob không còn identity policy nào. Thay vì gắn quyền vào bob, ta gắn vào **bucket**. Xem `policies/bucket-policy.json`, nó có thêm trường `Principal` để nói **ai** được phép:

```json
"Principal": { "AWS": "arn:aws:iam::000000000000:user/bob" },
"Action": "s3:ListBucket",
"Resource": "arn:aws:s3:::iam-lab"
```

```bash
aws s3api put-bucket-policy --bucket iam-lab --policy file://policies/bucket-policy.json
aws s3 ls s3://iam-lab/ --profile bob        # PRE public/ PRE secret/ PRE users/
aws s3api delete-bucket-policy --bucket iam-lab
```

Quy tắc kết hợp:

- **Cùng account**: chỉ cần **một trong hai** (identity policy **hoặc** resource policy) cho phép, và không có Deny nào.
- **Khác account**: cần **cả hai**. Account sở hữu tài nguyên phải cho phép qua resource policy, account của người gọi cũng phải cho phép qua identity policy. Hai account là hai chủ nhà, cả hai đều phải đồng ý.

### Phần 6: Role và trust policy

**Role** là một danh tính không có mật khẩu hay key cố định. Ai được phép thì **assume** role để nhận key tạm thời. Một role có 2 loại policy:

| | Trả lời câu hỏi | Ví dụ |
| --- | --- | --- |
| **Trust policy** | **Ai** được assume role này? | "user bob", "dịch vụ Lambda" |
| **Permission policy** | Assume xong thì **được làm gì**? | `AmazonS3ReadOnlyAccess` |

Thử 1: trust policy trỏ tới một user không tồn tại:

```bash
aws iam create-role --role-name s3-reader --assume-role-policy-document file://policies/trust-ghost.json
# MalformedPolicyDocument: Invalid principal in policy: "AWS":"arn:aws:iam::000000000000:user/ghost"
```

AWS kiểm tra principal có tồn tại ngay lúc bạn lưu policy.

Thử 2: role chỉ tin carol, còn bob tự cấp cho mình quyền `sts:AssumeRole`:

```bash
aws iam create-role --role-name s3-reader --assume-role-policy-document file://policies/trust-carol.json
aws iam attach-role-policy --role-name s3-reader \
  --policy-arn arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess
aws iam put-user-policy --user-name bob --policy-name allow-assume-reader \
  --policy-document file://policies/allow-assume-reader.json

aws sts assume-role --role-arn arn:aws:iam::000000000000:role/s3-reader --role-session-name bob1 --profile bob
# AccessDenied ... not authorized to perform: sts:AssumeRole on resource: arn:aws:iam::000000000000:role/s3-reader
```

bob "muốn" vào, nhưng role không tin bob. Trust policy là ổ khoá ở phía role, và chỉ chủ của role mới sửa được.

`AmazonS3ReadOnlyAccess` là một **AWS managed policy**: policy do AWS viết sẵn, dùng chung, gắn bằng ARN (`attach-...-policy`). Khác với inline policy (`put-...-policy`), vốn chỉ thuộc về một user hoặc role.

Thử 3: đổi trust sang bob, và **gỡ** quyền `sts:AssumeRole` khỏi bob:

```bash
aws iam update-assume-role-policy --role-name s3-reader --policy-document file://policies/trust-bob.json
aws iam delete-user-policy --user-name bob --policy-name allow-assume-reader

aws sts assume-role --role-arn arn:aws:iam::000000000000:role/s3-reader --role-session-name bob1 --profile bob
```

```json
{
  "Credentials": {
    "AccessKeyId": "EMULATORASZKBOIOMBBD",
    "SecretAccessKey": "...",
    "SessionToken": "...",
    "Expiration": "2026-12-09T08:00:11+00:00"
  },
  "AssumedRoleUser": {
    "AssumedRoleId": "AROABGXEQES5NRCCJJWAN:bob1",
    "Arn": "arn:aws:sts::000000000000:assumed-role/s3-reader/bob1"
  }
}
```

Thành công, dù bob không có quyền `sts:AssumeRole`. Quy tắc trong **cùng account**:

| Trust policy ghi | bob cần thêm `sts:AssumeRole` trong identity policy? |
| --- | --- |
| Đích danh `arn:...:user/bob` | **Không**, trust policy đã đủ |
| Cả account `arn:...:root` | **Có**, account chỉ "uỷ quyền" cho IAM của mình quyết định |
| Account khác | **Có**, luôn cần cả hai phía |

> **Điểm emulator khác AWS thật**: với trust `:root`, emulator vẫn cho assume khi bob **không** có `sts:AssumeRole`. AWS thật sẽ từ chối (xem [blog bảo mật của AWS](https://aws.amazon.com/blogs/security/how-to-use-trust-policies-with-iam-roles/)). Khi thi, hãy theo quy tắc của AWS thật trong bảng trên.

Để ý ARN của danh tính mới: `arn:aws:sts::...:assumed-role/s3-reader/bob1`. Trong log (CloudTrail), mọi thao tác sẽ hiện tên role **và** tên session `bob1`, nên vẫn biết ai đã làm gì.

### Phần 7: Profile tự assume role

Gõ `assume-role` rồi copy 3 giá trị vào biến môi trường rất mệt. CLI làm hộ nếu profile có `role_arn` và `source_profile`. Xem `.lab/config`:

```ini
[profile reader]
role_arn = arn:aws:iam::000000000000:role/s3-reader
source_profile = bob
```

```bash
aws sts get-caller-identity --profile reader --query Arn --output text
# arn:aws:sts::000000000000:assumed-role/s3-reader/bob-cli-...

aws s3 ls s3://iam-lab/ --profile reader                  # đọc được
echo x | aws s3 cp - s3://iam-lab/hack.txt --profile reader
# AccessDenied ... assumed-role/s3-reader/... is not authorized to perform: s3:PutObject
```

CLI dùng key của bob để gọi `AssumeRole`, rồi **cache** key tạm thời trong `~/.aws/cli/cache/` cho tới khi hết hạn. Đây là cách làm chuẩn khi dev cần vào account khác: chỉ cần thêm `--profile prod-readonly`.

> **Cái bẫy cache**: nếu restart emulator, key trong cache vẫn còn nhưng emulator mới không nhận ra, nên báo `InvalidClientTokenId`. Vì vậy `setup.sh` gắn thời gian vào `role_session_name`, để mỗi lần setup sinh một cache mới.

Thời hạn của key tạm thời:

```bash
aws sts assume-role --role-arn arn:aws:iam::000000000000:role/s3-reader \
  --role-session-name long --duration-seconds 7200 --profile bob
# ValidationError: The requested DurationSeconds exceeds the MaxSessionDuration set for this role.
```

Mặc định role chỉ cho tối đa 1 giờ (`MaxSessionDuration = 3600`). Chủ role có thể nâng lên tối đa 12 giờ bằng `aws iam update-role --max-session-duration 43200`. Riêng **role chaining** (đang ở trong một role rồi assume tiếp role khác) luôn bị giới hạn 1 giờ.

### Phần 8: Assume role bằng code

`assume.mjs` làm đúng các bước trên bằng SDK:

```bash
AWS_PROFILE=bob node assume.mjs
```

```text
before  : arn:aws:iam::000000000000:user/bob
expires : 2026-12-09T07:15:14.000Z
after   : arn:aws:sts::000000000000:assumed-role/s3-reader/bob-node
list    : public/readme.txt, secret/plan.txt, users/bob/notes.txt, users/carol/notes.txt
put     : AccessDenied
```

Trong code, phải truyền **đủ 3 phần** `accessKeyId`, `secretAccessKey`, `sessionToken`. Bài tập: xoá dòng `sessionToken` rồi chạy lại, đoán trước xem sẽ ra mã lỗi gì (gợi ý: bài 1).

Trong thực tế, bạn hiếm khi phải tự viết đoạn này. Lambda, ECS, EC2 tự assume execution role hoặc task role cho bạn, và SDK lấy key qua chuỗi credentials. Nhưng hiểu đoạn code này là hiểu chuyện gì xảy ra bên dưới.

### Phần 9: IAM không bắt lỗi chính tả

```bash
aws iam put-user-policy --user-name bob --policy-name typo --policy-document file://policies/typo.json && echo accepted
# accepted
```

`policies/typo.json` ghi `s3:GetObjects` (thừa chữ `s`). Không có API nào tên như vậy, nhưng IAM vẫn lưu, và policy đó không cho phép gì cả. Hậu quả: bạn tưởng đã cấp quyền mà app vẫn `AccessDenied`. Trên AWS thật, dùng **IAM Access Analyzer** (`aws accessanalyzer validate-policy`) hoặc trình soạn policy trên Console để bắt lỗi này. Emulator hiện không trả về cảnh báo nào cho trường hợp này.

## Clean up

```bash
sh cleanup.sh
unset AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE
source ../../emulators/aws/env.sh
```

## Câu hỏi kiểu đề thi

**1.** (2.1.6) User có 2 policy: một cho phép `s3:*` trên `*`, một `Deny` `s3:DeleteObject` trên `arn:aws:s3:::app-logs/*`. Admin thêm policy thứ ba cho phép `s3:DeleteObject` trên `arn:aws:s3:::app-logs/*`. User xoá được `app-logs/2026/a.log` không?

<details><summary>Đáp án</summary>

**Không.** Explicit deny luôn thắng, thêm bao nhiêu Allow cũng vậy. Muốn cho xoá thì phải sửa hoặc gỡ câu Deny.
</details>

**2.** (2.1.6) Policy chỉ có `"Action": "s3:ListBucket", "Resource": "arn:aws:s3:::media/*"`. App gọi `ListObjectsV2` trên bucket `media` và bị `AccessDenied`. Sửa thế nào?

<details><summary>Đáp án</summary>

Đổi `Resource` thành `arn:aws:s3:::media` (không có `/*`). `ListBucket` là thao tác trên **bucket**, còn `media/*` là ARN của các **object**, nên câu Allow không bao giờ khớp.
</details>

**3.** (2.1.7) Dev ở account A (`111111111111`) cần đọc bảng DynamoDB ở account B (`222222222222`). Cách làm đúng? (Chọn 2)

A. Tạo IAM user trong account B rồi gửi access key cho dev  
B. Trong account B, tạo role có quyền đọc DynamoDB, trust policy cho phép principal từ account A  
C. Trong account A, cho dev quyền `sts:AssumeRole` trên ARN của role ở account B  
D. Thêm resource-based policy cho bảng DynamoDB, ghi principal là account A, và không cần gì thêm  
E. Copy bảng sang account A

<details><summary>Đáp án</summary>

**B, C.** Khác account thì cả hai phía phải đồng ý: B tin A (trust policy), A cho dev quyền assume (identity policy). A dùng key dài hạn và tạo thêm user cần quản lý. D thiếu vế identity policy ở account A. E không giải quyết bài toán phân quyền.
</details>

**4.** (2.1.2) Lambda cần gửi message vào SQS queue `orders`. Cấu hình nào đúng nhất?

A. Tạo IAM user có quyền `sqs:SendMessage`, đưa key vào biến môi trường của Lambda  
B. Execution role của Lambda có trust policy cho `lambda.amazonaws.com` và permission policy cho phép `sqs:SendMessage` trên ARN của queue `orders`  
C. Execution role có `AdministratorAccess`  
D. Gắn quyền `sqs:*` trên `*` vào execution role

<details><summary>Đáp án</summary>

**B.** Trust policy để Lambda assume được role, permission policy giới hạn đúng một action trên đúng một queue (least privilege). A không làm được vì Lambda khoá các biến `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (xem bài 1), và dù sao cũng là key dài hạn. C và D cấp quá nhiều quyền.
</details>

**5.** (2.1.7) Script ETL chạy 3 giờ, dùng `aws sts assume-role --duration-seconds 10800` và nhận `ValidationError: The requested DurationSeconds exceeds the MaxSessionDuration`. Sửa thế nào?

<details><summary>Đáp án</summary>

Nâng `MaxSessionDuration` của role, ví dụ `aws iam update-role --role-name etl --max-session-duration 14400` (tối đa 43200 giây, tức 12 giờ). Mặc định là 3600. Lưu ý: nếu script đang **ở trong một role** rồi mới assume role này (role chaining) thì vẫn bị giới hạn 1 giờ. Khi đó cách đúng là để SDK tự làm mới key, hoặc chạy script trên dịch vụ có role riêng.
</details>

## Tóm tắt

- Mặc định từ chối. Deny thắng Allow. Không có Allow khớp thì từ chối.
- Identity policy gắn vào người, resource policy gắn vào tài nguyên. Cùng account: một trong hai cho phép là đủ. Khác account: cần cả hai.
- `ListBucket` dùng ARN của bucket, `GetObject` và `PutObject` dùng ARN của object (`bucket/*`).
- Role = trust policy (ai được vào) + permission policy (vào rồi làm gì). Key tạm thời gồm 3 phần, có hạn, mặc định 1 giờ.
- Debug: dùng `s3api` để xem lý do lỗi, `simulate-principal-policy` để kiểm tra trước, Access Analyzer để bắt lỗi chính tả trong policy.
