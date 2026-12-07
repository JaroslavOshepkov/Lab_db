-- Часть 3

-- 3.1 Процедуры
CREATE TABLE IF NOT EXISTS operation_stats (
    stat_id INT AUTO_INCREMENT PRIMARY KEY,
    stat_date DATE NOT NULL,
    operation_count INT NOT NULL,
    total_amount DECIMAL(20,2),
    average_amount DECIMAL(12,2),
    min_amount DECIMAL(12,2),
    max_amount DECIMAL(12,2)
) ENGINE = InnoDB;

DROP PROCEDURE IF EXISTS show_operation_stats;
DROP PROCEDURE IF EXISTS save_operation_stats;
DROP PROCEDURE IF EXISTS show_operations_by_direction;

DELIMITER //

-- Статистика операций
CREATE PROCEDURE show_operation_stats()
BEGIN
    SELECT COUNT(*) AS operation_count,
           SUM(amount) AS total_amount,
           AVG(amount) AS average_amount,
           MIN(amount) AS min_amount,
           MAX(amount) AS max_amount
    FROM bank_operations;
END//

-- Запись статистики за сегодня
CREATE PROCEDURE save_operation_stats()
BEGIN
    INSERT INTO operation_stats (
        stat_date, operation_count, total_amount,
        average_amount, min_amount, max_amount
    )
    SELECT CURDATE(), COUNT(*), SUM(amount), AVG(amount), MIN(amount), MAX(amount)
    FROM bank_operations;
END//

-- Операции по направлению
CREATE PROCEDURE show_operations_by_direction(IN p_direction VARCHAR(20))
BEGIN
    SELECT statement_code, line_number, operation_date, amount
    FROM bank_operations
    WHERE operation_direction = p_direction
    ORDER BY operation_date;
END//

DELIMITER ;

CALL show_operation_stats();
CALL save_operation_stats();
SELECT * FROM operation_stats;
CALL show_operations_by_direction('Поступление');

-- 3.2 Функции
DROP FUNCTION IF EXISTS count_operations_by_direction;
DROP FUNCTION IF EXISTS count_operations_from_amount;
DROP FUNCTION IF EXISTS total_amount_by_statement;

DELIMITER //

-- Количество операций по направлению
CREATE FUNCTION count_operations_by_direction(p_direction VARCHAR(20))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT;

    SELECT COUNT(*) INTO v_count
    FROM bank_operations
    WHERE operation_direction = p_direction;

    RETURN v_count;
END//

-- Количество операций от заданной суммы
CREATE FUNCTION count_operations_from_amount(p_min_amount DECIMAL(12,2))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT;

    SELECT COUNT(*) INTO v_count
    FROM bank_operations
    WHERE amount >= p_min_amount;

    RETURN v_count;
END//

