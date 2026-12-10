# Bài 0: Nền tảng AWS

Bài lý thuyết, không có lab. Đọc xong bạn sẽ trả lời được:

- AWS gồm những "tầng" nào: account, region, availability zone, dịch vụ.
- Một tài nguyên **thuộc về đâu**: account nào, region nào, hay toàn cầu.
- Phần nào AWS lo, phần nào bạn phải tự lo.
- Tiền phát sinh từ đâu và làm sao không bị bất ngờ.

---

## 1. Cloud là gì: thuê thay vì mua

Trước khi có cloud, muốn chạy một website bạn phải mua server, đặt vào data center, tự lắp, tự thay ổ cứng hỏng. Với cloud, bạn **gọi API để thuê**, dùng bao nhiêu trả bấy nhiêu, không dùng nữa thì trả lại.

```mermaid
flowchart TB
    subgraph OP["Tự vận hành (on-premises)"]
        direction LR
        A1["Mua server<br/>chờ vài tuần"] --> A2["Lắp đặt, cài OS"] --> A3["Tự sửa khi hỏng"]
    end
    subgraph CL["Cloud (AWS)"]
        direction LR
        B1["Gọi API<br/>vài giây"] --> B2["Dùng ngay"] --> B3["Xoá khi xong<br/>ngừng tính tiền"]
    end
    OP ~~~ CL
```


|                      | Tự vận hành             | Cloud             |
| -------------------- | ----------------------- | ----------------- |
| Chi phí              | Trả trước một khoản lớn | Trả theo mức dùng |
| Tốc độ có tài nguyên | Vài tuần                | Vài giây          |
| Khi tải tăng gấp 10  | Mua thêm, chờ           | Gọi API tạo thêm  |
| Phần cứng hỏng       | Bạn sửa                 | AWS sửa           |


---

## 2. Mọi thứ đều là API

AWS chỉ có một cửa vào duy nhất: **API qua HTTPS**, request được ký bằng SigV4. Console (web), CLI, SDK, Terraform chỉ là những cách khác nhau để gọi cùng một bộ API.

```mermaid
flowchart LR
    C["Console<br/>(trình duyệt)"] --> API
    CLI["AWS CLI<br/>(bạn gõ lệnh)"] --> API
    SDK["SDK trong code<br/>(app của bạn)"] --> API
    IAC["Terraform / CloudFormation<br/>(hạ tầng bằng code)"] --> API
    API["API endpoint<br/>https://sqs.ap-southeast-1.amazonaws.com"] --> SVC["Dịch vụ<br/>(SQS, S3, DynamoDB...)"]
```

Hệ quả: thứ gì làm được trên Console thì cũng làm được bằng code, và ngược lại. Mỗi request đều đi qua IAM để kiểm tra "ai đang gọi, có được phép không".

---

## 3. Hạ tầng toàn cầu: region và availability zone

```mermaid
flowchart TB
    subgraph R["Region ap-southeast-1 (Singapore)"]
        direction LR
        subgraph AZ1["AZ ap-southeast-1a"]
            D1["Data center"]
            D2["Data center"]
        end
        subgraph AZ2["AZ ap-southeast-1b"]
            D3["Data center"]
        end
        subgraph AZ3["AZ ap-southeast-1c"]
            D4["Data center"]
        end
    end
    AZ1 <-. "mạng riêng<br/>độ trễ thấp" .-> AZ2
    AZ2 <-.-> AZ3
```


| Khái niệm                  | Là gì                                                                                                                                              | Ví dụ                                                  |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| **Region**                 | Một vùng địa lý, độc lập với các region khác                                                                                                       | `us-east-1` (Virginia)<br>`ap-southeast-1` (Singapore) |
| **Availability Zone (AZ)** | Một hoặc nhiều data center trong region, có điện, mạng, làm mát riêng. Các AZ cách nhau đủ xa để một sự cố (cháy, mất điện) không ảnh hưởng cả hai | `ap-southeast-1a`, `ap-southeast-1b`                   |
| **Edge location**          | Điểm đặt cache gần người dùng, dùng cho CloudFront, Route 53                                                                                       | Có ở nhiều thành phố lớn                               |


