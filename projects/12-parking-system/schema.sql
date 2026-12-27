-- =====================================================================
--  АСУ «Автостоянка» — схема базы данных (PostgreSQL 13+)
-- =====================================================================
CREATE EXTENSION IF NOT EXISTS pgcrypto;

DROP SCHEMA IF EXISTS parking CASCADE;
CREATE SCHEMA parking;
SET search_path TO parking, public;

-- ---------- Справочники -------------------------------------------------
CREATE TYPE vehicle_type   AS ENUM ('car', 'moto', 'truck');
CREATE TYPE spot_type      AS ENUM ('standard', 'disabled', 'electric', 'truck', 'moto');
CREATE TYPE spot_status    AS ENUM ('free', 'occupied', 'reserved', 'out_of_service');
CREATE TYPE session_status AS ENUM ('active', 'closed');
CREATE TYPE pay_method     AS ENUM ('cash', 'card', 'subscription');
CREATE TYPE employee_role  AS ENUM ('admin', 'operator');
CREATE TYPE reservation_status AS ENUM ('active', 'used', 'cancelled', 'expired');

-- Зоны (секции/этажи) парковки
CREATE TABLE zones (
    zone_id     SERIAL PRIMARY KEY,
    code        VARCHAR(5)  NOT NULL UNIQUE,
    name        VARCHAR(60) NOT NULL,
    floor       SMALLINT    NOT NULL DEFAULT 0,
    grid_cols   SMALLINT    NOT NULL DEFAULT 10 CHECK (grid_cols BETWEEN 1 AND 30)
);

-- Парковочные места
CREATE TABLE parking_spots (
    spot_id     SERIAL PRIMARY KEY,
    zone_id     INT         NOT NULL REFERENCES zones(zone_id) ON DELETE RESTRICT,
    code        VARCHAR(10) NOT NULL UNIQUE,
    spot_type   spot_type   NOT NULL DEFAULT 'standard',
    status      spot_status NOT NULL DEFAULT 'free',
    pos_row     SMALLINT    NOT NULL CHECK (pos_row >= 0),
    pos_col     SMALLINT    NOT NULL CHECK (pos_col >= 0),
    UNIQUE (zone_id, pos_row, pos_col)
);

-- Тарифы
CREATE TABLE tariffs (
    tariff_id        SERIAL PRIMARY KEY,
    name             VARCHAR(60)   NOT NULL,
    vehicle_type     vehicle_type  NOT NULL,
    free_minutes     SMALLINT      NOT NULL DEFAULT 15 CHECK (free_minutes >= 0),
    first_hour_price NUMERIC(10,2) NOT NULL CHECK (first_hour_price >= 0),
    hour_price       NUMERIC(10,2) NOT NULL CHECK (hour_price >= 0),
    daily_max        NUMERIC(10,2) NOT NULL CHECK (daily_max >= first_hour_price),
    is_active        BOOLEAN       NOT NULL DEFAULT TRUE
);
-- Не более одного действующего тарифа на тип ТС
CREATE UNIQUE INDEX ux_tariff_active ON tariffs(vehicle_type) WHERE is_active;

-- Сотрудники
CREATE TABLE employees (
    employee_id   SERIAL PRIMARY KEY,
    full_name     VARCHAR(100)  NOT NULL,
    login         VARCHAR(40)   NOT NULL UNIQUE,
    password_hash TEXT          NOT NULL,
    role          employee_role NOT NULL DEFAULT 'operator',
    is_active     BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMPTZ   NOT NULL DEFAULT now()
);

-- Транспортные средства. Госномер РБ: 1234 AB-7 (код региона: 1 Брестская, 2 Витебская,
-- 3 Гомельская, 4 Гродненская, 5 Минская, 6 Могилёвская обл., 7 г. Минск, 8 — ведомственные)
CREATE TABLE vehicles (
    vehicle_id   SERIAL PRIMARY KEY,
    plate_number VARCHAR(12)  NOT NULL UNIQUE CHECK (plate_number ~ '^\d{4} [ABEIKMHOPCTX]{2}-[1-8]$'),
    vehicle_type vehicle_type NOT NULL DEFAULT 'car',
    owner_name   VARCHAR(100),
    phone        VARCHAR(20)
);