-- Сумма операций по выписке
CREATE FUNCTION total_amount_by_statement(p_statement_code CHAR(8))
RETURNS DECIMAL(20,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(20,2);

    SELECT COALESCE(SUM(amount), 0) INTO v_total
    FROM bank_operations
    WHERE statement_code = p_statement_code;

    RETURN v_total;
END//

DELIMITER ;

SELECT count_operations_by_direction('Поступление') AS receipt_count,
       count_operations_from_amount(10000) AS operations_from_10000,
       total_amount_by_statement('ST000001') AS statement_total;

-- 3.3 Триггеры
CREATE TABLE IF NOT EXISTS payment_items (
    item_id INT AUTO_INCREMENT PRIMARY KEY,
    statement_code CHAR(8) NOT NULL,
    line_number INT NOT NULL,
    item_name VARCHAR(100) NOT NULL,
    item_type ENUM('Товар', 'Услуга') NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    FOREIGN KEY (statement_code, line_number)
        REFERENCES bank_operations (statement_code, line_number)
) ENGINE = InnoDB;

CREATE TABLE IF NOT EXISTS item_totals (
    item_type ENUM('Товар', 'Услуга') PRIMARY KEY,
    total_quantity INT NOT NULL DEFAULT 0
) ENGINE = InnoDB;

INSERT IGNORE INTO item_totals (item_type, total_quantity)
VALUES ('Товар', 0), ('Услуга', 0);

DROP TRIGGER IF EXISTS trg_item_add;
DROP TRIGGER IF EXISTS trg_item_del;

DELIMITER //

-- Добавление позиции
CREATE TRIGGER trg_item_add
AFTER INSERT ON payment_items
FOR EACH ROW
BEGIN
    UPDATE item_totals
    SET total_quantity = total_quantity + NEW.quantity
    WHERE item_type = NEW.item_type;
END//

-- Удаление позиции
CREATE TRIGGER trg_item_del
AFTER DELETE ON payment_items
FOR EACH ROW
BEGIN
    UPDATE item_totals
    SET total_quantity = total_quantity - OLD.quantity
    WHERE item_type = OLD.item_type;
END//

DELIMITER ;

-- Проверка триггеров
START TRANSACTION;

INSERT INTO payment_items (statement_code, line_number, item_name, item_type, quantity)
SELECT statement_code, line_number, 'Канцтовары', 'Товар', 3
FROM bank_operations
ORDER BY statement_code, line_number
LIMIT 1;

SET @test_item_id = IF(ROW_COUNT() = 1, LAST_INSERT_ID(), NULL);

-- Количество после добавления
SELECT item_type, total_quantity FROM item_totals ORDER BY item_type;

DELETE FROM payment_items
WHERE item_id = @test_item_id;

-- Количество после удаления
SELECT item_type, total_quantity FROM item_totals ORDER BY item_type;

ROLLBACK;

-- 3.4 Курсоры
CREATE TABLE IF NOT EXISTS banks_backup (
    bank_bic CHAR(9) PRIMARY KEY,
    bank_name VARCHAR(255) NOT NULL
) ENGINE = InnoDB;

DROP PROCEDURE IF EXISTS sp_backup_banks;
DROP PROCEDURE IF EXISTS sp_calc_total_amount;

DELIMITER //

-- Копия справочника банков
CREATE PROCEDURE sp_backup_banks()
BEGIN
    DECLARE done INT DEFAULT 0;
    DECLARE v_bic CHAR(9);
    DECLARE v_name VARCHAR(255);
    DECLARE cur_banks CURSOR FOR
        SELECT bank_bic, bank_name
        FROM banks;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;

    TRUNCATE TABLE banks_backup;
    OPEN cur_banks;

    read_loop: LOOP
        FETCH cur_banks INTO v_bic, v_name;
        IF done = 1 THEN
            LEAVE read_loop;
        END IF;

        INSERT INTO banks_backup (bank_bic, bank_name)
        VALUES (v_bic, v_name);
    END LOOP;

    CLOSE cur_banks;
END//

-- Сумма операций
CREATE PROCEDURE sp_calc_total_amount()
BEGIN
    DECLARE done INT DEFAULT 0;
    DECLARE v_amount DECIMAL(12,2);
    DECLARE v_total DECIMAL(20,2) DEFAULT 0;
    DECLARE cur_amounts CURSOR FOR
        SELECT amount
        FROM bank_operations;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;

    OPEN cur_amounts;

    read_loop: LOOP
        FETCH cur_amounts INTO v_amount;
        IF done = 1 THEN
            LEAVE read_loop;
        END IF;

        SET v_total = v_total + v_amount;
    END LOOP;

    CLOSE cur_amounts;
    SELECT v_total AS total_amount;
END//

DELIMITER ;

CALL sp_backup_banks();
SELECT bank_bic, bank_name FROM banks_backup ORDER BY bank_bic;
CALL sp_calc_total_amount();

DESCRIBE operation_stats;
DESCRIBE payment_items;
DESCRIBE item_totals;
DESCRIBE banks_backup;

-- Часть 4

-- 4.1 загрузка data set
DROP TABLE IF EXISTS lab4_50_raw;
CREATE TABLE lab4_50_raw (
    payment_document_no VARCHAR(10),
    operation_date_text VARCHAR(10),
    counterparty_name VARCHAR(80),
    operation_direction VARCHAR(20),
    amount_text VARCHAR(24),
    payment_purpose VARCHAR(120)
) DEFAULT CHARSET = utf8mb4;

LOAD DATA INFILE 'C:/xampp/tmp/Lab_4_Data_Set.csv'
INTO TABLE lab4_50_raw
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ';'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(payment_document_no, operation_date_text, counterparty_name,
 operation_direction, amount_text, @raw_payment_purpose)
SET payment_purpose = NULLIF(TRIM(TRAILING '\r' FROM @raw_payment_purpose), '');
SELECT COUNT(*) AS loaded_rows FROM lab4_50_raw;

-- 4.2 Пропуски
SELECT payment_document_no, payment_purpose
FROM lab4_50_raw
WHERE ISNULL(payment_purpose);

-- 4.3 Дубли
SELECT payment_document_no, COUNT(*) AS copies
FROM lab4_50_raw
GROUP BY payment_document_no
HAVING COUNT(*) > 1;

-- 4.4 Очистка данных
DROP TABLE IF EXISTS lab4_50_clean;
CREATE TABLE lab4_50_clean AS
SELECT DISTINCT payment_document_no,
       STR_TO_DATE(operation_date_text, '%d.%m.%Y') AS operation_date,
       IF(counterparty_name IN ('Вектор', 'Вектор ООО'),
          'ООО Вектор', counterparty_name) AS counterparty_name,
       operation_direction,
       CONVERT(REPLACE(REPLACE(amount_text, ' ', ''), ',', '.'), DECIMAL(12,2)) AS amount,
       COALESCE(payment_purpose, 'Не указано') AS payment_purpose
FROM lab4_50_raw;
SELECT COUNT(*) AS clean_rows FROM lab4_50_clean;

-- Название после очистки
SELECT DISTINCT counterparty_name
FROM lab4_50_clean
WHERE counterparty_name LIKE '%Вектор%';

-- 4.5 Статистика
SELECT SUM(amount) AS total_amount, ROUND(AVG(amount), 2) AS average_amount,
       MIN(amount) AS min_amount, MAX(amount) AS max_amount,
       ROUND(STDDEV_POP(amount), 2) AS standard_deviation
FROM lab4_50_clean;

-- Мода
SELECT amount AS mode_amount, COUNT(*) AS frequency
FROM lab4_50_clean
GROUP BY amount
ORDER BY frequency DESC, amount
LIMIT 1;

-- Квартили
SELECT amount AS q1 FROM lab4_50_clean ORDER BY amount LIMIT 1 OFFSET 11;
SELECT amount AS q3 FROM lab4_50_clean ORDER BY amount LIMIT 1 OFFSET 35;

-- Медиана
SELECT ROUND(AVG(amount), 2) AS median_amount
FROM (SELECT amount FROM lab4_50_clean ORDER BY amount LIMIT 2 OFFSET 23) AS middle_amounts;

-- 4.6 Выбросы
SELECT payment_document_no, amount
FROM lab4_50_clean
WHERE amount > (SELECT AVG(amount) + 3 * STDDEV_POP(amount) FROM lab4_50_clean);

-- 4.7 Ранги
SELECT payment_document_no, amount, DENSE_RANK() OVER (ORDER BY amount DESC) AS amount_rank
FROM lab4_50_clean
ORDER BY amount_rank, payment_document_no;

-- 4.8 Группы
SELECT payment_document_no, amount, NTILE(4) OVER (ORDER BY amount, payment_document_no) AS amount_group
FROM lab4_50_clean
ORDER BY amount_group, amount, payment_document_no;

-- 4.9 Предыдущая сумма
SELECT payment_document_no, amount,
       LAG(amount) OVER (ORDER BY operation_date, payment_document_no) AS previous_amount
FROM lab4_50_clean
ORDER BY operation_date, payment_document_no;

-- 4.10 Скользящее среднее
SELECT payment_document_no, amount,
       ROUND(AVG(amount) OVER (
           ORDER BY operation_date, payment_document_no
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
       ), 2) AS moving_average
FROM lab4_50_clean
ORDER BY operation_date, payment_document_no;
