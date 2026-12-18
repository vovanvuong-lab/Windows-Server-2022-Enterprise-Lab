# 🏢 Enterprise Windows Server 2022 Domain Infrastructure & Automation Lab

Dự án mô phỏng thiết kế, triển khai và vận hành hạ tầng mạng doanh nghiệp (**Enterprise Domain Environment**) trên **Windows Server 2022** và **Windows 11 Enterprise**. Dự án tập trung vào quản trị tập trung Active Directory, tự động hóa quy trình cấp phát tài khoản bằng PowerShell, phân quyền dữ liệu chuẩn **A-G-DL-P** và triển khai bảo mật hệ thống nâng cao qua **Group Policy (GPO)** cùng **Fine-Grained Password Policy (FGPP)**. Hạ tầng File Server được bổ sung quản lý dung lượng và loại file bằng **FSRM**, khôi phục dữ liệu bằng **Shadow Copy** và **Windows Server Backup**, cùng giám sát truy cập file bằng **Audit**.

## ⚡ Tóm tắt nhanh

| Hạng mục | Công nghệ | Kết quả đạt được |
| :--- | :--- | :--- |
| Hạ tầng lõi | AD DS, DNS, DHCP | Domain `corp.local`, máy trạm nhận IP động và gia nhập domain |
| Tự động hóa | PowerShell + CSV | 1 script tự tạo OU, GG, DL và **12 tài khoản** vào đúng OU/Group; chạy lại vẫn an toàn (idempotent) |
| Phân quyền dữ liệu | A-G-DL-P, NTFS, SMB | Mỗi phòng ban chỉ truy cập được thư mục của mình |
| Quản trị tập trung | GPO, Drive Maps, Security Filtering | Tự động map ổ `Z:`, chặn USB và Control Panel, miễn trừ cho IT |
| Bảo mật mật khẩu | FGPP (PSO) | Nhóm IT bắt buộc mật khẩu ≥ 12 ký tự, khóa tài khoản sau 3 lần sai |
| Quản lý dung lượng & loại file | FSRM (Quota, File Screening) | Quota cứng **500 MB** cho mỗi thư mục phòng ban; chặn file âm thanh/video và file thực thi, riêng IT được phép chạy file thực thi |
| Khôi phục dữ liệu | Shadow Copy, Windows Server Backup | Người dùng tự khôi phục file bị xóa qua *Previous Versions*; sao lưu `companyData` sang ổ riêng và khôi phục thành công |
| Giám sát truy cập | Advanced Audit Policy (GPO) + SACL | Ghi lại tài khoản và file bị thao tác trong thư mục Nhân Sự (Event ID 4663) |

---

## 🗺️ 1. Kiến trúc hệ thống (Network Topology)

![Network Topology](Images/00_network_topology.png)

* **Nền tảng ảo hóa:** VMware Workstation (Mạng nội bộ cô lập `VMnet1 - Host-Only`, tắt DHCP mặc định của VMware để tránh xung đột).
* **Quy hoạch mạng (Subnet):** `192.168.10.0/24` | **Default Gateway:** `192.168.10.1`
* **Máy chủ (`DC01`):** Windows Server 2022 (`192.168.10.10`) — Đảm nhiệm các vai trò:
  * **Active Directory Domain Services (AD DS):** Quản lý tên miền nội bộ `corp.local`.
  * **DNS & DHCP Server:** Phân giải tên miền nội bộ và cấp phát IP động dải `192.168.10.50` – `192.168.10.150`.
  * **File Server:** Lưu trữ và phân quyền dữ liệu tập trung tại `\\DC01\companyData`. Bổ sung **File Server Resource Manager (FSRM)** để quản lý dung lượng và loại file.
  * **Bảo vệ dữ liệu:** Bật **Shadow Copy** trên ổ `C:` và dùng tính năng **Windows Server Backup** để sao lưu `companyData` sang ổ ảo riêng `E:` (10 GB).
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
  * *Cách chạy:* trên `DC01`, dùng tài khoản có quyền tạo OU/Group/User (ví dụ Domain Admin), đặt `mau_nhan_vien.csv` cùng thư mục với script rồi chạy `.\01_Create_AD_users.ps1` (có thể truyền `-CsvPath` nếu để CSV ở nơi khác). Mật khẩu tạm được nhập lúc chạy (không lưu trong script) và phải đạt password policy của domain. FGPP chưa áp dụng ở bước này vì user chỉ được thêm vào Global Group sau khi tạo; user thuộc `GG_IT_USERS` phải đặt mật khẩu đạt FGPP (tối thiểu 12 ký tự) từ lần đổi mật khẩu ở lần đăng nhập đầu tiên.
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

