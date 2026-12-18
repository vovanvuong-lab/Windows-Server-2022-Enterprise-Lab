<#
.SYNOPSIS
    Tao cau truc OU/Group va tao hang loat user AD tu file CSV (mo hinh A-G-DL-P).

.DESCRIPTION
    Chi can 1 script: neu OU hoac Group chua co thi script tu tao, khong can chuan bi truoc.

    Cau truc duoc dam bao ton tai (doi tuong nao da co thi bo qua):
      corp.local
      \-- Corp_Departments                    (OU cha)
          \-- <OU phong ban>                  (vd: IT, KeToan, KinhDoanh, NhanSu)
              |-- GG_<Phong>_USERS            (Global Group - chua User)
              \-- DL_<Phong>_Modify           (Domain Local Group - dung de gan quyen NTFS)

    Moi GG duoc them vao DL tuong ung (A -> G -> DL). Buoc P (gan quyen Modify
    cho DL tren thu muc chia se) lam thu cong tren File Server.

    Voi moi dong trong CSV, script:
      1. Dam bao OU cha, OU phong ban, Global Group, Domain Local Group da ton tai.
      2. Tao user neu chua ton tai (bat buoc doi mat khau o lan dang nhap dau).
      3. Them user vao Global Group neu chua la thanh vien.

    Ten Global Group lay tu cot Group cua CSV; ten Domain Local Group la
    DL_<OU>_Modify (vd: OU IT -> DL_IT_Modify).

    Script chay lai nhieu lan van an toan (idempotent).
    Neu tao user that bai (vd: mat khau khong dat password policy cua domain),
    script xoa tai khoan do de tranh de lai user bi disabled.
    (Ly do: New-ADUser tao doi tuong truoc roi moi gan mat khau; neu buoc gan mat khau
    bi tu choi, user van ton tai o trang thai disabled. Script rollback va dem vao
    muc RolledBack trong bang tong ket.)

.PARAMETER CsvPath
    Duong dan file CSV. Mac dinh: mau_nhan_vien.csv cung thu muc voi script.

.PARAMETER ParentOUName
    Ten OU cha chua cac OU phong ban. Mac dinh: Corp_Departments.

.PARAMETER Delimiter
    Ky tu phan cach cua CSV. Mac dinh: ';'

.PARAMETER Password
    Mat khau tam thoi (SecureString). Neu bo trong, script se hoi.

.EXAMPLE
    .\01_Create_AD_users.ps1

.EXAMPLE
    .\01_Create_AD_users.ps1 -CsvPath C:\Lab2\mau_nhan_vien.csv

.NOTES
    - Chay tren DC01 bang tai khoan co quyen tao OU, Group va User (vd: Domain Admin).
    - Mat khau tam thoi phai dat password policy cua domain. FGPP chua ap dung luc tao
      user vi user duoc them vao group sau do; voi GG_IT_USERS (>= 12 ky tu), FGPP
      ap dung tu lan doi mat khau o lan dang nhap dau tien.
    - File chi dung ky tu ASCII de tranh loi ma hoa tren Windows PowerShell 5.1.
#>

#Requires -Modules ActiveDirectory

[CmdletBinding()]
param(
    [string]       $CsvPath      = (Join-Path $PSScriptRoot 'mau_nhan_vien.csv'),
    [string]       $ParentOUName = 'Corp_Departments',
    [string]       $Delimiter    = ';',
    [securestring] $Password
)

$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

$Stats = [ordered]@{ StructureCreated = 0; Created = 0; Existing = 0; AddedToGroup = 0; RolledBack = 0; Skipped = 0; Failed = 0 }

# ---------- Ham tro giup ----------
function ConvertTo-FilterSafe {
    param([string]$Text)
    return $Text -replace "'", "''"
}

