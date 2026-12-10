# Bài 3: Amazon S3, kho lưu file của AWS

Đọc trước lab [LAB.md](LAB.md). Đọc xong bạn sẽ trả lời được:

- Bucket, object, key, prefix là gì, vì sao S3 "không có thư mục thật".
- Ai đọc được file của bạn: Block Public Access, bucket policy, presigned URL.
- Dữ liệu được mã hoá, giữ phiên bản, chuyển lớp lưu trữ, phát sự kiện như thế nào.

---

## 1. Vấn đề: lưu file ở đâu

App nào cũng có file: ảnh đại diện, hoá đơn PDF, file log, bản backup. Lưu trên ổ cứng của server thì:

- Server chết là mất file.
- Chạy 3 server thì file nằm rải rác, server này không thấy file của server kia.
- Ổ đầy phải tự mua thêm.

S3 (Simple Storage Service) giải quyết bằng cách tách file ra khỏi server: **một kho chung, dung lượng gần như vô hạn (trả tiền là được), truy cập bằng API**.

```mermaid
flowchart LR
    subgraph OLD["Lưu trên ổ server"]
        direction TB
        S1["Server 1<br/>ảnh A"]
        S2["Server 2<br/>ảnh B"]
    end
    subgraph NEW["Lưu trên S3"]
        direction TB
        A1["Server 1"] --> B[("Bucket S3<br/>ảnh A, ảnh B")]
        A2["Server 2"] --> B
        A3["Lambda"] --> B
    end
    OLD ~~~ NEW
```

S3 được thiết kế với độ bền dữ liệu **99,999999999%**: dữ liệu được tự sao chép ra nhiều AZ trong region (trừ lớp One Zone).

---

## 2. Bucket, object, key

```mermaid
flowchart TB
    subgraph BK["Bucket: my-app-avatars (region ap-southeast-1)"]
        O1["Object<br/>key: users/42/avatar.png<br/>dữ liệu + metadata"]
        O2["Object<br/>key: users/43/avatar.png"]
        O3["Object<br/>key: README.txt"]
    end
```


| Khái niệm    | Là gì                              | Ghi nhớ                                                                           |
| ------------ | ---------------------------------- | --------------------------------------------------------------------------------- |
| **Bucket**   | Thùng chứa object                  | Tên **duy nhất trên toàn AWS**, nằm ở **một region**, viết thường, 3 đến 63 ký tự |
| **Object**   | Một file: dữ liệu + metadata       | Tối đa **50 TB** một object (từ 12/2025, trước đó 5 TB)                           |
| **Key**      | Tên đầy đủ của object trong bucket | `users/42/avatar.png` là **một chuỗi**, không phải đường dẫn                      |
| **Metadata** | Thông tin kèm theo                 | Hệ thống (`Content-Type`, `Content-Length`, `ETag`) và tự đặt (`x-amz-meta-*`)    |
| **Tag**      | Cặp key, value gắn vào object      | Dùng cho lifecycle, phân quyền, tính chi phí                                      |


### Không có thư mục thật

S3 là kho **phẳng**: chỉ có bucket và key. "Thư mục" mà Console hiển thị chỉ là **prefix**, phần đầu của key, cắt theo dấu `/`.

```mermaid
flowchart LR
    K["Key: users/42/avatar.png"] --> P["Prefix: users/42/"]
    K --> N["Phần còn lại: avatar.png"]
    L["ListObjectsV2<br/>prefix=users/ delimiter=/"] --> R["Trả về CommonPrefixes:<br/>users/42/, users/43/<br/>(trông như thư mục con)"]
```

Hệ quả:

- Không cần "tạo thư mục" trước khi ghi `users/42/avatar.png`.
- "Đổi tên thư mục" nghĩa là copy **từng object** sang key mới rồi xoá key cũ.
- Phân quyền theo "thư mục" thực chất là theo prefix (bạn đã làm ở bài IAM với `s3:prefix`).

### Tính nhất quán: S3 **nhất quán mạnh** (strong read-after-write): ghi xong, đọc hoặc liệt kê ngay sẽ thấy dữ liệu mới.

## 3. Ai đọc được file: các lớp kiểm soát