### 🔹 Giai đoạn 4: Quản lý dung lượng, khôi phục dữ liệu & giám sát truy cập (FSRM, Shadow Copy, Audit, Backup)

Giai đoạn này mở rộng vai trò File Server của `DC01`, tập trung vào thư mục dùng chung `C:\companyData`.

#### 1. Quản lý dung lượng và loại file bằng FSRM
* **Quota:** tạo template `Quota_PhongBan_500MB` (**Hard quota 500 MB**, cảnh báo ở ngưỡng 80% ghi vào Event Log) và áp dụng bằng **Auto Apply Quota** trên `C:\companyData`, nên mỗi thư mục phòng ban đều nhận quota riêng.
* **File Screening:** áp template `Block_Media_Exe` (**Active screening**) lên `C:\companyData` để chặn nhóm *Audio and Video Files* và *Executable Files*.
* **Ngoại lệ cho IT:** tạo **File Screen Exception** tại `C:\companyData\IT` cho phép *Executable Files*, khớp với việc nhóm IT được miễn trừ ở các chính sách GPO.

| Quota template `Quota_PhongBan_500MB` | File Screen `Block_Media_Exe` trên `companyData` | Ngoại lệ cho thư mục `IT` |
| :---: | :---: | :---: |
| ![FSRM Quota Template](Images/19_fsrm_quota_template.png) | ![FSRM File Screen](Images/20_fsrm_file_screen.png) | ![FSRM Exception IT](Images/21_fsrm_file_screen_exception_it.png) |

**Kiểm thử trên máy trạm `PC01`:**

| Nhân Sự (`kimngan`) đổi đuôi file thành `.mp3` bị chặn | Nhân viên IT tạo file `.exe` thành công nhờ ngoại lệ | Sao chép dữ liệu vượt hạn mức 500 MB bị từ chối |
| :---: | :---: | :---: |
| ![Block mp3](Images/22_fsrm_block_rename_mp3_nhansu.png) | ![IT exe allowed](Images/23_fsrm_it_exe_allowed.png) | ![Quota exceeded](Images/24_fsrm_quota_exceeded.png) |

#### 2. Khôi phục file bị xóa bằng Shadow Copy
* Bật Shadow Copy trên ổ `C:` của `DC01` (nơi chứa `companyData`), giới hạn dung lượng snapshot **2048 MB**. Lịch mặc định chụp lúc **7:00 sáng từ thứ Hai đến thứ Sáu**; thêm snapshot thủ công bằng *Create Now*.
* Nhân viên tự khôi phục file bằng tab **Previous Versions** trên máy trạm, không cần nhờ IT. Khi khôi phục, dùng **Open** rồi sao chép file ra thay vì nút *Restore*, vì *Restore* thay thế cả thư mục bằng bản cũ và không hoàn tác được.

| Cấu hình dung lượng và lịch chụp | Danh sách snapshot của ổ `C:` |
| :---: | :---: |
| ![Shadow Copy Settings](Images/25_shadowcopy_settings_schedule.png) | ![Shadow Copy Snapshots](Images/26_shadowcopy_snapshot_list.png) |

| File gốc trong `Z:` (`kimngan`) trước khi xóa | Mở bản snapshot trong *Previous Versions* để lấy lại file |
| :---: | :---: |
| ![Original File](Images/27_shadowcopy_original_file.png) | ![Previous Version Open](Images/28_shadowcopy_previous_version_open.png) |

> 📝 **Ghi chú:** file đã bị xóa khỏi `Z:` trước khi mở snapshot; cửa sổ phía sau ở ảnh thứ hai là `Z:` sau khi file được kéo về. Đồng hồ của `PC01` và `DC01` đang khác múi giờ nên giờ file và giờ snapshot không khớp trực tiếp, nhưng thứ tự thực hiện vẫn đúng: tạo file → chụp snapshot → xóa → khôi phục.

