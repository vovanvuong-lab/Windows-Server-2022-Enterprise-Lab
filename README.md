# 🏢 Enterprise Windows Server 2022 Domain Infrastructure & Automation Lab

Dự án mô phỏng thiết kế, triển khai và vận hành hạ tầng mạng doanh nghiệp (**Enterprise Domain Environment**) trên **Windows Server 2022** và **Windows 11 Enterprise**. Dự án tập trung vào quản trị tập trung Active Directory, tự động hóa quy trình cấp phát tài khoản bằng PowerShell, phân quyền dữ liệu chuẩn **A-G-DL-P** và triển khai bảo mật hệ thống nâng cao qua **Group Policy (GPO)** cùng **Fine-Grained Password Policy (FGPP)**.

## ⚡ Tóm tắt nhanh

| Hạng mục | Công nghệ | Kết quả đạt được |
| :--- | :--- | :--- |
| Hạ tầng lõi | AD DS, DNS, DHCP | Domain `corp.local`, máy trạm nhận IP động và gia nhập domain |
| Tự động hóa | PowerShell + CSV | 1 script tự tạo OU, GG, DL và **12 tài khoản** vào đúng OU/Group; chạy lại vẫn an toàn (idempotent) |
| Phân quyền dữ liệu | A-G-DL-P, NTFS, SMB | Mỗi phòng ban chỉ truy cập được thư mục của mình |
| Quản trị tập trung | GPO, Drive Maps, Security Filtering | Tự động map ổ `Z:`, chặn USB và Control Panel, miễn trừ cho IT |
| Bảo mật mật khẩu | FGPP (PSO) | Nhóm IT bắt buộc mật khẩu ≥ 12 ký tự, khóa tài khoản sau 3 lần sai |

---

## 🗺️ 1. Kiến trúc hệ thống (Network Topology)

![Network Topology](Images/00_network_topology.png)

* **Nền tảng ảo hóa:** VMware Workstation (Mạng nội bộ cô lập `VMnet1 - Host-Only`, tắt DHCP mặc định của VMware để tránh xung đột).
* **Quy hoạch mạng (Subnet):** `192.168.10.0/24` | **Default Gateway:** `192.168.10.1`
* **Máy chủ (`DC01`):** Windows Server 2022 (`192.168.10.10`) — Đảm nhiệm các vai trò:
  * **Active Directory Domain Services (AD DS):** Quản lý tên miền nội bộ `corp.local`.
  * **DNS & DHCP Server:** Phân giải tên miền nội bộ và cấp phát IP động dải `192.168.10.50` – `192.168.10.150`.
  * **File Server:** Lưu trữ và phân quyền dữ liệu tập trung tại `\\DC01\companyData`.
* **Máy trạm (`PC01`):** Windows 11 Enterprise — Nhận IP động qua DHCP (`192.168.10.50`) và gia nhập tên miền `corp.local`.

---

## ⚙️ 2. Chi tiết triển khai & Kết quả kiểm thử

### 🔹 Giai đoạn 1: Hạ tầng mạng cốt lõi (AD DS, DNS & DHCP)
* Nâng cấp máy chủ `DC01` lên Domain Controller cho tên miền `corp.local` tích hợp DNS Server.
* Triển khai DHCP Scope cấp phát IP tự động, Default Gateway và DNS Server cho máy trạm.
* Gia nhập máy trạm `PC01` vào tên miền `corp.local`.

| Cấp phát IP động thành công (`Address Leases`) | Máy trạm gia nhập Domain (`PC01.corp.local`) |
| :---: | :---: |
| ![DHCP Leases](Images/01_dhcp_leases.png) | ![Domain Joined](Images/02_domain_joined.png) |

---

### 🔹 Giai đoạn 2: Tự động hóa PowerShell & Phân quyền chuẩn A-G-DL-P
* **Tự động hóa bằng PowerShell:** Script [`01_Create_AD_users.ps1`](Scripts/01_Create_AD_users.ps1) đọc dữ liệu từ file [`mau_nhan_vien.csv`](Scripts/mau_nhan_vien.csv) và tự lo toàn bộ phần nền, không cần chuẩn bị trước:
  1. Đảm bảo cấu trúc OU tồn tại (`Corp_Departments` → `IT`, `KeToan`, `KinhDoanh`, `NhanSu`); thiếu OU nào thì tự tạo (có bật bảo vệ chống xóa nhầm).
  2. Trong mỗi OU phòng ban, đảm bảo có **Global Group** `GG_<Phòng>_USERS` (chứa User) và **Domain Local Group** `DL_<Phòng>_Modify` (dùng để gán quyền NTFS), đồng thời đưa GG vào DL (**A → G → DL**).
  3. Khởi tạo **12 tài khoản nhân sự**, kiểm tra trùng lặp, đưa user vào đúng OU phòng ban và thêm vào đúng Global Group.
  * Script chạy lại nhiều lần vẫn an toàn (idempotent: đối tượng nào đã có thì bỏ qua), bỏ qua và cảnh báo các dòng CSV không hợp lệ, có báo cáo tổng kết sau mỗi lần chạy.
  * *Cách chạy:* trên `DC01`, dùng tài khoản có quyền tạo OU/Group/User (ví dụ Domain Admin), đặt `mau_nhan_vien.csv` cùng thư mục với script rồi chạy `.\01_Create_AD_users.ps1` (có thể truyền `-CsvPath` nếu để CSV ở nơi khác). Mật khẩu tạm được nhập lúc chạy (không lưu trong script) và phải đạt password policy; user thuộc `GG_IT_USERS` phải đạt thêm FGPP (tối thiểu 12 ký tự).
