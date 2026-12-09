# aws-basics: AWS biết bạn là ai, ở đâu, gửi tới đâu

## Goal

Hiểu mỗi lệnh `aws` hoặc mỗi lần gọi SDK tự tìm ra 4 thứ như thế nào:


| Thứ cần biết | Câu hỏi                             | Ví dụ                                                                         |
| ------------ | ----------------------------------- | ----------------------------------------------------------------------------- |
| Credentials  | Ai gọi?                             | `AKIA...` + secret key (+ session token nếu là key tạm thời)                  |
| Region       | Tài nguyên nằm ở vùng nào?          | `us-east-1`, `ap-southeast-1`                                                 |
| Endpoint     | Gửi request tới địa chỉ nào?        | `https://sts.us-east-1.amazonaws.com`, hoặc emulator `https://127.0.0.1:9297` |
| Chữ ký SigV4 | Làm sao AWS tin request là của bạn? | Header `Authorization: AWS4-HMAC-SHA256 ...`                                  |


Phần lớn lỗi "chạy trên máy được, lên server thì không" đều do một trong 4 thứ này bị lấy sai nguồn.

Skill DVA-C03: **2.1.3** (cấu hình truy cập bằng code), **2.1.5** (gọi dịch vụ AWS có xác thực).

## Prerequisites

```bash
bash emulators/aws/emulator.sh start
source emulators/aws/env.sh

cd labs/aws-basics
pnpm install
aws sts get-caller-identity      # Account is 00000...
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `emulator.sh start` | Build image nếu chưa có, chạy container emulator, chờ tới khi sẵn sàng |
| `source emulators/aws/env.sh` | Trỏ CLI và SDK trong shell này sang emulator, gỡ các biến chứa key thật |
| `pnpm install` | Cài `@aws-sdk/client-sts` cho `who.mjs` |
| `aws sts get-caller-identity` | Hỏi AWS "tôi là ai". Không cần quyền gì, nên là lệnh kiểm tra credentials tốt nhất |

## Run

### Cách đọc một lệnh AWS CLI

Mọi lệnh đều theo một khuôn:

```text
aws  <dịch vụ>  <thao tác>  --<tham số> <giá trị> ...
aws  sts        get-caller-identity
aws  iam        create-user  --user-name alice
```

- **Dịch vụ**: `sts`, `iam`, `s3api`, `sqs`... Riêng `aws s3` là bộ lệnh "tiện lợi" kiểu `ls`, `cp`, còn `aws s3api` gọi thẳng từng API của S3.
- **Thao tác**: đổi sang viết hoa từng chữ là ra tên API, ví dụ `get-caller-identity` là `GetCallerIdentity`. Tra tên API này trong tài liệu AWS để biết đầy đủ.
- **Tham số riêng** của thao tác: xem bằng `aws <dịch vụ> <thao tác> help`, ví dụ `aws iam create-user help`.

Một số tham số dùng được với **mọi** lệnh:

| Tham số | Ý nghĩa |
| --- | --- |
| `--profile <tên>` | Dùng credentials và cấu hình của profile đó |
| `--region <vùng>` | Gửi request tới region đó |
| `--endpoint-url <url>` | Gửi request tới địa chỉ khác (emulator, MinIO) |
| `--query '<biểu thức>'` | Lọc output, chỉ lấy phần cần (cú pháp JMESPath) |
| `--output json\|text\|table` | Định dạng output. `text` hợp để gán vào biến shell |
| `--debug` | In toàn bộ quá trình: tìm credentials, request, response |

Cú pháp shell hay gặp trong bài:

| Cú pháp | Ý nghĩa |
| --- | --- |
| `TEN=gia_tri lenh` | Đặt biến môi trường **chỉ cho lệnh đó**, không ảnh hưởng shell |
| `export TEN=gia_tri` | Đặt biến cho **cả shell** từ giờ trở đi |
| `env -u TEN lenh` | Chạy lệnh như thể biến `TEN` **không tồn tại** |
| `source file.sh` | Chạy script **trong shell hiện tại**, để các `export` trong đó còn hiệu lực. `sh file.sh` chạy ở shell con, chạy xong là mất |
| `$(lenh)` | Thay bằng output của `lenh` |
| `a \| b` | Đưa output của `a` làm input cho `b` |
| `2>&1` | Gộp luồng lỗi vào luồng output, để `grep` thấy được cả thông báo lỗi |

### Phần 1: Credentials đến từ đâu

AWS CLI và SDK không bắt bạn khai báo key trong code. Chúng tự dò theo **credential provider chain** và dùng nguồn đầu tiên tìm thấy. 

Thứ tự của AWS CLI, rút gọn:

1. Tuỳ chọn trên dòng lệnh: `--profile`
2. Biến môi trường: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`
3. Profile trong file (`AWS_PROFILE` hoặc `default`): assume role, IAM Identity Center (SSO), `~/.aws/credentials`, `~/.aws/config`
4. Credentials của container (ECS task role)
5. Credentials của máy EC2 (instance profile, lấy qua IMDS)

