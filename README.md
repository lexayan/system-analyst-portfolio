# Портфолио системного аналитика — Алексей Янушковский

Junior системный аналитик. Прошел курс «Системный аналитик» в Яндекс Практикуме и учусь в БГУИР по специальности «Системы управления информацией». Здесь 12 проектов: требования и SRS, проектирование API и интеграций, модели данных PostgreSQL, BPMN и UML, приёмка и тестирование.

1. [Otium: доработка API](projects/01-otium-api/README.md) — требования из интервью, постановка задачи на 7 методов REST API, XSD для SOAP.
2. [Агрегатор авиабилетов](projects/02-airline-booking-integration/README.md) — sequence-диаграмма интеграции с авиакомпаниями, платёжным сервисом и банками.
3. [Capsule: приёмка сайта](projects/03-capsule-acceptance/README.md) — ПМИ, 12 тест-кейсов, руководство пользователя.

## Проекты

| # | Проект | Домен | Что показывает |
|---|---|---|---|
| 01 | [Otium: доработка API](projects/01-otium-api/README.md) | Медиа | Интервью с заказчиком, REST API, JSON, Swagger, Postman, SOAP/XSD, командная работа |
| 02 | [Агрегатор авиабилетов](projects/02-airline-booking-integration/README.md) | Travel / финтех | UML Sequence: параллельные запросы, бронь с таймаутом, оплата через эквайринг |
| 03 | [Capsule: приёмка сайта](projects/03-capsule-acceptance/README.md) | Бронирование | ПМИ, тест-кейсы, протокол тестирования, руководство пользователя |
| 04 | [Chatty 2.0: SRS](projects/04-chatty-srs/README.md) | EdTech | SRS по Вигерсу, 11 Use Case, словарь данных, измеримые НФТ, внешние интерфейсы |
| 05 | [«Накарабине»: SRS](projects/05-nakarabine-srs/README.md) | E-commerce | SRS интернет-магазина, 12 Use Case, ограничения и зависимости |
| 06 | [ER-модель и нормализация](projects/06-data-modeling-er/README.md) | E-commerce | Нотации Чена и Crow's Foot, 1НФ → 3НФ |
| 07 | [Клиника: онлайн-запись](projects/07-clinic-appointment/README.md) | Медицина | BPMN as-is / to-be, UML State Machine, DFD |
| 08 | [Информационная система банка](projects/08-bank-information-system/README.md) | Банк | BPMN, Use Case с внешними системами, полный набор UML, компоненты и развёртывание |
| 09 | [Управление музыкальными треками](projects/09-music-track-management/README.md) | Медиа | Глоссарий, НФТ, Use Case с альтернативными потоками, UML |
| 10 | [Онлайн-запись к врачу: БД и API](projects/10-clinic-booking-db/README.md) | Медицина | PostgreSQL: DDL, ограничения от двойной записи, SQL-запросы (проверено на PostgreSQL 15); постановка на `POST /appointments`; sequence-диаграмма |
| 11 | [АИС «Музыкальная студия»](projects/11-music-studio/README.md) | Медиа / услуги | PostgreSQL (`EXCLUDE USING gist`, PL/pgSQL, триггеры, представления), 4 роли доступа, REST API, ER / логическая / физическая модели, Use Case, Sequence сброса пароля |
| 12 | [АСУ «Автостоянка»](projects/12-parking-system/README.md) | Транспорт / услуги | PostgreSQL (частичные `UNIQUE`-индексы, `FOR UPDATE`, `LISTEN/NOTIFY` → SSE), публичный и служебный REST API (JWT), ER / логическая / физическая модели, Use Case |

Проекты 01–07 выполнены на курсе Яндекс Практикума (01 — в команде), 08–09 и 11–12 — курсовое проектирование в БГУИР, 10 — самостоятельный демо-кейс. Все проекты учебные, внедрения не было.

## Навыки

Подробно, со ссылками на артефакты, — в [матрице навыков](docs/skills-matrix.md).

- **Требования:** интервью с заказчиком, SRS (К. Вигерс), Use Case (А. Коберн), функциональные и нефункциональные требования, бизнес-правила, словарь данных, постановка задач разработчикам
- **Моделирование:** BPMN 2.0, UML (Use Case, Sequence, Activity, State Machine, Class, Component, Deployment, Communication), DFD, ER (Чен, Crow's Foot), нормализация до 3НФ
- **Интеграции и API:** REST, HTTP, JSON, SOAP, XML, XSD, Swagger, Postman
- **Данные:** SQL (PostgreSQL, MySQL), проектирование реляционных БД
- **Приёмка:** ПМИ, тест-кейсы, руководство пользователя
- **Инструменты:** draw.io, Figma, Postman, Swagger, MS Visio, ERwin

## Структура репозитория

```
projects/
  01-otium-api/                    постановка задачи на доработку API
  02-airline-booking-integration/  sequence-диаграмма интеграции
  03-capsule-acceptance/           ПМИ, протокол тестирования, руководство
  04-chatty-srs/                   SRS и Use Case
  05-nakarabine-srs/               SRS интернет-магазина
  06-data-modeling-er/             ER-модели и нормализация
  07-clinic-appointment/           BPMN, State Machine, DFD
  08-bank-information-system/      требования и UML (курсовой проект)
  09-music-track-management/       требования и UML (курсовой проект)
  10-clinic-booking-db/            БД PostgreSQL, постановка на API, sequence
  11-music-studio/                 АИС музыкальной студии: БД PostgreSQL, роли, API, диаграммы
  12-parking-system/               АСУ «Автостоянка»: БД PostgreSQL, SSE, REST API, диаграммы
docs/                              матрица навыков
```