* **Phân quyền dữ liệu theo mô hình A-G-DL-P:** Thiết lập thư mục chia sẻ `\\DC01\companyData` (gồm 4 thư mục con `IT`, `KeToan`, `KinhDoanh`, `NhanSu`), vô hiệu hóa kế thừa quyền (**Disable Inheritance**), loại bỏ nhóm `Users` mặc định và cấp quyền `Modify` (**P**) cho các Domain Local Groups (`DL_..._Modify`) do script tạo ở bước trên.

**Cấu trúc Active Directory sau khi chạy Script & Đăng nhập kiểm thử trên Client:**

| Cấu trúc OU, User và Group trong ADUC (OU `IT`) | Đăng nhập bằng tài khoản Domain (`Le Thanh Ha`) |
| :---: | :---: |
| ![AD Structure](Images/03_ad_structure.png) | ![Domain Login](Images/04_domain_login_it.png) |

**Cấu hình phân quyền trên thư mục dữ liệu:**

Thư mục `C:\companyData\IT` trên `DC01` chỉ còn các đối tượng được cấp quyền rõ ràng: `DL_IT_Modify`, `Administrators`, `SYSTEM` và `CREATOR OWNER` — nhóm `Users` mặc định đã bị loại bỏ.

![AGDLP Folder Permissions](Images/05_agdlp_folder_permissions.png)

**Kiểm thử phân quyền truy cập dữ liệu (Nhân viên IT `thanhha` đăng nhập trên `PC01`):**

| Truy cập & Tạo file hợp lệ tại thư mục `IT` | Bị chặn truy cập trái phép vào thư mục `KeToan` |
| :---: | :---: |
| ![Allow IT](Images/06_agdlp_allow_it.png) | ![Deny KeToan](Images/07_agdlp_deny_ketoan.png) |

---

### 🔹 Giai đoạn 3: Quản trị tập trung & Bảo mật nâng cao (GPO & FGPP)

#### 1. Tự động ánh xạ ổ đĩa mạng thông minh (Item-Level Targeting)
* Sử dụng **1 GPO duy nhất** (`GPO_AuTo_Map_Drives`) tại mục *User Configuration → Preferences → Windows Settings → Drive Maps*, kết hợp **Item-Level Targeting** theo Security Group để tự động gắn ổ đĩa **`Z:`** trỏ về thư mục dữ liệu của phòng ban mà nhân viên thuộc về khi đăng nhập.
* Ảnh cấu hình bên dưới minh họa mục của phòng **Kinh Doanh** (`\\DC01\companyData\KinhDoanh`, nhãn `DU LIEU KINH DOANH`); các phòng ban còn lại cấu hình tương tự. Ảnh kiểm thử là tài khoản phòng **Nhân Sự**, ổ `Z:` hiển thị đúng nhãn `Du lieu nhan su`.

| Cấu hình Drive Maps trong GPO Editor | Kết quả khi nhân viên Nhân Sự (`kimngan`) đăng nhập |
| :---: | :---: |
| ![GPO Map Drives Config](Images/08_gpo_map_drives_config.png) | ![Auto Map Drive Z](Images/09_gpo_auto_map_drives_result.png) |

#### 2. Siết chặt bảo mật & Ngoại lệ cho đội ngũ IT (Security Filtering)
* Tạo `GPO_SECURITY_HARDENING_NONIT` liên kết ở cấp domain `corp.local` để vô hiệu hóa thiết bị lưu trữ ngoài (**Removable Storage Access: Deny all access**) và khóa truy cập **Control Panel / PC Settings** đối với khối văn phòng.
* Cấu hình quyền **`Deny` ở mục `Apply group policy`** trong tab **Delegation** cho nhóm `GG_IT_USERS` để miễn trừ chính sách khóa cho nhân viên IT.

| Cấu hình chặn thiết bị lưu trữ ngoài (USB) | Cấu hình khóa Control Panel & PC Settings |
| :---: | :---: |
| ![Block USB](Images/10_gpo_block_usb.png) | ![Block Control Panel](Images/11_gpo_block_control_panel.png) |

**Đối chiếu cấu hình ngoại lệ (Delegation) và kết quả thực tế giữa 2 phòng ban:**

| Cấu hình `Deny Apply group policy` cho `GG_IT_USERS` | Nhân viên Nhân Sự (`kimngan`) bị chặn khi mở Settings | Nhân viên IT (`thanhha`) mở Control Panel bình thường |
| :---: | :---: | :---: |
| ![GPO Delegation](Images/12_gpo_delegation_deny_it.png) | ![Restrictions Non-IT](Images/13_gpo_restrictions_nonit.png) | ![Exempt IT Control Panel](Images/14_gpo_exempt_it_cp.png) |