-- Сессии стоянки (въезд → выезд)
CREATE TABLE parking_sessions (
    session_id        SERIAL PRIMARY KEY,
    vehicle_id        INT            NOT NULL REFERENCES vehicles(vehicle_id),
    spot_id           INT            NOT NULL REFERENCES parking_spots(spot_id),
    tariff_id         INT            NOT NULL REFERENCES tariffs(tariff_id),
    entry_time        TIMESTAMPTZ    NOT NULL DEFAULT now(),
    exit_time         TIMESTAMPTZ,
    entry_employee_id INT            REFERENCES employees(employee_id),
    exit_employee_id  INT            REFERENCES employees(employee_id),
    amount            NUMERIC(10,2)  CHECK (amount >= 0),
    status            session_status NOT NULL DEFAULT 'active',
    CHECK (exit_time IS NULL OR exit_time >= entry_time),
    CHECK ((status = 'active' AND exit_time IS NULL) OR (status = 'closed' AND exit_time IS NOT NULL))
);
-- На одном месте и у одного ТС может быть только одна активная сессия
CREATE UNIQUE INDEX ux_session_active_spot    ON parking_sessions(spot_id)    WHERE status = 'active';
CREATE UNIQUE INDEX ux_session_active_vehicle ON parking_sessions(vehicle_id) WHERE status = 'active';
CREATE INDEX ix_session_exit_time ON parking_sessions(exit_time);

-- Платежи
CREATE TABLE payments (
    payment_id  SERIAL PRIMARY KEY,
    session_id  INT           NOT NULL UNIQUE REFERENCES parking_sessions(session_id),
    amount      NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
    method      pay_method    NOT NULL,
    paid_at     TIMESTAMPTZ   NOT NULL DEFAULT now(),
    employee_id INT           REFERENCES employees(employee_id)
);
CREATE INDEX ix_payments_paid_at ON payments(paid_at);

-- Бронирование мест (водителем через сайт или сотрудником)
CREATE TABLE reservations (
    reservation_id SERIAL PRIMARY KEY,
    code           VARCHAR(8)   NOT NULL UNIQUE DEFAULT upper(substr(md5(random()::text), 1, 6)),
    spot_id        INT          NOT NULL REFERENCES parking_spots(spot_id),
    plate_number   VARCHAR(12)  NOT NULL CHECK (plate_number ~ '^\d{4} [ABEIKMHOPCTX]{2}-[1-8]$'),
    vehicle_type   vehicle_type NOT NULL DEFAULT 'car',
    customer_name  VARCHAR(100),
    phone          VARCHAR(20)  NOT NULL CHECK (phone ~ '^\+375\d{9}$'),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    arrival_time   TIMESTAMPTZ  NOT NULL,
    reserved_until TIMESTAMPTZ  NOT NULL,
    status         reservation_status NOT NULL DEFAULT 'active',
    session_id     INT          REFERENCES parking_sessions(session_id),
    employee_id    INT          REFERENCES employees(employee_id),  -- NULL = бронь с сайта
    CHECK (reserved_until > arrival_time),
    CHECK (status <> 'used' OR session_id IS NOT NULL)
);
-- Одна активная бронь на место, на госномер и на телефон
CREATE UNIQUE INDEX ux_reservation_active_spot  ON reservations(spot_id)      WHERE status = 'active';
CREATE UNIQUE INDEX ux_reservation_active_plate ON reservations(plate_number) WHERE status = 'active';
CREATE UNIQUE INDEX ux_reservation_active_phone ON reservations(phone)        WHERE status = 'active';
CREATE INDEX ix_reservation_until ON reservations(reserved_until) WHERE status = 'active';

-- ---------- Бизнес-логика ----------------------------------------------

-- Расчёт стоимости: бесплатные минуты, первый час, далее почасово,
-- но не дороже суточного максимума за каждые начатые сутки.
CREATE FUNCTION calc_fee(p_tariff_id INT, p_entry TIMESTAMPTZ, p_exit TIMESTAMPTZ)
RETURNS NUMERIC(10,2) LANGUAGE plpgsql STABLE AS $$
DECLARE
    t        tariffs%ROWTYPE;
    minutes  INT;
    days     INT;
    rest_h   INT;
    rest_sum NUMERIC(10,2);
BEGIN
    SELECT * INTO t FROM tariffs WHERE tariff_id = p_tariff_id;
    minutes := CEIL(EXTRACT(EPOCH FROM (p_exit - p_entry)) / 60.0);
    IF minutes <= t.free_minutes THEN
        RETURN 0;
    END IF;
    days   := minutes / 1440;
    rest_h := CEIL((minutes - days * 1440) / 60.0);
    rest_sum := CASE WHEN rest_h = 0 THEN 0
                     ELSE LEAST(t.first_hour_price + (rest_h - 1) * t.hour_price, t.daily_max) END;
    RETURN days * t.daily_max + rest_sum;
END $$;