#### 3. Giám sát truy cập file bằng Audit
* Tạo GPO `GPO_Audit_Fileserver` liên kết vào OU **Domain Controllers** (nơi chứa tài khoản máy `DC01`) và bật **Audit File System** (*Success* và *Failure*) tại *Computer Configuration → Policies → Windows Settings → Security Settings → Advanced Audit Policy Configuration → Object Access*.
* Đặt **SACL** (tab *Auditing*) cho thư mục `C:\companyData\NhanSu`: principal `Everyone`, loại *Success*, áp dụng *This folder, subfolders and files*, theo dõi các thao tác đọc, xóa và xem quyền.
* GPO bật tính năng ghi log của máy chủ, còn SACL chỉ định thư mục nào cần theo dõi; thiếu một trong hai thì không có log.

| GPO audit liên kết vào OU Domain Controllers | Bật *Audit File System* (Success + Failure) |
| :---: | :---: |
| ![Audit GPO Linked](Images/29_audit_gpo_linked_dc_ou.png) | ![Audit File System Policy](Images/30_audit_file_system_policy.png) |

**Kiểm thử:** `kimngan` tạo và xóa file `audit_test.txt` trong thư mục Nhân Sự, sau đó lọc **Event ID 4663** trong log *Security* của `DC01` để xem tài khoản thực hiện và đường dẫn file.

| SACL trên thư mục `NhanSu` | Xóa file `audit_test.txt` trên `PC01` | Sự kiện 4663 ghi lại `CORP\kimngan` và đường dẫn file |
| :---: | :---: | :---: |
| ![Audit SACL](Images/31_audit_sacl_nhansu.png) | ![Audit Delete Test](Images/32_audit_delete_test_file.png) | ![Audit Event 4663](Images/33_audit_event_4663.png) |

#### 4. Sao lưu và khôi phục bằng Windows Server Backup
* Thêm ổ ảo **10 GB** vào `DC01`, khởi tạo và định dạng NTFS thành ổ `E:` (nhãn `Backup`) để lưu bản sao, tách khỏi ổ chứa dữ liệu nguồn.
* Cài tính năng **Windows Server Backup**, chọn **Backup Once** → **Custom** và sao lưu thư mục `C:\companyData` sang ổ `E:`.
* Phạm vi sao lưu chỉ gồm thư mục dùng chung `companyData`; không sao lưu System State/Active Directory để tránh rủi ro khi khôi phục Domain Controller.

| Thêm ổ ảo 10 GB cho `DC01` | Ổ `Backup (E:)` trong Disk Management |
| :---: | :---: |
| ![Add Virtual Disk](Images/34_backup_add_virtual_disk.png) | ![Disk Management](Images/35_backup_disk_management_e_drive.png) |

**Kiểm thử khôi phục:** tạo thư mục thử `testbackup` chứa file `NOTE.txt` trong `companyData`, chạy backup, xóa thư mục thử rồi khôi phục từ bản sao. Cách này tránh làm ảnh hưởng quyền NTFS, quota và audit của các thư mục phòng ban đang dùng.

| Thư mục thử `testbackup` trước khi sao lưu | Chọn `C:\companyData` làm nguồn sao lưu | Sao lưu thành công |
| :---: | :---: | :---: |
| ![Test Folder](Images/36_backup_test_folder_before_delete.png) | ![Select Items](Images/37_backup_select_companydata.png) | ![Backup Successful](Images/38_backup_successful.png) |

| Sau khi xóa: `companyData` không còn thư mục thử | Khôi phục từ ổ `E:` hoàn tất (*Successful*) |
| :---: | :---: |
| ![After Delete](Images/39_backup_companydata_after_delete.png) | ![Recovery Successful](Images/40_backup_recovery_successful.png) |

#### 5. Vai trò của từng lớp bảo vệ dữ liệu

| Công cụ | Vai trò | Khi nào dùng |
| :--- | :--- | :--- |
| **FSRM** | Kiểm soát dung lượng và loại file đang lưu | Ngăn thư mục bị đầy hoặc chứa file không cho phép |
| **Shadow Copy** | Snapshot cùng ổ đĩa, người dùng tự khôi phục | Xóa nhầm hoặc sửa đè một file |
| **Audit** | Ghi lại ai thao tác trên file nào | Truy vết khi có file bị xóa hoặc sửa |
| **Backup** | Bản sao ở ổ riêng, do quản trị viên khôi phục | Mất cả thư mục hoặc hỏng ổ đĩa |