```mermaid
flowchart TB
    REQ["Request tới object"] --> BPA{"Block Public Access<br/>đang bật?"}
    BPA -->|"Request ẩn danh<br/>(public)"| DENY1["Từ chối"]
    BPA -->|"Có danh tính<br/>hoặc BPA tắt"| IAM{"IAM: identity policy<br/>+ bucket policy<br/>(bài 2, mục 5)"}
    IAM -->|Deny hoặc không có Allow| DENY2["AccessDenied"]
    IAM -->|Allow| OK["Trả object"]
```


| Lớp                     | Vai trò                                                    | Mặc định                                           |
| ----------------------- | ---------------------------------------------------------- | -------------------------------------------------- |
| **Block Public Access** | Công tắc chặn mọi kiểu public, ghi đè bucket policy và ACL | **Bật** cho bucket mới (từ 4/2023)                 |
| **Bucket policy**       | Resource-based policy của bucket                           | Không có                                           |
| **Identity policy**     | Quyền của user, role gọi tới                               | Tuỳ                                                |
| **ACL**                 | Cơ chế phân quyền cũ theo từng object                      | **Tắt** (Object Ownership = Bucket owner enforced) |


> Best practice: Block Public Access =  **true**. 
>
> Muốn người ngoài xem file thì dùng **presigned URL** hoặc **CloudFront**, không mở bucket public.

### Presigned URL: cho mượn quyền có thời hạn

Presigned URL là một URL đã được **ký sẵn bằng SigV4**  bằng key của người tạo. 

Ai cầm URL cũng làm được đúng **một thao tác**, trên **một object**, đến khi **hết hạn**.

```mermaid
sequenceDiagram
    participant U as Trình duyệt
    participant API as Backend của bạn
    participant S3 as Amazon S3
    U->>API: Tôi muốn upload avatar
    Note over API: Kiểm tra người dùng đã đăng nhập<br/>Ký URL: PUT users/42/avatar.png, hạn 5 phút<br/>(không gọi mạng, chỉ tính toán)
    API-->>U: Presigned URL
    U->>S3: PUT file trực tiếp lên S3 bằng URL
    Note over S3: Kiểm tra chữ ký, thời hạn,<br/>quyền của NGƯỜI KÝ
    S3-->>U: 200 OK
```


| Ghi nhớ  | Chi tiết                                                                                                |
| -------- | ------------------------------------------------------------------------------------------------------- |
| Lợi ích  | File đi thẳng từ trình duyệt lên S3, không qua server của bạn                                           |
| Quyền    | Bằng **quyền của người ký**. Người ký không có `s3:PutObject` thì URL cũng vô dụng                      |
| Thời hạn | Tối đa **7 ngày** khi ký bằng SigV4. Ký bằng key tạm thời thì URL hết hạn sớm hơn nếu key hết hạn trước |
| Sửa URL  | Đổi key, đổi thao tác là chữ ký sai: `SignatureDoesNotMatch`                                            |


### CORS

Trình duyệt gọi S3 từ trang `https://app.example.com` (khác domain) cần bucket có **cấu hình CORS** cho phép domain đó. Thiếu CORS: lỗi hiện ở **console của trình duyệt**, không phải `AccessDenied` từ S3.

## 4. Versioning: không sợ ghi đè, không sợ xoá nhầm

```mermaid
flowchart LR
    subgraph KEY["Key: report.pdf (versioning bật)"]
        direction TB
        V1["Version 111<br/>bản đầu"]
        V2["Version 222<br/>ghi đè lần 1"]
        DM["Delete marker 333<br/>(do lệnh xoá tạo ra)"]
    end
    GET["GET report.pdf"] -->|"bản mới nhất là delete marker"| NF["404 Not Found"]
    GETV["GET report.pdf?versionId=222"] --> V2
```


| Trạng thái         | Ý nghĩa                                                                                              |
| ------------------ | ---------------------------------------------------------------------------------------------------- |
| Chưa bật (default) | Ghi đè là mất bản cũ, xoá là mất hẳn                                                                 |
| **Enabled**        | Mỗi lần ghi tạo version mới.<br>Xoá không có `versionId` chỉ thêm **delete marker**, dữ liệu vẫn còn |
| Suspended          | Ngừng tạo version mới, các version cũ vẫn giữ.<br>Đã bật thì **không tắt hẳn được**                  |


