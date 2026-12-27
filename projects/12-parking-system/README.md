# АСУ «Автостоянка»: БД PostgreSQL, realtime-архитектура и REST API

Курсовой проект (ноябрь 2026): автоматизированная система управления парковкой с двумя контурами — публичным сайтом для водителей (свободные места в реальном времени и онлайн-бронирование) и АРМ сотрудника (въезд/выезд, расчёт оплаты, управление бронями и тарифами).

**Исходный код:** [lexayan/parking-system](https://github.com/lexayan/parking-system)
**Стек реализации:** PostgreSQL · Node.js + Express · Server-Sent Events (SSE) · JWT · HTML/CSS/JS.
**Артефакты в папке:** [schema.sql](schema.sql) — полная физическая модель (DDL, ENUM-типы, частичные индексы, PL/pgSQL-функции, триггеры, представления) · [diagrams/](diagrams/) — 7 диаграмм.

## 1. Подсистемы и разграничение доступа

| Подсистема | Контур API | Пользователи | Функциональность |
|---|---|---|---|
| Сайт для водителей | `/api/public/*` (без авторизации) | Водители | Свободные места по зонам в реальном времени (SSE), схема без персональных данных, тарифы, бронирование и отмена по коду + госномеру |
| АРМ сотрудника | `/api/*` (JWT: `operator`, `admin`) | Оператор, администратор | Интерактивная схема с госномерами, оформление въезда и выезда, расчёт оплаты, брони по телефону, журнал и отчёты (CSV); только `admin` — изменение тарифов и вывод мест из работы |

## 2. Бизнес-правила и их обеспечение в БД

| Сценарий / бизнес-правило | Как обеспечено в модели ([schema.sql](schema.sql)) |
|---|---|
| Валидация госномеров белорусского образца (`1234 AB-7`) и телефонов (`+375…`) | `CHECK (plate_number ~ '^\d{4} [ABEIKMHOPCTX]{2}-[1-8]$')`, `CHECK (phone ~ '^\+375\d{9}$')`; сервер нормализует кириллицу и регистр |
| На одном месте и у одного ТС не более одной активной сессии | Частичные уникальные индексы `ux_session_active_spot` и `ux_session_active_vehicle` (`WHERE status = 'active'`) |
| Не более одного действующего тарифа на тип ТС | Частичный индекс `ux_tariff_active` (`WHERE is_active`) |
| Два оператора не поставят машины на одно место одновременно | Транзакция + блокировка строки `SELECT status FROM parking_spots ... FOR UPDATE` в триггерах `trg_session_spot_status` и `trg_reservation_spot_status` |
| На забронированное место может въехать только автомобиль из брони | Проверка в триггере `trg_session_spot_status` при `INSERT` в `parking_sessions` |
| Одна активная бронь на место, госномер и телефон | Частичные уникальные индексы `ux_reservation_active_spot`, `ux_reservation_active_plate`, `ux_reservation_active_phone` |
| Автоматическое снятие просроченных броней (время прибытия + 15 мин) | Функция `expire_reservations()` (вызывается сервером каждые 30 сек) + триггер `trg_reservation_spot_status` освобождает место |
| Расчёт оплаты с бесплатными минутами, почасовой ставкой и суточным максимумом | PL/pgSQL-функция `calc_fee(tariff_id, entry_time, exit_time)` |
| Обновление схемы мест у водителей в реальном времени без polling | Триггер `notify_spot_change` вызывает `pg_notify('spot_changed', ...)` → Node.js `LISTEN` → SSE `/api/public/stream` (с fallback-опросом раз в 15 сек) |
| Водители не видят персональные данные и госномера других клиентов | Представление `v_zone_availability` отдаёт только агрегаты по зонам; для сотрудников — отдельное представление `v_spot_board` |

## 3. Жизненный цикл места и бронирования

```mermaid
stateDiagram-v2
    [*] --> free
    free --> reserved: бронь водителя или оператора
    reserved --> free: отмена или истечение (expire_reservations)
    reserved --> occupied: въезд автомобиля из брони (бронь → used)
    free --> occupied: въезд без брони
    occupied --> free: выезд и оплата (сессия → closed)
    free --> out_of_service: вывод места из работы (admin)
    out_of_service --> free: возврат в работу (admin)
```

## 4. Контракт REST API и SSE

### Публичный контур (водитель)

| Метод | Путь | Назначение |
|---|---|---|
| `GET` | `/api/public/availability` | Свободные места по зонам, схема, действующие тарифы |
| `GET` | `/api/public/stream` | Поток обновлений статусов мест (Server-Sent Events) |
| `POST` | `/api/public/reservations` | Создание брони (госномер, телефон, время прибытия до +3 ч) → код брони |
| `GET` | `/api/public/reservations/:code?plate=` | Проверка статуса брони |
| `POST` | `/api/public/reservations/:code/cancel` | Отмена брони водителем (с проверкой госномера) |

### Служебный контур (АРМ сотрудника, JWT)

| Метод | Путь | Доступ | Назначение |
|---|---|---|---|
| `POST` | `/api/auth/login` | Все сотрудники | Аутентификация и выдача JWT |
| `GET` | `/api/board` | `operator`, `admin` | Схема мест с активными ТС и бронями (`v_spot_board`) |
| `POST` | `/api/sessions/entry` | `operator`, `admin` | Регистрация въезда (по брони, на выбранное или первое подходящее место) |
| `GET` | `/api/sessions/active?q=` | `operator`, `admin` | Активные сессии, поиск по части госномера |
| `GET` | `/api/sessions/:id/quote` | `operator`, `admin` | Предварительный расчёт суммы к оплате (`calc_fee`) |
| `POST` | `/api/sessions/:id/exit` | `operator`, `admin` | Закрытие сессии и фиксация оплаты |
| `GET / POST` | `/api/reservations` | `operator`, `admin` | Список броней / оформление брони по телефону |
| `POST` | `/api/reservations/:id/cancel` | `operator`, `admin` | Отмена брони сотрудником |
| `GET` | `/api/reports/summary?from&to` | `operator`, `admin` | Выручка (`v_daily_revenue`), загрузка по часам и зонам |
| `GET` | `/api/reports/journal?from&to[&format=csv]` | `operator`, `admin` | Журнал выездов (JSON / CSV для Excel) |
| `PATCH` | `/api/spots/:id` | `admin` | Вывод места из работы / возврат в работу |
| `GET / PUT` | `/api/tariffs[/:id]` | `admin` (PUT) | Просмотр и изменение тарифов |

## 5. Диаграммы

### Варианты использования (Use Case)

![Диаграмма вариантов использования](diagrams/01-use-case.png)

### Модели данных (ER Чен → логическая → физическая)

![ER-диаграмма в нотации Чена](diagrams/02-er-chen.png)

![Логическая схема БД](diagrams/03-logical-schema.png)

![Физическая схема БД](diagrams/04-physical-schema.png)

### Архитектура, классы и алгоритм расчёта

![Архитектура системы](diagrams/05-architecture.png)

![Диаграмма классов](diagrams/06-classes.png)

![Алгоритм работы системы](diagrams/07-algorithm.png)
