-- 1. TẠO CƠ SỞ DỮ LIỆU
CREATE DATABASE IF NOT EXISTS SocialNetworkDB;
USE SocialNetworkDB;

-- -----------------------------------------------------------
-- PHẦN 1: KHỞI TẠO CẤU TRÚC BẢNG (Dáp ứng ON DELETE CASCADE)
-- -----------------------------------------------------------

-- Bảng Người dùng
CREATE TABLE IF NOT EXISTS users (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    username VARCHAR(50) NOT NULL UNIQUE,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Bảng Bài viết (Có chức năng Xóa mềm - is_deleted)
CREATE TABLE IF NOT EXISTS posts (
    post_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    is_deleted BOOLEAN DEFAULT FALSE,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_posts_user FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE
);

-- Bảng Bình luận
CREATE TABLE IF NOT EXISTS comments (
    comment_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_comments_post FOREIGN KEY (post_id) REFERENCES posts (post_id) ON DELETE CASCADE,
    CONSTRAINT fk_comments_user FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE
);

-- Bảng Bạn bè
CREATE TABLE IF NOT EXISTS friends (
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    PRIMARY KEY (user_id, friend_id),
    CONSTRAINT fk_friends_user FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE,
    CONSTRAINT fk_friends_friend FOREIGN KEY (friend_id) REFERENCES users (user_id) ON DELETE CASCADE,
    CONSTRAINT chk_status CHECK (status IN ('pending', 'accepted'))
);

-- Bảng Lượt thích
CREATE TABLE IF NOT EXISTS likes (
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    PRIMARY KEY (user_id, post_id),
    CONSTRAINT fk_likes_user FOREIGN KEY (user_id) REFERENCES users (user_id) ON DELETE CASCADE,
    CONSTRAINT fk_likes_post FOREIGN KEY (post_id) REFERENCES posts (post_id) ON DELETE CASCADE
);

-- -----------------------------------------------------------
-- PHẦN 2: CHỈ MỤC & DỮ LIỆU MẪU (MOCK DATA)
-- -----------------------------------------------------------

-- Thiết lập chỉ mục (REQ-06)
CREATE INDEX idx_posts_created_at ON posts (created_at);

-- Chèn dữ liệu người dùng
INSERT INTO users (username, password, email) VALUES
('user_01', 'pass_secret_1', 'user01@example.com'),
('user_02', 'pass_secret_2', 'user02@example.com'),
('user_03', 'pass_secret_3', 'user03@example.com');

-- Chèn dữ liệu bài viết
INSERT INTO posts (user_id, content) VALUES
(1, 'Chào mừng mọi người đến với bài viết đầu tiên của mình.'),
(2, 'Chia sẻ tài liệu học SQL cực hay cho người mới bắt đầu.'),
(3, 'Cảm nhận về việc thiết kế Database Layer cho mạng xã hội.');

-- Chèn tương tác mẫu
INSERT INTO likes (user_id, post_id) VALUES (2, 1), (3, 1), (1, 3);
INSERT INTO comments (post_id, user_id, content) VALUES (1, 2, 'Bài viết rất hữu ích!'), (3, 1, 'Cảm ơn bạn đã chia sẻ.');
INSERT INTO friends (user_id, friend_id, status) VALUES (1, 2, 'accepted'), (2, 3, 'accepted');

-- -----------------------------------------------------------
-- PHẦN 3: KHUNG NHÌN (VIEWS)
-- -----------------------------------------------------------

-- REQ-01: Hồ sơ người dùng an toàn (Ẩn mật khẩu)
CREATE OR REPLACE VIEW view_user_info AS
SELECT user_id, username, email, created_at
FROM users;

-- REQ-02 & Nâng cao: Báo cáo tương tác (Loại bỏ bài viết đã xóa mềm)
CREATE OR REPLACE VIEW view_post_statistics AS
SELECT 
    p.post_id, 
    p.content, 
    u.username,
    COUNT(DISTINCT l.user_id) AS total_likes,
    COUNT(DISTINCT c.comment_id) AS total_comments
FROM posts p
JOIN users u ON p.user_id = u.user_id
LEFT JOIN likes l ON p.post_id = l.post_id
LEFT JOIN comments c ON p.post_id = c.post_id
WHERE p.is_deleted = FALSE 
GROUP BY p.post_id;

-- -----------------------------------------------------------
-- PHẦN 4: THỦ TỤC LƯU TRỮ (STORED PROCEDURES)
-- -----------------------------------------------------------

-- REQ-03: Đăng ký người dùng (Xử lý email trùng)
DROP PROCEDURE IF EXISTS sp_add_user;
DELIMITER $$
CREATE PROCEDURE sp_add_user (
    IN p_username VARCHAR(50), 
    IN p_password VARCHAR(255), 
    IN p_email VARCHAR(100)
)
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Email đã được sử dụng';
    ELSE
        INSERT INTO users (username, password, email) VALUES (p_username, p_password, p_email);
    END IF;
END $$
DELIMITER ;

-- REQ-04: Đăng bài viết mới & Điều hướng (Dùng OUT để trả về ID)
DROP PROCEDURE IF EXISTS sp_create_post;
DELIMITER $$
CREATE PROCEDURE sp_create_post (
    IN p_user_id INT, 
    IN p_content TEXT, 
    OUT p_new_post_id INT
)
BEGIN
    INSERT INTO posts (user_id, content) VALUES (p_user_id, p_content);
    SET p_new_post_id = LAST_INSERT_ID();
END $$
DELIMITER ;

-- REQ-05: Danh sách bạn bè phân trang
DROP PROCEDURE IF EXISTS sp_get_friends;
DELIMITER $$
CREATE PROCEDURE sp_get_friends (
    IN p_user_id INT, 
    IN p_limit INT, 
    IN p_offset INT
)
BEGIN
    SELECT u.username, u.email
    FROM friends f
    JOIN users u ON f.friend_id = u.user_id
    WHERE f.user_id = p_user_id AND f.status = 'accepted'
    LIMIT p_limit OFFSET p_offset;
END $$
DELIMITER ;

-- -----------------------------------------------------------
-- PHẦN 5: KIỂM THỬ (TEST CASES)
-- -----------------------------------------------------------

-- 1. Xem thông tin người dùng qua View
SELECT * FROM view_user_info;

-- 2. Đăng bài mới và lấy mã ID tự động
SET @new_post_id = 0;
CALL sp_create_post(1, 'Kiểm tra tính năng đăng bài tự động lấy mã ID', @new_post_id);
SELECT @new_post_id AS 'Mã bài viết vừa tạo';

-- 3. Xem thống kê bài viết (Chức năng 2)
SELECT * FROM view_post_statistics;

-- 4. Thử đăng ký trùng email (Quan sát thông báo lỗi)
-- CALL sp_add_user('user_test', 'pass123', 'user01@example.com'); 

-- 5. Lấy danh sách bạn bè phân trang (Trang 1, lấy 2 người)
CALL sp_get_friends(1, 2, 0);