Khôi phục file bị xoá: xoá **delete marker**. Mỗi version đều tính tiền lưu trữ, nên đi kèm lifecycle để dọn version cũ.

## 5. Mã hoá

### 5.1 Vấn đề: dữ liệu có thể lộ ở 2 chỗ

```mermaid
flowchart LR
    APP["App của bạn"] -->|"(1) TRÊN ĐƯỜNG ĐI<br/>in transit"| S3["S3"]
    S3 -->|"(2) KHI NẰM YÊN<br/>at rest"| DISK[("Ổ cứng trong<br/>data center")]
```

| Chỗ | Kẻ xấu làm gì | Cách chống |
|---|---|---|
| (1) Trên đường đi | Nghe lén mạng: wifi công cộng, thiết bị mạng bị chiếm quyền | **HTTPS**. CLI và SDK dùng sẵn; bucket policy chặn request không qua HTTPS |
| (2) Khi nằm yên | Lấy được **bản thân ổ cứng hoặc file**: ổ hỏng bị mang ra ngoài, bản backup bị sao chép | **Mã hoá khi lưu** (server-side encryption) |

Mã hoá làm dữ liệu **vô dụng với người lấy được nó mà không đi qua cửa chính** (một request đã qua IAM).

### 5.2 SSE-S3 không chặn người có quyền đọc

Với SSE-S3, S3 tự mã hoá khi ghi và **tự giải mã khi đọc** cho bất kỳ ai được IAM cho phép:

```mermaid
flowchart LR
    BOB["bob có s3:GetObject"] --> IAM{"IAM cho phép?"}
    IAM -->|Có| DEC["S3 tự giải mã"] --> OUT["bob nhận dữ liệu gốc"]
```

SSE-S3 bảo vệ khỏi người **không đi qua API** (rủi ro hiếm, AWS lo sẵn), và giúp đáp ứng quy định "dữ liệu phải mã hoá khi lưu". Nó **không giúp gì** với rủi ro thường gặp hơn: **cấu hình quyền sai** (bucket public, policy `s3:*` trên `*`, key bị lộ), vì kẻ xấu đi vào đúng bằng cửa chính.

### 5.3 SSE-KMS: thêm ổ khoá thứ hai

Khoá nằm trong **KMS**, có **key policy riêng**. Người đọc phải qua **2 ổ khoá độc lập**:

```mermaid
flowchart LR
    BOB["bob"] --> S{"S3: có s3:GetObject?"}
    S -->|Không| D1["AccessDenied"]
    S -->|Có| K{"KMS: có kms:Decrypt<br/>trên khoá này?"}
    K -->|Không| D2["AccessDenied"]
    K -->|Có| OK["Nhận dữ liệu gốc<br/>+ CloudTrail ghi lại lần giải mã"]
```

| Tình huống | Chỉ SSE-S3 | SSE-KMS (khoá do bạn quản lý) |
|---|---|---|
| Lỡ gắn policy `s3:*` trên `*` cho một role | Role đọc được **mọi** file | Vẫn bị chặn ở KMS nếu role không được key policy cho phép |
| Bucket bị để public do nhầm | Ai cũng tải được | Người ẩn danh không có `kms:Decrypt`, chỉ nhận lỗi |
| Cần biết **ai đã đọc** dữ liệu nhạy cảm | Phải bật thêm log của S3 | **Mỗi lần giải mã** được ghi vào CloudTrail kèm danh tính |
| Bị tấn công, cần khoá **ngay** | Sửa từng policy | **Vô hiệu hoá khoá**: mọi file dùng khoá lập tức không ai đọc được |
| Phải chứng minh dữ liệu đã bị huỷ | Xoá từng object | Xoá khoá: dữ liệu còn sót cũng vĩnh viễn không đọc được (crypto-shredding) |

SSE-KMS **tách quyền đọc dữ liệu khỏi quyền dùng khoá**: người quản lý bucket và người quản lý khoá có thể khác nhau, một sai sót ở một phía chưa đủ làm lộ dữ liệu. Cái giá: mỗi lần đọc ghi gọi KMS, tốn thêm tiền và có giới hạn số lần gọi mỗi giây; bật **S3 Bucket Key** để giảm.

### 5.4 Bên trong: envelope encryption