AWS có hàng chục region trên thế giới, mỗi region thường có từ 3 AZ trở lên. Số liệu mới nhất xem ở trang [AWS Global Infrastructure](https://aws.amazon.com/about-aws/global-infrastructure/).

### Chọn region thế nào

1. **Gần người dùng**: người dùng ở Việt Nam thì `ap-southeast-1` (Singapore) là lựa chọn phổ biến, độ trễ thấp.
2. **Quy định pháp lý**: một số loại dữ liệu bắt buộc lưu trong một quốc gia nhất định.
3. **Dịch vụ có sẵn không**: dịch vụ mới thường ra ở `us-east-1` trước.
4. **Giá**: cùng một dịch vụ, giá khác nhau giữa các region.

### Vì sao cần nhiều AZ

```mermaid
flowchart LR
    U["Người dùng"] --> LB["Load balancer"]
    LB --> S1["Server ở AZ a"]
    LB --> S2["Server ở AZ b"]
    S1 --> DB1[("Database chính<br/>AZ a")]
    S2 --> DB1
    DB1 -. "sao chép liên tục" .-> DB2[("Database dự phòng<br/>AZ b")]
```

> Nếu AZ `a` gặp sự cố, server ở AZ `b` vẫn phục vụ, database dự phòng được đẩy lên thay. Chạy tất cả trong một AZ thì AZ đó sập là toàn bộ hệ thống sập. Đây là ý nghĩa của **Multi-AZ**, một từ xuất hiện rất nhiều trong đề thi.

---

## 4. Phạm vi của tài nguyên

Mỗi tài nguyên tồn tại ở một **phạm vi** nhất định. Hiểu phạm vi là hiểu vì sao tạo ở region này mà sang region kia không thấy.

```mermaid
flowchart TB
    subgraph G["TOÀN CẦU: IAM user và role, Route 53, CloudFront"]
        subgraph R["REGION ap-southeast-1: SQS queue, DynamoDB table, Lambda function, S3 bucket, VPC"]
            subgraph Z["AZ ap-southeast-1a: EC2 instance, EBS volume, subnet"]
                E["máy EC2 + ổ EBS"]
            end
        end
    end
```


| Phạm vi         | Ví dụ                      | Ý nghĩa thực tế                                                                                     |
| --------------- | -------------------------- | --------------------------------------------------------------------------------------------------- |
| **Toàn cầu**    | IAM, Route 53, CloudFront  | Tạo một lần, dùng ở mọi region. ARN của IAM không có region: `arn:aws:iam::123456789012:user/bob`   |
| **Theo region** | SQS, DynamoDB, Lambda, VPC | Tạo ở `ap-southeast-1` thì chỉ tồn tại ở đó. Muốn dùng ở region khác phải tạo lại hoặc bật sao chép |
| **Theo AZ**     | EC2, EBS, subnet           | Ổ EBS ở AZ `a` không gắn được vào máy EC2 ở AZ `b`                                                  |


Trường hợp đặc biệt là **S3**: tên bucket là **duy nhất trên toàn AWS** (không ai được trùng tên với bạn), nhưng bản thân bucket và dữ liệu nằm ở **một region** bạn chọn lúc tạo.

---

## 5. AWS account: căn nhà của tài nguyên

**Mọi tài nguyên đều thuộc về đúng một AWS account.** Hãy hình dung account là một căn nhà:

```mermaid
flowchart TD
    subgraph ACC["AWS account 111111111111"]
        direction TB
        ROOT["Root user<br/>(email đăng ký, quyền tuyệt đối)"]
        subgraph IAM["IAM của account này"]
            U1["user: bob"]
            R1["role: app-role"]
        end
        subgraph RES["Tài nguyên"]
            S3["bucket: avatars"]
            Q["queue: orders"]
            T["table: users"]
        end
        BILL["Hoá đơn riêng"]
    end
```


| Thuộc tính                 | Ý nghĩa                                                                               |
| -------------------------- | ------------------------------------------------------------------------------------- |
| **Account ID** (12 chữ số) | Số nhà, có trong ARN của gần như mọi tài nguyên                                       |
| **Ranh giới bảo mật**      | User và role của account A mặc định **không làm gì được** ở account B                 |
| **Ranh giới chi phí**      | Mỗi account có hoá đơn riêng                                                          |
| **Root user**              | Danh tính tạo ra account bằng email. Có toàn quyền, IAM policy không giới hạn được nó |


Đọc ARN để biết tài nguyên thuộc về đâu:

```mermaid
flowchart LR
    A["arn"] --- P["aws<br/>partition"] --- S["sqs<br/>dịch vụ"] --- R["ap-southeast-1<br/>region"] --- AC["111111111111<br/>account"] --- N["orders<br/>tên tài nguyên"]
```

### Root user và người dùng hằng ngày

```mermaid
flowchart LR
    ROOT["Root user"] -- "chỉ dùng cho<br/>vài việc đặc biệt" --> T1["Đổi gói hỗ trợ,<br/>đóng account..."]
    ROOT -. "bật MFA,<br/>cất đi" .-> X["Không dùng hằng ngày"]
    ADMIN["Danh tính hằng ngày<br/>(IAM Identity Center hoặc role)"] --> W["Mọi công việc khác"]
```

Lộ mật khẩu root là mất toàn bộ account, vì vậy best practice là bật MFA cho root, không tạo access key cho root, và dùng danh tính khác cho công việc hằng ngày.

## 6. Nhiều account: AWS Organizations

Công ty thật hiếm khi dùng một account. Họ **cố ý tách** thành nhiều account và quản lý chung bằng **AWS Organizations**:

```mermaid
flowchart TB
    MGMT["Management account<br/>(trả tiền chung, quản lý tổ chức)"]
    MGMT --> OU1["OU: Workloads"]
    MGMT --> OU2["OU: Security"]
    OU1 --> DEV["account dev<br/>111111111111"]
    OU1 --> PROD["account prod<br/>222222222222"]
    OU2 --> LOG["account log<br/>444444444444"]
    SCP["SCP: rào chắn<br/>ví dụ cấm tắt CloudTrail"] -. "áp lên cả OU" .-> OU1
```


| Thành phần                       | Vai trò                                                                                                    |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| **Management account**           | Tạo và quản lý các account khác, nhận hoá đơn tổng                                                         |
| **OU (Organizational Unit)**     | Nhóm account theo mục đích để áp chung chính sách                                                          |
| **SCP (Service Control Policy)** | Rào chắn ở cấp tổ chức, giới hạn **tối đa** những gì account bên trong được làm, kể cả root của account đó |
| **IAM Identity Center**          | Một nơi đăng nhập duy nhất, từ đó vào nhiều account bằng key tạm thời                                      |


Vì sao tách: sự cố ở dev không lan sang prod, mỗi môi trường có hoá đơn riêng, và phân quyền đơn giản hơn ("dev không được vào account prod" thay vì viết policy phức tạp).

Muốn đi từ account này sang account khác thì dùng **cross-account role**: account đích tạo role và tin account nguồn, account nguồn cho người dùng quyền assume role đó.

```mermaid
sequenceDiagram
    participant Dev as Dev (account A)
    participant STS as AWS STS
    participant Role as Role orders-reader (account B)
    participant DB as Bảng DynamoDB (account B)
    Dev->>STS: AssumeRole(arn role ở account B)
    Note over STS: Kiểm tra 1: trust policy của role có tin account A không?
    Note over STS: Kiểm tra 2: identity policy của Dev có cho sts:AssumeRole không?
    STS-->>Dev: Hai bên đều đồng ý: key tạm thời (1 giờ)
    Dev->>DB: Query bằng key tạm thời
    DB-->>Dev: Dữ liệu
```

Chi tiết về role và trust policy nằm trong bài lý thuyết IAM.

## 7. Mô hình trách nhiệm chung

AWS lo **an toàn của cloud** (phần cứng, data center, mạng, phần mềm nền). Bạn lo **an toàn trong cloud** (dữ liệu, quyền truy cập, cấu hình).

```mermaid
flowchart TB
    subgraph YOU["BẠN chịu trách nhiệm"]
        Y1["Dữ liệu và mã hoá dữ liệu"]
        Y2["IAM: ai được làm gì"]
        Y3["Cấu hình: bucket public hay private, firewall"]
        Y4["Code ứng dụng"]
    end
    subgraph AWS["AWS chịu trách nhiệm"]
        A1["Data center, điện, bảo vệ vật lý"]
        A2["Phần cứng, mạng nền"]
        A3["Phần mềm ảo hoá"]
    end
    YOU --- AWS
```

Ranh giới **dịch chuyển tuỳ loại dịch vụ**. Dịch vụ càng "được quản lý" thì bạn càng ít phải lo:


| Dịch vụ      | Ai vá hệ điều hành? | Bạn vẫn phải lo                                     |
| ------------ | ------------------- | --------------------------------------------------- |
| EC2 (máy ảo) | **Bạn**             | OS, phần mềm cài thêm, firewall, dữ liệu, IAM       |
| Lambda       | AWS                 | Code, quyền của execution role, dữ liệu             |
| S3, DynamoDB | AWS                 | Quyền truy cập, mã hoá, cấu hình public hay private |


## 8. Tiền phát sinh từ đâu

Mô hình chung là **trả theo mức dùng**. Ba nguồn chi phí chính:

```mermaid
flowchart LR
    C["Tính toán<br/>giờ chạy EC2, số lần và thời gian chạy Lambda"] --> BILL["Hoá đơn"]
    S["Lưu trữ<br/>GB lưu trên S3, EBS, DynamoDB"] --> BILL
    T["Truyền dữ liệu<br/>dữ liệu đi RA internet, giữa các region"] --> BILL
```


| Điều cần nhớ                                  | Chi tiết                                                                                                                                                                                                                                          |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Dữ liệu **vào** AWS từ internet               | Thường miễn phí                                                                                                                                                                                                                                   |
| Dữ liệu **ra** internet, hoặc giữa các region | Tính tiền, dễ bị quên khi ước tính                                                                                                                                                                                                                |
| Tài nguyên **đang tồn tại**                   | Vẫn tính tiền dù không ai dùng: máy EC2 quên tắt, ổ EBS còn sót, NAT Gateway                                                                                                                                                                      |
| **Free Tier**                                 | Từ 15/7/2025, tài khoản mới nhận tới 200 USD credit, gói Free dùng tối đa 6 tháng hoặc đến khi hết credit. Ngoài ra hơn 30 dịch vụ có hạn mức miễn phí hằng tháng. Xem [AWS Free Tier](https://aws.amazon.com/free/) vì điều kiện có thể thay đổi |
| **AWS Budgets**                               | Đặt ngưỡng chi phí, gửi email khi sắp vượt. Nên bật **trước** khi tạo tài nguyên đầu tiên                                                                                                                                                         |


---

## 9. Best practice tổng hợp


| Nên                                                                        | Vì sao                                           |
| -------------------------------------------------------------------------- | ------------------------------------------------ |
| Bật MFA cho root, không dùng root hằng ngày, không tạo access key cho root | Root có toàn quyền, không giới hạn được bằng IAM |
| Dùng IAM Identity Center hoặc role để làm việc, nhận key tạm thời          | Key tự hết hạn, lộ ra thì thiệt hại có giới hạn  |
| Cấp quyền tối thiểu (least privilege)                                      | Lỗi hoặc bị tấn công thì phạm vi ảnh hưởng nhỏ   |
| Tách account theo môi trường (dev, prod)                                   | Ranh giới account là bức tường chắc nhất         |
| Chạy hệ thống quan trọng trên nhiều AZ                                     | Một AZ sập không làm sập hệ thống                |
| Tạo hạ tầng bằng code (IaC)                                                | Lặp lại được, review được, có lịch sử            |
| Gắn tag cho tài nguyên (`project`, `env`, `owner`)                         | Biết tài nguyên của ai, tiền tốn vào đâu         |
| Bật AWS Budgets ngay từ đầu                                                | Không bị bất ngờ cuối tháng                      |


## 10. Góc thi DVA-C03

- Đề rất hay hỏi phạm vi: "Lambda ở `us-east-1` có đọc trực tiếp được queue ở `eu-west-1` không?" 
  - Có, nếu gọi đúng endpoint của region đó và có quyền. 
  - Nhưng **event source mapping** (Lambda tự đọc queue) chỉ hoạt động trong cùng region.
- "Ứng dụng phải chịu được sự cố của một data center" nghĩa là **Multi-AZ**. 
- "Phải chịu được sự cố cả một vùng" nghĩa là **multi-region**.
- Câu nào có đáp án "dùng root user" hoặc "tạo access key cho root" thì gần như chắc chắn sai.
- Lộ dữ liệu do cấu hình sai là trách nhiệm của khách hàng, theo mô hình trách nhiệm chung.

---

## 11. Tự kiểm tra

Trả lời được hết thì sang bài lý thuyết tiếp theo.

1. Bucket `photos` tạo ở `ap-southeast-1`. Một người khác ở account khác tạo bucket `photos` ở `us-east-1` được không? Vì sao?
2. Bạn tạo IAM role ở `ap-southeast-1`. Lambda ở `us-west-2` dùng role đó được không?
 
3. Ổ EBS ở `ap-southeast-1a`, máy EC2 ở `ap-southeast-1b`. Gắn ổ vào máy được không? 
4. Công ty có account dev và prod. Dev cần đọc log ở prod. Cách nào tốt hơn: tạo IAM user cho dev ở prod, hay tạo role ở prod rồi cho dev assume?
5. App chạy trên EC2 bị hack vì hệ điều hành chưa vá lỗi bảo mật. Theo mô hình trách nhiệm chung, đây là lỗi của ai? Nếu app chạy trên Lambda thì sao?

<details class="orca-details" open>
<summary>Đáp án</summary>

1. **Không.** Tên bucket là duy nhất trên toàn AWS, bất kể account hay region.
2. **Được.** IAM là dịch vụ toàn cầu, role dùng được ở mọi region.
3. **Không.** EBS thuộc phạm vi AZ, chỉ gắn được vào máy EC2 cùng AZ. Muốn chuyển thì tạo snapshot rồi khôi phục ở AZ kia.
4. **Role.** Không tạo thêm key dài hạn, key tạm thời tự hết hạn, quản lý quyền ở một chỗ.
5. EC2: **khách hàng**, vì bạn quản lý OS. Lambda: AWS vá runtime và OS nền, nhưng lỗ hổng trong code hoặc thư viện của bạn vẫn là trách nhiệm của bạn.

</details>