---

## 🛠️ 3. Sự cố thực tế đã xử lý (Troubleshooting Log)

1. **Tài khoản bị vô hiệu hóa (`Account has been disabled`) sau khi khởi tạo hàng loạt:**
   * *Nguyên nhân:* Mật khẩu tạm thời ban đầu đặt quá ngắn (`123`), vi phạm chính sách *Password Complexity Policy* mặc định của Windows Server nên hệ thống từ chối gán mật khẩu và để tài khoản ở trạng thái vô hiệu hóa (disabled).
   * *Khắc phục:* Sử dụng PowerShell (`Set-ADAccountPassword` kết hợp `Enable-ADAccount`) để đặt lại mật khẩu đạt chuẩn và kích hoạt đồng loạt tài khoản.
   * *Vì sao có lỗi này:* `New-ADUser` tạo đối tượng user trước rồi mới gán mật khẩu. Nếu bước gán mật khẩu bị từ chối (không đạt Password Policy của domain), user vẫn tồn tại trong AD ở trạng thái bị vô hiệu hóa. Lần chạy sau sẽ báo "user đã tồn tại" nhưng tài khoản không đăng nhập được.
   * *Cải tiến trong script hiện tại (rollback):* khi tạo user thất bại, script kiểm tra và **tự xóa tài khoản dở dang**, ghi cảnh báo kèm gợi ý "dùng mật khẩu đạt chuẩn rồi chạy lại", đồng thời ghi nhận vào mục `RolledBack` (và cả `Failed`) trong bảng tổng kết. Nhờ vậy AD không bị để lại user lỗi (với điều kiện tài khoản chạy script có quyền xóa user), các dòng CSV còn lại vẫn được xử lý bình thường và chỉ cần chạy lại script sau khi đổi mật khẩu.
2. **Lỗi đường dẫn UNC khi cấu hình Mapped Drive qua GPO:**
   * *Nguyên nhân:* Sai chính tả tên thư mục chia sẻ trong cấu hình Drive Maps (`compannyData` thay vì `companyData`) khiến máy trạm không phân giải được đường dẫn ổ `Z:`.
   * *Khắc phục:* Hiệu chỉnh lại đường dẫn UNC chuẩn xác và cập nhật chính sách trên máy trạm bằng lệnh `gpupdate /force` kèm kiểm tra bằng `gpresult /r`.
3. **`Access Denied` khi nhân viên Nhân Sự tạo file trong ổ `Z:` lúc kiểm thử FSRM:**
   * *Hiện tượng:* tài khoản `kimngan` tạo file `.txt` (loại file không bị chặn) vẫn nhận thông báo *Destination Folder Access Denied*; ổ `Z:` hiển thị còn trống 499 MB trên tổng 500 MB nên không phải do quota.
   * *Nguyên nhân:* thư mục `C:\companyData\NhanSu` chưa được cấp quyền `Modify` cho `DL_NhanSu_Modify` (tab *Security* chỉ có `CREATOR OWNER`, `Authenticated Users`, `SYSTEM` và `Administrators`), tức bước **P** của A-G-DL-P chưa hoàn tất ở thư mục này. Log `SRMSVC` trong Event Viewer không ghi nhận sự kiện chặn file, giúp loại trừ FSRM.
   * *Khắc phục:* thêm `DL_NhanSu_Modify` với quyền `Modify` cho thư mục `NhanSu`, rà lại quyền của 3 thư mục còn lại, rồi đăng xuất và đăng nhập lại `kimngan` trên `PC01` để nhận quyền mới.
   * *Bài học:* thông báo `Access Denied` có thể đến từ quyền NTFS, quyền share hoặc FSRM; cần kiểm tra Event Viewer và quyền thư mục để xác định đúng nguồn lỗi trước khi sửa.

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
    ├── 15–18   Giai đoạn 3: FGPP (PSO, Password Reject, Account Lockout)
    ├── 19–24   Giai đoạn 4: FSRM (Quota, File Screen, Exception, kiểm thử)
    ├── 25–28   Giai đoạn 4: Shadow Copy (cấu hình, snapshot, khôi phục file)
    ├── 29–33   Giai đoạn 4: Audit (GPO, SACL, sự kiện 4663)
    └── 34–40   Giai đoạn 4: Windows Server Backup (ổ sao lưu, backup, khôi phục)
```