KMS không trực tiếp mã hoá file (file có thể nặng tới 50 TB). Nó dùng **mã hoá phong bì**:

```mermaid
sequenceDiagram
    participant S3
    participant KMS
    Note over S3,KMS: Khi ghi
    S3->>KMS: GenerateDataKey(khoá alias/s3-lab)
    KMS-->>S3: data key dạng thường + data key đã mã hoá
    Note over S3: Mã hoá file bằng data key dạng thường,<br/>xoá nó khỏi bộ nhớ,<br/>lưu file đã mã hoá + data key đã mã hoá
    Note over S3,KMS: Khi đọc
    S3->>KMS: Decrypt(data key đã mã hoá)
    Note over KMS: Kiểm tra kms:Decrypt của người đọc,<br/>ghi CloudTrail
    KMS-->>S3: data key dạng thường
    Note over S3: Giải mã file, trả cho người đọc
```

Khoá KMS **không bao giờ rời khỏi KMS**. Bước `Decrypt` chính là ổ khoá thứ hai ở mục 5.3. Vì vậy người upload cần `kms:GenerateDataKey`, người đọc cần `kms:Decrypt`.

### 5.5 Các kiểu mã hoá

```mermaid
flowchart TB
    subgraph SERVER["Mã hoá phía server (S3 mã hoá khi ghi, giải mã khi đọc)"]
        direction LR
        A["SSE-S3<br/>S3 tự quản lý khoá<br/>MẶC ĐỊNH từ 1/2023"]
        B["SSE-KMS<br/>khoá trong AWS KMS<br/>có log, phân quyền khoá"]
        C["DSSE-KMS<br/>mã hoá 2 lớp bằng KMS"]
        D["SSE-C<br/>bạn gửi khoá kèm<br/>mỗi request"]
    end
    subgraph CLIENT["Mã hoá phía client"]
        E["App mã hoá trước khi upload<br/>S3 chỉ thấy dữ liệu đã mã hoá"]
    end
    SERVER ~~~ CLIENT
```


| Kiểu            | Khi nào chọn                                                     | Đề thi hay hỏi                                                                                                                                           |
| --------------- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **SSE-S3**      | Mặc định, không cần làm gì                                       | Header `x-amz-server-side-encryption: AES256`                                                                                                            |
| **SSE-KMS**     | Cần kiểm soát ai dùng khoá, cần log CloudTrail mỗi lần dùng khoá | Header `aws:kms`.<br>Người đọc cần **cả** `s3:GetObject` **và** `kms:Decrypt`. Nhiều request có thể chạm hạn mức gọi KMS, dùng **S3 Bucket Key** để giảm |
| **SSE-C**       | Công ty bắt buộc tự giữ khoá                                     | Bắt buộc HTTPS. AWS không lưu khoá, mất khoá là mất dữ liệu                                                                                              |
| **Client-side** | Không tin bất kỳ ai ngoài app của mình                           | S3 không biết nội dung                                                                                                                                   |


Mã hoá **trên đường truyền**: dùng HTTPS. Bắt buộc bằng bucket policy `Deny` khi `aws:SecureTransport` là `false`.

---

## 6. Lớp lưu trữ và lifecycle

Dữ liệu càng ít đọc thì nên nằm ở lớp **rẻ tiền lưu, đắt tiền đọc** hơn.

```mermaid
flowchart TD
    STD["S3 Standard<br/>đọc thường xuyên"] --> IA["Standard-IA<br/>ít đọc, cần nhanh"]
    IA --> GIR["Glacier Instant Retrieval<br/>vài lần mỗi quý"]
    GIR --> GFR["Glacier Flexible Retrieval<br/>lấy lại mất phút đến giờ"]
    GFR --> GDA["Glacier Deep Archive<br/>lấy lại mất 12 đến 48 giờ<br/>rẻ nhất"]
    IT["Intelligent-Tiering<br/>S3 tự chuyển lớp<br/>theo cách dùng"]
```


| Lớp                      | Dùng cho                                                       |
| ------------------------ | -------------------------------------------------------------- |
| Standard                 | Dữ liệu đang dùng                                              |
| Intelligent-Tiering      | Không đoán được cách dùng                                      |
| Standard-IA, One Zone-IA | Backup, file ít mở. One Zone chỉ lưu 1 AZ, rẻ hơn, kém bền hơn |
| Glacier (3 lớp)          | Lưu trữ lâu dài, tuân thủ pháp lý                              |