Hiểu đơn giản: càng gần lệnh bạn gõ thì càng được ưu tiên. Bước 4 và 5 là lý do code chạy trên ECS hoặc EC2 không cần key: dịch vụ tự cấp key tạm thời từ IAM role. `Lambda` cũng vậy, key của execution role được đặt sẵn vào biến môi trường của hàm.

Lệnh quan trọng nhất của bài: `aws configure list` cho biết mỗi giá trị lấy từ đâu.

```bash
aws configure list
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `configure list` | Không gọi AWS. Chỉ in ra profile, key, region mà CLI **sẽ dùng**, kèm nguồn (cột `TYPE`, `LOCATION`) |

```text
NAME       : VALUE                    : TYPE                    : LOCATION
profile    : <not set>                : None                    : None
access_key : ****************9275     : shared-credentials-file :
secret_key : ****************EA3F     : shared-credentials-file :
region     : us-east-1                : env                     : ['AWS_REGION', 'AWS_DEFAULT_REGION']
```

Đọc như sau: key lấy từ file credentials (do `env.sh` trỏ `AWS_SHARED_CREDENTIALS_FILE` sang file của emulator), region lấy từ biến môi trường.

Giờ chen một key giả vào biến môi trường:

```bash
AWS_ACCESS_KEY_ID=AKIAFAKEFAKEFAKE AWS_SECRET_ACCESS_KEY=abc aws configure list
AWS_ACCESS_KEY_ID=AKIAFAKEFAKEFAKE AWS_SECRET_ACCESS_KEY=abc aws sts get-caller-identity
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `AWS_ACCESS_KEY_ID=... AWS_SECRET_ACCESS_KEY=... aws ...` | Đặt key giả **chỉ cho lệnh này** để xem CLI ưu tiên nguồn nào |

```text
access_key : ****************FAKE     : env
...
An error occurred (InvalidClientTokenId) when calling the GetCallerIdentity operation:
The security token included in the request is invalid.
```

Biến môi trường (bước 2) thắng file (bước 3). 

-&gt; Đây chính là lý do `env.sh` phải `unset AWS_ACCESS_KEY_ID ...`: nếu shell còn key thật, lệnh sẽ dùng key thật.

### Phần 2: Profile

Một file credentials có thể chứa nhiều bộ key, mỗi bộ là một **profile**. 

Tạo 2 profile cho bài này (chỉ nằm trong `.lab/`, không đụng tới `~/.aws`):

```bash
sh profiles.sh
export AWS_SHARED_CREDENTIALS_FILE=$PWD/.lab/credentials AWS_CONFIG_FILE=$PWD/.lab/config
cat .lab/credentials
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sh profiles.sh` | Tạo `.lab/credentials` (2 profile `default`, `broken`) và `.lab/config` từ key của emulator |
| `export AWS_SHARED_CREDENTIALS_FILE=... AWS_CONFIG_FILE=...` | Bảo CLI và SDK đọc 2 file trong `.lab/` thay cho file mặc định, đến khi đóng shell |
| `cat .lab/credentials` | In nội dung file để xem các profile |

`default` là key thật của emulator, `broken` là key emulator không biết. Có 2 cách chọn profile:

```bash
aws sts get-caller-identity --profile broken      # InvalidClientTokenId
AWS_PROFILE=broken aws configure list             # profile : broken : env
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--profile broken` | Chọn profile bằng tham số, chỉ cho lệnh này |
| `AWS_PROFILE=broken` | Chọn profile bằng biến môi trường. Kết quả giống nhau, nhưng thứ tự ưu tiên khác nhau (xem ngay bên dưới) |