# Dam bao OU ton tai duoi $Path (1 cap); chua co thi tao.
function Confirm-OU {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Path
    )

    $safeName = ConvertTo-FilterSafe $Name
    $ou = Get-ADOrganizationalUnit -Filter "Name -eq '$safeName'" -SearchBase $Path -SearchScope OneLevel

    if ($ou) {
        Write-Host "OU da ton tai   : $Name" -ForegroundColor DarkGray
        return $ou
    }

    $ou = New-ADOrganizationalUnit -Name $Name -Path $Path -ProtectedFromAccidentalDeletion $true -PassThru
    Write-Host "Da tao OU       : $Name" -ForegroundColor Green
    $Stats.StructureCreated++
    return $ou
}

# Dam bao Group ton tai trong OU $Path; chua co thi tao.
function Confirm-Group {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [ValidateSet('Global', 'DomainLocal')] [string] $Scope,
        [Parameter(Mandatory)] [string] $Path,
        [string] $Description = ''
    )

    $safeName = ConvertTo-FilterSafe $Name
    $group = Get-ADGroup -Filter "Name -eq '$safeName'" -SearchBase $Path -SearchScope OneLevel

    if ($group) {
        Write-Host "Group da co     : $Name" -ForegroundColor DarkGray
        return $group
    }

    $group = New-ADGroup -Name $Name -SamAccountName $Name `
        -GroupScope $Scope -GroupCategory Security `
        -Path $Path -Description $Description -PassThru
    Write-Host "Da tao Group    : $Name ($Scope)" -ForegroundColor Green
    $Stats.StructureCreated++
    return $group
}

# Dam bao OU phong ban + GG + DL ton tai va GG da nam trong DL (A -> G -> DL).
# Tra ve OU va GG de tao user. Ket qua duoc nho lai nen moi phong ban chi xu ly 1 lan.
$DeptCache = @{}
function Initialize-Department {
    param(
        [Parameter(Mandatory)] [string] $OUName,
        [Parameter(Mandatory)] [string] $GroupName,
        [Parameter(Mandatory)] $ParentOU
    )

    $key = "$OUName|$GroupName"
    if ($DeptCache.ContainsKey($key)) { return $DeptCache[$key] }

    $ou = Confirm-OU -Name $OUName -Path $ParentOU.DistinguishedName

    $gg = Confirm-Group -Name $GroupName -Scope Global -Path $ou.DistinguishedName `
        -Description "Nhan vien phong $OUName (Global group - chua User)"

    $dl = Confirm-Group -Name "DL_${OUName}_Modify" -Scope DomainLocal -Path $ou.DistinguishedName `
        -Description "Quyen Modify tren thu muc $OUName (Domain Local group - gan quyen NTFS)"

    $dlMembers = (Get-ADGroup -Identity $dl -Properties Members).Members
    if ($dlMembers -notcontains $gg.DistinguishedName) {
        Add-ADGroupMember -Identity $dl -Members $gg
        Write-Host "Da them $($gg.Name) vao $($dl.Name)" -ForegroundColor Cyan
        $Stats.StructureCreated++
    }

    $result = [pscustomobject]@{ OU = $ou; Group = $gg }
    $DeptCache[$key] = $result
    return $result
}

# ---------- Kiem tra dau vao ----------
if (-not (Test-Path -LiteralPath $CsvPath)) {
    throw "Khong tim thay file CSV: $CsvPath"
}

$Employees = @(Import-Csv -Path $CsvPath -Delimiter $Delimiter -Encoding UTF8)
if ($Employees.Count -eq 0) {
    throw "File CSV khong co du lieu: $CsvPath"
}

$RequiredColumns = 'SamAccountName', 'GivenName', 'Surname', 'DisplayName', 'Department', 'OU', 'Group', 'Title'
$MissingColumns  = $RequiredColumns | Where-Object { $_ -notin $Employees[0].PSObject.Properties.Name }
if ($MissingColumns) {
    throw "CSV thieu cot: $($MissingColumns -join ', '). Kiem tra lai -Delimiter (hien tai: '$Delimiter')."
}

if (-not $Password) {
    $Password = Read-Host 'Nhap mat khau tam thoi cho User' -AsSecureString
}