**Lifecycle rule** tự động hoá việc chuyển lớp và xoá:

```mermaid
flowchart LR
    D0["Ngày 0<br/>upload vào logs/"] --> D30["Ngày 30<br/>chuyển Standard-IA"]
    D30 --> D90["Ngày 90<br/>chuyển Glacier"]
    D90 --> D365["Ngày 365<br/>xoá"]
```

Một rule gồm: **phạm vi** (prefix hoặc tag), **transition** (chuyển lớp sau N ngày), **expiration** (xoá sau N ngày), và các mục dọn dẹp như xoá version cũ, huỷ multipart upload dở dang.

---

## 7. Upload file lớn: multipart upload

```mermaid
flowchart LR
    F["File 2 GB"] --> P1["Phần 1"]
    F --> P2["Phần 2"]
    F --> P3["Phần ..."]
    P1 --> S3["S3 ghép lại<br/>CompleteMultipartUpload"]
    P2 --> S3
    P3 --> S3
```


| Ghi nhớ | Chi tiết                                                                                              |
| ------- | ----------------------------------------------------------------------------------------------------- |
| Khi nào | Khuyên dùng từ khoảng **100 MB**. Một lệnh `PutObject` chỉ gửi được tối đa **5 GB**                   |
| Lợi ích | Gửi song song nhanh hơn, phần lỗi chỉ cần gửi lại phần đó                                             |
| Bẫy     | Upload dở dang **vẫn tính tiền** cho các phần đã gửi. Thêm lifecycle rule huỷ multipart chưa hoàn tất |
| Thực tế | `aws s3 cp` và `Upload` trong `@aws-sdk/lib-storage` tự chia phần                                     |


Gửi từ xa (người dùng ở châu lục khác) và cần nhanh hơn: **S3 Transfer Acceleration** đi qua edge location gần người dùng.

---

## 8. Sự kiện: S3 báo khi có file mới

```mermaid
flowchart LR
    U["Upload uploads/a.jpg"] --> S3[("Bucket")]
    S3 -->|"s3:ObjectCreated:*<br/>prefix uploads/"| SQS["SQS queue"]
    S3 --> SNS["SNS topic"]
    S3 --> L["Lambda<br/>tạo ảnh thumbnail"]
    S3 --> EB["EventBridge<br/>lọc phức tạp, nhiều đích"]
```


| Ghi nhớ      | Chi tiết                                                                                                                         |
| ------------ | -------------------------------------------------------------------------------------------------------------------------------- |
| Đích         | SQS, SNS, Lambda, hoặc gửi mọi sự kiện sang EventBridge                                                                          |
| Lọc          | Theo loại sự kiện (`ObjectCreated`, `ObjectRemoved`...) và prefix, suffix                                                        |
| Quyền        | Đích phải **cho phép S3 gửi**: queue policy, topic policy, hoặc Lambda resource policy (bài 2, mục 6)                            |
| Bẫy vòng lặp | Lambda nhận sự kiện từ `uploads/` rồi ghi kết quả **vào cùng prefix** thì tự kích hoạt lại mãi. Ghi sang prefix hoặc bucket khác |
| Đảm bảo      | Gửi **ít nhất một lần**, có thể trùng: code xử lý nên chịu được nhận lặp                                                         |


---

## 9. Hiệu năng


| Ghi nhớ           | Chi tiết                                                                             |
| ----------------- | ------------------------------------------------------------------------------------ |
| Giới hạn          | Mỗi prefix chịu được ít nhất **3.500 request ghi** và **5.500 request đọc** mỗi giây |
| Tăng thông lượng  | Rải dữ liệu ra nhiều prefix, đọc song song bằng byte-range `GET`                     |
| Đọc lặp lại nhiều | Đặt **CloudFront** phía trước để cache                                               |


---

## 10. Best practice