Thử nghiệm quan trọng: khi có **cả** key trong env **và** profile, bên nào thắng?

```bash
# --profile (bước 1) thắng key trong env (bước 2): thành công
AWS_ACCESS_KEY_ID=AKIAFAKE AWS_SECRET_ACCESS_KEY=x aws sts get-caller-identity --profile default

# AWS_PROFILE chỉ chọn profile ở bước 3, key trong env (bước 2) vẫn thắng: lỗi
AWS_ACCESS_KEY_ID=AKIAFAKE AWS_SECRET_ACCESS_KEY=x AWS_PROFILE=default aws sts get-caller-identity
```

Kết quả thật: lệnh đầu trả về `000000000000`, lệnh sau lỗi `InvalidClientTokenId`.

Còn SDK JavaScript thì làm ngược lại:

```bash
AWS_ACCESS_KEY_ID=AKIAFAKE AWS_SECRET_ACCESS_KEY=x AWS_PROFILE=default node who.mjs
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `node who.mjs` | Chạy script Node.js in ra region, key và danh tính mà **SDK** tìm được, để so với CLI |

```text
@aws-sdk/credential-provider-node - defaultProvider::fromEnv WARNING:
    Both AWS_PROFILE and the pair AWS_ACCESS_KEY_ID/AWS_SECRET_ACCESS_KEY static credentials are set.
    This SDK will proceed with the AWS_PROFILE value.
...
account : 000000000000
```

Cùng một shell, CLI dùng key trong env, SDK JS lại dùng profile. Bài học: **không bao giờ đặt cùng lúc `AWS_PROFILE` và `AWS_ACCESS_KEY_ID`**. Nếu đặt cả hai, bạn sẽ thấy CLI và app cho kết quả khác nhau mà không hiểu tại sao.

### Phần 3: Region

Phần lớn dịch vụ AWS là **theo vùng**: một SQS queue tạo ở `ap-southeast-1` không tồn tại ở `us-east-1`. Thứ tự CLI tìm region: `--region`, rồi `AWS_REGION`, rồi `AWS_DEFAULT_REGION`, rồi `region` trong profile.

```bash
AWS_PROFILE=broken aws configure list | grep region
# region : us-east-1 : env    (biến môi trường thắng region = ap-southeast-1 trong profile)
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `\| grep region` | Chỉ giữ dòng chứa chữ `region` trong output |

Cái bẫy có thật: **SDK JavaScript v3 không đọc `AWS_DEFAULT_REGION`**, chỉ đọc `AWS_REGION` và profile.

```bash
env -u AWS_REGION AWS_DEFAULT_REGION=eu-west-1 AWS_CONFIG_FILE=/dev/null aws configure list | grep region
# region : eu-west-1 : env                CLI đọc được

env -u AWS_REGION AWS_DEFAULT_REGION=eu-west-1 AWS_CONFIG_FILE=/dev/null node who.mjs
# error   : Error - Region is missing       SDK JS không đọc
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `env -u AWS_REGION` | Bỏ `AWS_REGION` cho lệnh này, chỉ còn `AWS_DEFAULT_REGION` |
| `AWS_CONFIG_FILE=/dev/null` | Dùng một file config rỗng, để chắc region không lấy từ profile |

Vì vậy `env.sh` đặt cả `AWS_REGION` lẫn `AWS_DEFAULT_REGION`. Khi deploy app Node.js, hãy luôn đặt `AWS_REGION`.

> **Giới hạn của emulator**: emulator dùng chung dữ liệu cho mọi region. Tạo queue với `--region ap-southeast-1` rồi liệt kê ở `us-east-1` vẫn thấy queue đó. Trên AWS thật thì không thấy. Vì vậy mỗi bài học chỉ dùng một region.

### Phần 4: Endpoint

Không có cấu hình gì thì CLI tự ghép endpoint từ tên dịch vụ và region, ví dụ `https://sts.us-east-1.amazonaws.com`. Muốn gửi đi chỗ khác (emulator, MinIO, VPC endpoint) thì ghi đè:


| Cách                                                       | Phạm vi                       |
| ---------------------------------------------------------- | ----------------------------- |
| `--endpoint-url`                                           | Một lệnh                      |
| `AWS_ENDPOINT_URL`                                         | Mọi dịch vụ                   |
| `AWS_ENDPOINT_URL_<DỊCH_VỤ>`, ví dụ `AWS_ENDPOINT_URL_STS` | Một dịch vụ, thắng biến chung |
| `endpoint_url` trong profile                               | Theo profile                  |


```bash
AWS_ENDPOINT_URL_STS=https://127.0.0.1:1 aws sts get-caller-identity       # Could not connect ... 127.0.0.1:1
AWS_ENDPOINT_URL_STS=https://127.0.0.1:1 aws s3api list-buckets            # S3 vẫn chạy bình thường
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `AWS_ENDPOINT_URL_STS=https://127.0.0.1:1` | Ép **riêng STS** gửi tới một cổng không có gì, để thấy biến này chỉ ảnh hưởng một dịch vụ |
| `aws s3api list-buckets` | Liệt kê bucket (API `ListBuckets`). S3 vẫn chạy vì không bị ghi đè endpoint |

### Phần 5: ARN

Mọi tài nguyên AWS có một tên định danh duy nhất là **ARN**:

```text
arn:partition:service:region:account-id:resource
```

Tạo vài tài nguyên rồi xem ARN thật:

```bash
aws sqs create-queue --queue-name arn-demo
aws sqs get-queue-attributes --queue-url https://127.0.0.1:9297/000000000000/arn-demo \
  --attribute-names QueueArn --query Attributes.QueueArn --output text
aws s3api create-bucket --bucket arn-demo-bucket
aws s3api list-buckets --query 'Buckets[?Name==`arn-demo-bucket`].BucketArn' --output text
aws iam create-user --user-name alice --query User.Arn --output text
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sqs create-queue --queue-name arn-demo` | Tạo queue tên `arn-demo`, trả về `QueueUrl` |
| `sqs get-queue-attributes --queue-url ... --attribute-names QueueArn` | Đọc thuộc tính của queue. SQS dùng URL để chỉ queue, còn ARN là một thuộc tính phải hỏi riêng |
| `--query Attributes.QueueArn --output text` | Chỉ lấy giá trị ARN, in dạng văn bản thuần thay vì JSON |
| `s3api create-bucket --bucket arn-demo-bucket` | Tạo bucket |
| `` --query 'Buckets[?Name==`arn-demo-bucket`].BucketArn' `` | Trong danh sách bucket, lọc bucket có `Name` đúng tên này rồi lấy `BucketArn`. Dấu backtick bao quanh giá trị là cú pháp chuỗi của JMESPath |
| `iam create-user --user-name alice` | Tạo IAM user `alice` |

```text
arn:aws:sqs:us-east-1:000000000000:arn-demo
arn:aws:s3:::arn-demo-bucket
arn:aws:iam::000000000000:user/alice
```

Để ý những ô trống:

- **S3 bucket** trống cả region lẫn account: tên bucket là duy nhất trên toàn AWS, nên không cần 2 ô đó để phân biệt.
- **IAM** trống region: IAM là dịch vụ toàn cầu, một user dùng được ở mọi region.
- **SQS** có đủ: queue thuộc về một region và một account.

Đề thi hay cho một policy IAM và hỏi nó áp dụng cho tài nguyên nào. Đọc được ARN là đọc được nửa câu trả lời.

### Phần 6: Chữ ký `SigV4` 

AWS không gửi secret key qua mạng. SDK dùng secret key để **ký** request, server tính lại chữ ký và so sánh. 

Xem header thật:

```bash
aws sts get-caller-identity --debug 2>&1 | grep -o "Authorization': b'[^']*'" | head -1
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `--debug` | CLI in mọi bước ra luồng lỗi, trong đó có header `Authorization` của request |
| `2>&1` | Gộp luồng lỗi vào output để `grep` đọc được |
| `grep -o "Authorization': b'[^']*'"` | Chỉ in đúng đoạn khớp mẫu: giá trị header `Authorization` |
| `head -1` | Chỉ lấy dòng đầu tiên |

```text
AWS4-HMAC-SHA256 Credential=EMULATORD0B5A9809275/20261209/us-east-1/sts/aws4_request,
SignedHeaders=content-type;host;x-amz-date, Signature=<64 ký tự hex>
```

`Credential=` gồm key ID, ngày, region, dịch vụ. Chữ ký chỉ đúng cho đúng request đó, trong khoảng thời gian ngắn, ở đúng region và dịch vụ đó.

Cố ý làm hỏng từng phần, mỗi kiểu hỏng cho một mã lỗi khác nhau:

```bash
# Key ID không tồn tại
AWS_ACCESS_KEY_ID=AKIAFAKE AWS_SECRET_ACCESS_KEY=x aws sts get-caller-identity
# -> InvalidClientTokenId
AWS_ACCESS_KEY_ID=AKIAFAKE AWS_SECRET_ACCESS_KEY=x aws s3 ls
# -> InvalidAccessKeyId (S3 dùng mã lỗi riêng cho cùng nguyên nhân)

# Key ID đúng, secret sai
AWS_ACCESS_KEY_ID=$(aws configure get aws_access_key_id) AWS_SECRET_ACCESS_KEY=wrong aws s3 ls
# -> SignatureDoesNotMatch
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `aws s3 ls` | Liệt kê bucket bằng bộ lệnh tiện lợi `s3` |
| `$(aws configure get aws_access_key_id)` | Đọc key ID thật của profile hiện tại rồi chèn vào chỗ này, để chỉ có secret là sai |


| Mã lỗi                                            | Ý nghĩa                             | Hướng kiểm tra                                                     |
| ------------------------------------------------- | ----------------------------------- | ------------------------------------------------------------------ |
| `InvalidClientTokenId` (S3: `InvalidAccessKeyId`) | AWS không biết key ID này           | Key đã bị xoá, nhầm account, hoặc đang dùng nhầm nguồn credentials |
| `SignatureDoesNotMatch`                           | Biết key nhưng chữ ký sai           | Secret sai, hoặc giờ máy lệch quá nhiều                            |
| `ExpiredToken`                                    | Key tạm thời đã hết hạn             | Lấy key mới (SSO login lại, assume role lại)                       |
| `AccessDenied`                                    | Xác thực được, nhưng không có quyền | Sửa IAM policy, bài `aws-iam`                                      |


### Phần 7: Key tạm thời

Key dài hạn (`AKIA...`) dùng mãi đến khi bị xoá, nên lộ ra là nguy hiểm. AWS khuyến khích dùng **key tạm thời** do STS cấp:

```bash
aws sts get-session-token
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `sts get-session-token` | Xin STS một bộ key tạm thời cho chính danh tính đang gọi |

```json
{
  "Credentials": {
    "AccessKeyId": "EMULATORASJFOENYBQZY",
    "SecretAccessKey": "...",
    "SessionToken": "...",
    "Expiration": "2026-12-09T16:15:09+00:00"
  }
}
```

Key tạm thời luôn đi kèm `SessionToken` và `Expiration`. Role của EC2, ECS, Lambda, SSO login đều cấp loại key này và tự làm mới. Đó là lý do câu trả lời đúng trong đề thi gần như không bao giờ là "lưu access key vào code hoặc file cấu hình".

### Phần 8: Làm lại bằng code

`who.mjs` tạo client **không truyền region, endpoint hay credentials**. SDK tự dò theo các quy tắc ở trên:

```bash
node who.mjs
```

```text
region  : us-east-1
key     : EMULATOR...
account : 000000000000
arn     : arn:aws:iam::000000000000:user/emulator
```

Bài tập: chạy lại `who.mjs` với từng biến thể ở phần 1 đến 3, đoán kết quả trước rồi mới chạy.

## Clean up

```bash
rm -rf .lab
unset AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE
source ../../emulators/aws/env.sh       # quay về cấu hình emulator mặc định
```

**Đọc lệnh**

| Phần | Ý nghĩa |
| --- | --- |
| `rm -rf .lab` | Xoá file profile của bài |
| `unset AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE` | Bỏ 2 biến đã `export` ở phần 2 |
| `source ../../emulators/aws/env.sh` | Trỏ lại về file credentials và config của emulator |

Tài nguyên trên emulator (queue, bucket, user) mất khi tắt emulator: `../../emulators/aws/emulator.sh stop`.

## Câu hỏi kiểu đề thi

**1.** (2.1.3) Một app Node.js chạy trên EC2 cần đọc object từ S3. Cách cấp quyền an toàn nhất?

A. Lưu access key vào biến môi trường trong user data  
B. Gắn IAM role vào EC2 qua instance profile, để SDK tự lấy credentials  
C. Lưu access key vào `~/.aws/credentials` trên máy  
D. Lưu access key vào Secrets Manager rồi đọc khi khởi động

<details class="orca-details" open>
<summary>Đáp án</summary>

**B.** Instance profile cấp key tạm thời, tự làm mới, SDK lấy được ở bước cuối của chuỗi credentials mà không cần cấu hình gì. A, C, D đều dùng key dài hạn. D tốt hơn A và C, nhưng vẫn phải tự tạo, lưu và xoay vòng key trong khi role làm sẵn việc đó.

</details>

**2.** (2.1.5) Dev gọi API và nhận `SignatureDoesNotMatch`. Key ID đúng. Hai nguyên nhân có thể là gì? (Chọn 2)

A. Secret access key sai  
B. IAM policy không cho phép thao tác  
C. Đồng hồ trên máy lệch nhiều so với giờ thật  
D. Key ID đã bị xoá  
E. Bucket không tồn tại

<details class="orca-details" open>
<summary>Đáp án</summary>

**A, C.** Chữ ký được tính từ secret và thời gian của request. B cho `AccessDenied`, D cho `InvalidClientTokenId`, E cho `NoSuchBucket`.

</details>

**3.** (2.1.3) Một service Node.js dùng SDK v3 chạy đúng trên máy dev, nhưng khi chạy trong container trên server mới thì báo `Region is missing`. Container có đặt `AWS_DEFAULT_REGION=ap-southeast-1`. Cách sửa?

<details class="orca-details" open>
<summary>Đáp án</summary>

Đặt `AWS_REGION=ap-southeast-1`, hoặc truyền `region` khi tạo client. SDK JavaScript v3 không đọc `AWS_DEFAULT_REGION`. Máy dev chạy được vì `~/.aws/config` có `region`.

</details>

**4.** (2.1.5) Policy có `"Resource": "arn:aws:s3:::reports/*"`. Policy này áp dụng cho gì?

A. Bucket `reports`  
B. Mọi object trong bucket `reports`  
C. Mọi bucket có tên bắt đầu bằng `reports`  
D. Bucket `reports` ở mọi region

<details class="orca-details" open>
<summary>Đáp án</summary>

**B.** `reports/*` là các object bên trong bucket. Bản thân bucket là `arn:aws:s3:::reports`. Thao tác như `s3:ListBucket` cần ARN của bucket, còn `s3:GetObject` cần ARN của object. Đây là lỗi rất hay gặp khi viết policy.

</details>

**5.** (2.1.3) Trong shell có `AWS_PROFILE=dev` và cả `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` của account prod. Chạy `aws s3 ls` thì dùng credentials nào?

<details class="orca-details" open>
<summary>Đáp án</summary>

**Key prod trong biến môi trường.** Với CLI, biến môi trường đứng trước profile chọn bằng `AWS_PROFILE`. Chỉ `--profile dev` trên dòng lệnh mới thắng được. SDK JS hiện tại lại chọn `AWS_PROFILE` và in cảnh báo. Vì vậy đừng bao giờ đặt cả hai.

</details>

## Tóm tắt

- Mỗi request cần `credentials`, `region`, `endpoint`, `chữ ký`.
-  `aws configure list` cho biết credentials và region lấy từ đâu.
- Thứ tự CLI: `--profile` &gt; key trong env > profile trong file > container > EC2.
- SDK JS khác CLI ở 2 điểm: không đọc `AWS_DEFAULT_REGION`, và ưu tiên `AWS_PROFILE` hơn key trong env.
- `InvalidClientTokenId` là key lạ, `SignatureDoesNotMatch` là secret hoặc giờ sai, `AccessDenied` là thiếu quyền.
- Trên AWS thật, ưu tiên key tạm thời qua role; không đưa key dài hạn vào code.