$Domain   = Get-ADDomain
$DomainDN = $Domain.DistinguishedName
$DNSName  = $Domain.DNSRoot

# OU cha: chua co thi tao
$ParentOU = Confirm-OU -Name $ParentOUName -Path $DomainDN

# ---------- Xu ly tung nhan vien ----------
foreach ($Employee in $Employees) {

    $Username = $Employee.SamAccountName

    # SamAccountName toi da 20 ky tu; chi cho phep ky tu an toan
    if ($Username -notmatch '^[A-Za-z0-9._-]{1,20}$') {
        Write-Warning "SamAccountName khong hop le, bo qua: '$Username'"
        $Stats.Skipped++
        continue
    }

    if ([string]::IsNullOrWhiteSpace($Employee.OU) -or [string]::IsNullOrWhiteSpace($Employee.Group)) {
        Write-Warning "[$Username] Thieu OU hoac Group trong CSV, bo qua."
        $Stats.Skipped++
        continue
    }

    try {
        # OU phong ban + Global Group (tu tao neu chua co)
        $Dept  = Initialize-Department -OUName $Employee.OU -GroupName $Employee.Group -ParentOU $ParentOU
        $OU    = $Dept.OU
        $Group = $Dept.Group

        # Tao user neu chua co
        $User = Get-ADUser -Filter "SamAccountName -eq '$Username'" -Properties MemberOf

        if (-not $User) {
            try {
                New-ADUser `
                    -Name                  $Employee.DisplayName `
                    -GivenName             $Employee.GivenName `
                    -Surname               $Employee.Surname `
                    -DisplayName           $Employee.DisplayName `
                    -SamAccountName        $Username `
                    -UserPrincipalName     "$Username@$DNSName" `
                    -Department            $Employee.Department `
                    -Title                 $Employee.Title `
                    -Path                  $OU.DistinguishedName `
                    -AccountPassword       $Password `
                    -Enabled               $true `
                    -ChangePasswordAtLogon $true
            }
            catch {
                # Neu AD lo tao user nhung gan mat khau that bai thi user bi ton tai o trang thai disabled.
                # Don dep de lan chay sau khong bi "User da ton tai" nhung khong dang nhap duoc.
                $Leftover = Get-ADUser -Filter "SamAccountName -eq '$Username'"
                if ($Leftover) {
                    Remove-ADUser -Identity $Leftover -Confirm:$false
                    $Stats.RolledBack++
                    Write-Warning "[$Username] Da xoa tai khoan loi (co the do mat khau khong dat password policy cua domain). Hay dung mat khau dat chuan roi chay lai script."
                }
                throw
            }

            Write-Host "Da tao User: $Username" -ForegroundColor Green
            $Stats.Created++
            $User = Get-ADUser -Identity $Username -Properties MemberOf
        }
        else {
            Write-Host "User da ton tai: $Username" -ForegroundColor Yellow
            $Stats.Existing++
        }

        # Them vao Group neu chua la thanh vien
        if ($User.MemberOf -notcontains $Group.DistinguishedName) {
            Add-ADGroupMember -Identity $Group -Members $User
            Write-Host "Da them $Username vao $($Group.Name)" -ForegroundColor Cyan
            $Stats.AddedToGroup++
        }
        else {
            Write-Host "$Username da nam trong $($Group.Name)" -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Warning "[$Username] Loi: $($_.Exception.Message)"
        $Stats.Failed++
    }
}

# ---------- Tong ket ----------
Write-Host "`n===== TONG KET =====" -ForegroundColor Green
$Stats.GetEnumerator() | ForEach-Object { Write-Host ("{0,-16}: {1}" -f $_.Key, $_.Value) }

if ($Stats.Failed -gt 0 -or $Stats.Skipped -gt 0) {
    Write-Host "`nCo dong bi bo qua hoac loi - xem cac canh bao o tren." -ForegroundColor Yellow
}
else {
    Write-Host "`nHOAN THANH!" -ForegroundColor Green
}