-- Синхронизация статуса места с сессиями
CREATE FUNCTION trg_session_spot_status() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status = 'active' THEN
        IF (SELECT status FROM parking_spots WHERE spot_id = NEW.spot_id FOR UPDATE) NOT IN ('free', 'reserved') THEN
            RAISE EXCEPTION 'Место % недоступно', NEW.spot_id USING ERRCODE = 'P0001';
        END IF;
        -- На забронированное место может встать только автомобиль из брони
        IF EXISTS (SELECT 1 FROM reservations r JOIN vehicles v ON v.plate_number = r.plate_number
                    WHERE r.spot_id = NEW.spot_id AND r.status = 'active' AND v.vehicle_id <> NEW.vehicle_id)
           OR EXISTS (SELECT 1 FROM reservations r
                       WHERE r.spot_id = NEW.spot_id AND r.status = 'active'
                         AND NOT EXISTS (SELECT 1 FROM vehicles v WHERE v.plate_number = r.plate_number)) THEN
            RAISE EXCEPTION 'Место забронировано другим автомобилем' USING ERRCODE = 'P0001';
        END IF;
        UPDATE parking_spots SET status = 'occupied' WHERE spot_id = NEW.spot_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'active' AND NEW.status = 'closed' THEN
        UPDATE parking_spots SET status = 'free' WHERE spot_id = NEW.spot_id;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER session_spot_status
AFTER INSERT OR UPDATE OF status ON parking_sessions
FOR EACH ROW EXECUTE FUNCTION trg_session_spot_status();

-- Бронь: при создании место становится «забронировано», при отмене/истечении — снова «свободно»
CREATE FUNCTION trg_reservation_spot_status() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status = 'active' THEN
        IF (SELECT status FROM parking_spots WHERE spot_id = NEW.spot_id FOR UPDATE) <> 'free' THEN
            RAISE EXCEPTION 'Место уже занято или забронировано' USING ERRCODE = 'P0001';
        END IF;
        UPDATE parking_spots SET status = 'reserved' WHERE spot_id = NEW.spot_id;
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'active' AND NEW.status IN ('cancelled', 'expired') THEN
        UPDATE parking_spots SET status = 'free' WHERE spot_id = NEW.spot_id AND status = 'reserved';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER reservation_spot_status
AFTER INSERT OR UPDATE OF status ON reservations
FOR EACH ROW EXECUTE FUNCTION trg_reservation_spot_status();

-- Снятие просроченных броней (вызывается сервером раз в 30 секунд)
CREATE FUNCTION expire_reservations() RETURNS INT LANGUAGE sql AS $$
    WITH e AS (
        UPDATE reservations SET status = 'expired'
         WHERE status = 'active' AND reserved_until < now()
        RETURNING 1
    )
    SELECT count(*)::int FROM e;
$$;

-- Уведомление приложения об изменении мест (LISTEN/NOTIFY → realtime)
CREATE FUNCTION trg_notify_spot_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_notify('spot_changed',
        json_build_object('spot_id', NEW.spot_id, 'status', NEW.status)::text);
    RETURN NEW;
END $$;

CREATE TRIGGER notify_spot_change
AFTER UPDATE OF status ON parking_spots
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION trg_notify_spot_change();

-- ---------- Представления ----------------------------------------------

-- Свободные места по зонам (для водителей, без персональных данных)
CREATE VIEW v_zone_availability AS
SELECT z.zone_id, z.code, z.name, z.floor,
       COUNT(s.*)                                         AS total,
       COUNT(s.*) FILTER (WHERE s.status = 'free')        AS free,
       COUNT(s.*) FILTER (WHERE s.status = 'occupied')    AS occupied,
       COUNT(s.*) FILTER (WHERE s.status = 'reserved')    AS reserved,
       COUNT(s.*) FILTER (WHERE s.status = 'free' AND s.spot_type = 'disabled') AS free_disabled,
       COUNT(s.*) FILTER (WHERE s.status = 'free' AND s.spot_type = 'electric') AS free_electric
FROM zones z
LEFT JOIN parking_spots s ON s.zone_id = z.zone_id AND s.status <> 'out_of_service'
GROUP BY z.zone_id
ORDER BY z.floor, z.code;

-- Полная схема мест для сотрудника (с текущим ТС)
CREATE VIEW v_spot_board AS
SELECT s.spot_id, s.code, s.spot_type, s.status, s.pos_row, s.pos_col,
       z.zone_id, z.code AS zone_code, z.name AS zone_name,
       ps.session_id, v.plate_number, v.vehicle_type, ps.entry_time,
       r.reservation_id, r.code AS reservation_code, r.plate_number AS reserved_plate,
       r.phone AS reserved_phone, r.arrival_time, r.reserved_until
FROM parking_spots s
JOIN zones z ON z.zone_id = s.zone_id
LEFT JOIN parking_sessions ps ON ps.spot_id = s.spot_id AND ps.status = 'active'
LEFT JOIN vehicles v ON v.vehicle_id = ps.vehicle_id
LEFT JOIN reservations r ON r.spot_id = s.spot_id AND r.status = 'active';

-- Выручка по дням и способам оплаты
CREATE VIEW v_daily_revenue AS
SELECT (p.paid_at AT TIME ZONE 'Europe/Minsk')::date AS day,
       COUNT(*)                                         AS payments,
       SUM(p.amount)                                    AS total,
       SUM(p.amount) FILTER (WHERE p.method = 'cash')   AS cash,
       SUM(p.amount) FILTER (WHERE p.method = 'card')   AS card
FROM payments p
GROUP BY 1;