#### 3. Phân tầng chính sách mật khẩu (Fine-Grained Password Policy - FGPP)
* Sử dụng **Active Directory Administrative Center (ADAC)** để tạo đối tượng chính sách mật khẩu **`PSO_IT_Admins_Strict`** (Precedence `10`) áp dụng trực tiếp cho nhóm `GG_IT_USERS`, với các thông số chính:

| Thông số | Giá trị |
| :--- | :--- |
| Độ dài mật khẩu tối thiểu | **12 ký tự** (chặt hơn chính sách mật khẩu mặc định của domain) |
| Lịch sử mật khẩu | Ghi nhớ **24** mật khẩu gần nhất |
| Yêu cầu độ phức tạp | Bật (`Password must meet complexity requirements`) |
| Tuổi mật khẩu | Tối thiểu **1** ngày / Tối đa **42** ngày |
| Ngưỡng khóa tài khoản | Sai tối đa **3** lần đăng nhập |
| Reset bộ đếm đăng nhập sai sau | **15** phút |
| Thời gian khóa tài khoản | **15** phút |

| Đối tượng `PSO_IT_Admins_Strict` trong Password Settings Container | Chi tiết thiết lập PSO & nhóm áp dụng (`GG_IT_USERS`) |
| :---: | :---: |
| ![FGPP PSO Container](Images/15_fgpp_pso_container.png) | ![FGPP PSO Settings](Images/16_fgpp_pso_settings.png) |

**Kiểm thử trên máy trạm với tài khoản IT:**

| Hệ thống từ chối khi đổi mật khẩu không đạt yêu cầu PSO | Tài khoản `Le Thanh Ha` bị khóa (`locked out`) sau khi nhập sai quá ngưỡng 3 lần |
| :---: | :---: |
| ![FGPP Password Reject](Images/17_fgpp_password_reject.png) | ![FGPP Account Lockout](Images/18_fgpp_account_lockout.png) |

---

## 🛠️ 3. Sự cố thực tế đã xử lý (Troubleshooting Log)

1. **Tài khoản bị vô hiệu hóa (`Account has been disabled`) sau khi khởi tạo hàng loạt:**
   * *Nguyên nhân:* Mật khẩu tạm thời ban đầu đặt quá ngắn (`123`), vi phạm chính sách *Password Complexity Policy* mặc định của Windows Server nên hệ thống từ chối gán mật khẩu và tự động khóa tài khoản.
   * *Khắc phục:* Sử dụng PowerShell (`Set-ADAccountPassword` kết hợp `Enable-ADAccount`) để đặt lại mật khẩu đạt chuẩn và kích hoạt đồng loạt tài khoản.
   * *Vì sao có lỗi này:* `New-ADUser` tạo đối tượng user trước rồi mới gán mật khẩu. Nếu bước gán mật khẩu bị từ chối (không đạt Password Policy hoặc FGPP), user vẫn tồn tại trong AD ở trạng thái bị vô hiệu hóa. Lần chạy sau sẽ báo "user đã tồn tại" nhưng tài khoản không đăng nhập được.
   * *Cải tiến trong script hiện tại (rollback):* khi tạo user thất bại, script kiểm tra và **tự xóa tài khoản dở dang**, ghi cảnh báo kèm gợi ý "dùng mật khẩu đạt chuẩn rồi chạy lại", đồng thời đếm riêng vào mục `RolledBack` trong bảng tổng kết. Nhờ vậy AD không bị để lại user lỗi, các dòng CSV còn lại vẫn được xử lý bình thường và chỉ cần chạy lại script sau khi đổi mật khẩu.
2. **Lỗi đường dẫn UNC khi cấu hình Mapped Drive qua GPO:**
   * *Nguyên nhân:* Sai chính tả tên thư mục chia sẻ trong cấu hình Drive Maps (`compannyData` thay vì `companyData`) khiến máy trạm không phân giải được đường dẫn ổ `Z:`.
   * *Khắc phục:* Hiệu chỉnh lại đường dẫn UNC chuẩn xác và cập nhật chính sách trên máy trạm bằng lệnh `gpupdate /force` kèm kiểm tra bằng `gpresult /r`.

---

## 📁 4. Cấu trúc thư mục dự án

```text
Windows-Server-2022-Enterprise-Lab/
├── README.md
├── Scripts/
│   ├── 01_Create_AD_users.ps1      # Tạo OU, Group và user AD hàng loạt từ CSV
│   └── mau_nhan_vien.csv           # Dữ liệu mẫu 12 nhân viên
└── Images/                         # Đánh số theo thứ tự xuất hiện trong README
    ├── 00_network_topology.png
    ├── 01–02   Giai đoạn 1: DHCP, Domain Join
    ├── 03–07   Giai đoạn 2: AD structure, A-G-DL-P
    ├── 08–14   Giai đoạn 3: GPO (Map Drives, USB, Control Panel, Delegation)
    └── 15–18   Giai đoạn 3: FGPP (PSO, Password Reject, Account Lockout)
```
