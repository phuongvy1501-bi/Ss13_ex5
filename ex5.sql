/* =============================================================
PHẦN A: PHÂN TÍCH KIẾN TRÚC TRIGGER
1. Sự kiện kích hoạt:
   - Thời điểm: BEFORE. Vì hệ thống cần kiểm tra trạng thái và số dư ví trước khi 
     ghi dữ liệu vào bảng Service_Usages. Nếu vi phạm ràng buộc (khóa/thiếu tiền), 
     ta phải chặn giao dịch ngay lập tức trước khi nó ghi xuống đĩa cứng. Ngoài ra, 
     thời điểm BEFORE mới cho phép tự động gán giá trị vào cột NEW.actual_price.
   - Sự kiện: INSERT. Kích hoạt ngay khi y tá thêm mới một dịch vụ y tế được chỉ định.

2. Các biến cục bộ sử dụng:
   - v_service_price: Lưu đơn giá dịch vụ tra cứu từ bảng Services.
   - v_wallet_balance: Lưu số dư tài khoản tra cứu từ bảng Wallets.
   - v_wallet_status: Lưu trạng thái ví (Active/Inactive) từ bảng Wallets.
=============================================================
*/

-- PHẦN B: TRIỂN KHAI CODE & KIỂM THỬ

-- 1. KHỞI TẠO CẤU TRÚC DATABASE VÀ BẢNG MẪU
CREATE DATABASE IF NOT EXISTS RikkeiClinicDB;
USE RikkeiClinicDB;

CREATE TABLE IF NOT EXISTS Patients (
    patient_id INT PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    phone VARCHAR(15) UNIQUE NOT NULL,
    date_of_birth DATE
);

CREATE TABLE IF NOT EXISTS Services (
    service_id INT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    price DECIMAL(18,2) NOT NULL
);

CREATE TABLE IF NOT EXISTS Wallets (
    patient_id INT PRIMARY KEY,
    balance DECIMAL(18,2) NOT NULL DEFAULT 0,
    status VARCHAR(20) NOT NULL DEFAULT 'Active',
    FOREIGN KEY (patient_id) REFERENCES Patients(patient_id)
);

CREATE TABLE IF NOT EXISTS Service_Usages (
    usage_id INT AUTO_INCREMENT PRIMARY KEY,
    patient_id INT NOT NULL,
    service_id INT NOT NULL,
    actual_price DECIMAL(18,2) DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (patient_id) REFERENCES Patients(patient_id),
    FOREIGN KEY (service_id) REFERENCES Services(service_id)
);

-- 2. CHÈN DỮ LIỆU MẪU ĐỂ KIỂM THỬ
-- Làm sạch dữ liệu cũ trước khi insert
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE Service_Usages;
TRUNCATE TABLE Wallets;
TRUNCATE TABLE Services;
TRUNCATE TABLE Patients;
SET FOREIGN_KEY_CHECKS = 1;

INSERT INTO Patients (patient_id, full_name, phone, date_of_birth) VALUES
(1, 'Nguyen Van An', '0901111222', '1990-05-15'),
(2, 'Tran Thi Binh', '0912222333', '1985-08-20'),
(3, 'Le Hoang Cuong', '0923333444', '2000-12-01');

INSERT INTO Services (service_id, name, price) VALUES
(1, 'Sieu am o bung', 200000.00),
(2, 'Xet nghiem mau', 150000.00),
(3, 'Chup X-Quang', 250000.00);

INSERT INTO Wallets (patient_id, balance, status) VALUES
(1, 500000.00, 'Active'),    -- Case 1: Đủ tiền, thẻ hoạt động
(2, 50000.00, 'Active'),     -- Case 3: Cháy ví (Chỉ có 50k không đủ khám 200k)
(3, 1000000.00, 'Inactive'); -- Case 2: Nhiều tiền nhưng thẻ bị khóa

-- 3. TRIỂN KHAI CODE TRIGGER AUTODEDUCTWALLET
DROP TRIGGER IF EXISTS AutoDeductWallet;

DELIMITER $$

CREATE TRIGGER AutoDeductWallet
BEFORE INSERT ON Service_Usages
FOR EACH ROW
BEGIN
    DECLARE v_service_price DECIMAL(18,2);
    DECLARE v_wallet_balance DECIMAL(18,2);
    DECLARE v_wallet_status VARCHAR(20);

    -- Lấy đơn giá dịch vụ
    SELECT price INTO v_service_price 
    FROM Services 
    WHERE service_id = NEW.service_id;

    -- Lấy thông tin ví của bệnh nhân
    SELECT balance, status INTO v_wallet_balance, v_wallet_status 
    FROM Wallets 
    WHERE patient_id = NEW.patient_id;

    -- Kiểm tra Ràng buộc 1: Thẻ bị khóa
    IF v_wallet_status = 'Inactive' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Thất bại: Ví trả trước đang bị khóa';

    -- Kiểm tra Ràng buộc 2: Tài khoản không đủ tiền (Cháy ví)
    ELSEIF v_wallet_balance < v_service_price THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Thất bại: Số dư ví không đủ để thanh toán';

    -- Giao dịch hợp lệ: Tiến hành thanh toán tự động