| Nên                                                                         | Vì sao                                                  |
| --------------------------------------------------------------------------- | ------------------------------------------------------- |
| Giữ **Block Public Access** bật, chia sẻ bằng presigned URL hoặc CloudFront | Lộ dữ liệu do bucket public là sự cố S3 phổ biến nhất   |
| Upload từ trình duyệt bằng **presigned URL** ngắn hạn                       | File không đi qua server, key AWS không ra khỏi backend |
| Bật **versioning** cho dữ liệu quan trọng, kèm lifecycle dọn version cũ     | Chống ghi đè, xoá nhầm, mà không tốn tiền mãi           |
| Bắt buộc HTTPS bằng bucket policy                                           | Mã hoá trên đường truyền                                |
| Dùng **SSE-KMS** khi cần kiểm soát và log việc dùng khoá, bật Bucket Key    | Bảo mật cao hơn, giảm chi phí KMS                       |
| Đặt **lifecycle** từ đầu: chuyển lớp, xoá dữ liệu hết hạn, huỷ multipart dở | Tiền S3 tăng âm thầm theo thời gian                     |
| Đặt key có cấu trúc: `<loại>/<id>/<file>`                                   | Dễ phân quyền, lọc sự kiện, đặt lifecycle theo prefix   |
| Không lưu dữ liệu nhạy cảm trong key hoặc metadata                          | Key xuất hiện trong log, URL                            |


---

## 11. Bẫy hay gặp và góc thi DVA-C03

- `aws s3 cp` báo `403 Forbidden` mà không có lý do: lệnh này gọi `HeadObject` trước, không có body. Dùng `aws s3api get-object` để thấy lý do (bạn đã gặp ở bài 2).
- Đọc object mã hoá SSE-KMS bị `AccessDenied` dù có `s3:GetObject`: thiếu `kms:Decrypt`.
- Presigned URL tạo trong Lambda hết hạn sớm hơn thời hạn đã đặt: URL được ký bằng **key tạm thời** của execution role, key hết hạn thì URL hết hạn theo.
- Trình duyệt upload lên S3 bị chặn: thiếu **CORS**.
- "Cần lưu file rẻ nhất, lấy lại trong vài giờ chấp nhận được": Glacier Flexible Retrieval hoặc Deep Archive.
- "Ứng dụng phải xử lý mỗi file ngay sau khi upload": S3 Event Notification sang Lambda hoặc SQS.

---

## 12. Tự kiểm tra

1. Bạn ghi `photos/2026/a.jpg` vào bucket trống. Có cần tạo `photos/` trước không? Console hiển thị gì?
2. Bucket bật versioning. Bạn chạy `aws s3 rm s3://b/report.pdf`. Dữ liệu còn không? Khôi phục thế nào?
3. Backend chạy trên Lambda tạo presigned URL hạn 7 ngày, nhưng người dùng báo URL hết hạn sau vài giờ. Vì sao?
4. Role có `s3:GetObject` trên bucket, object mã hoá bằng SSE-KMS với khoá do bạn tạo. Đọc bị từ chối. Thiếu gì?
5. S3 gửi sự kiện sang SQS queue, nhưng queue không nhận được gì và cũng không có lỗi khi upload. Kiểm tra gì trước?
6. Log ứng dụng: 30 ngày đầu thường xuyên xem, sau đó gần như không ai xem nhưng phải giữ 1 năm. Thiết kế lifecycle thế nào?

<details class="orca-details">
<summary>Đáp án</summary>

1. **Không.** S3 phẳng, `photos/2026/` chỉ là prefix của key. Console tự hiển thị như thư mục.
2. **Còn.** Lệnh xoá không có `versionId` chỉ tạo delete marker. Xoá delete marker đó thì bản cũ hiện lại.
3. URL được ký bằng **key tạm thời** của execution role, URL hết hiệu lực khi key đó hết hạn.
4. Quyền **`kms:Decrypt`** trên khoá KMS, và key policy của khoá phải cho phép.
5. **Queue policy**: queue phải cho phép `s3.amazonaws.com` gọi `sqs:SendMessage` (thường kèm điều kiện `aws:SourceArn` là ARN bucket). Sau đó kiểm tra bộ lọc prefix, suffix.
6. Rule cho prefix `logs/`: chuyển sang Standard-IA (hoặc Glacier Instant Retrieval) sau 30 ngày, có thể chuyển tiếp Glacier sau 90 ngày, xoá sau 365 ngày.

</details>