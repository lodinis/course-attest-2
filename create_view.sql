-- Витрина данных для прогнозирования оттока существующих покупателей (is_churn_30d)
-- Дата среза T = '2025-12-01'
-- Выборка: пользователи, зарегистрированные до T и совершившие хотя бы 1 завершённую покупку до T (1 359 чел.)
-- Целевая переменная is_churn_30d: 1 — нет завершённых покупок в декабре 2025, 0 — есть хотя бы одна покупка.

DROP VIEW IF EXISTS public.v_user_churn_features;

CREATE OR REPLACE VIEW public.v_user_churn_features AS
WITH user_sessions AS (
    SELECT
        user_id,
        COUNT(*) AS sessions_cnt,
        MAX(started_at) AS last_session_at
    FROM public.sessions
    WHERE started_at <= '2025-12-01'
    GROUP BY user_id
),
user_events AS (
    SELECT
        e.user_id,
        COUNT(*) AS total_events_cnt,
        SUM(CASE WHEN et.event_type_name = 'add_to_cart' THEN 1 ELSE 0 END) AS add_to_cart_cnt
    FROM public.events e
    JOIN public.event_types et ON e.event_type_id = et.event_type_id
    WHERE e.event_timestamp <= '2025-12-01'
    GROUP BY e.user_id
),
user_orders AS (
    SELECT
        o.user_id,
        COUNT(DISTINCT o.order_id) AS prev_orders_cnt,
        COALESCE(SUM(oi.quantity * oi.unit_price - oi.discount_amount), 0) AS prev_revenue,
        MAX(o.order_timestamp) AS last_order_at
    FROM public.orders o
    LEFT JOIN public.order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status_id = 1
      AND o.order_timestamp <= '2025-12-01'
    GROUP BY o.user_id
),
user_notifications AS (
    SELECT
        user_id,
        COUNT(*) AS notifications_opened_cnt
    FROM public.notifications
    WHERE opened_at IS NOT NULL
      AND opened_at <= '2025-12-01'
    GROUP BY user_id
),
december_buyers AS (
    SELECT DISTINCT user_id
    FROM public.orders
    WHERE order_status_id = 1
      AND order_timestamp > '2025-12-01'
      AND order_timestamp <= '2025-12-31 23:59:59+00'
)
SELECT
    u.user_id,
    u.gender,
    EXTRACT(YEAR FROM age('2025-12-01'::date, u.birth_date))::int AS age_years,
    c.country_name,
    acq.source_type AS acq_source_type,
    ('2025-12-01'::date - u.registration_date::date) AS tenure_days,
    COALESCE(us.sessions_cnt, 0) AS sessions_cnt,
    ('2025-12-01'::date - us.last_session_at::date) AS days_since_last_session,
    COALESCE(ue.total_events_cnt, 0) AS total_events_cnt,
    COALESCE(ue.add_to_cart_cnt, 0) AS add_to_cart_cnt,
    uo.prev_orders_cnt,
    ROUND(uo.prev_revenue::numeric, 2) AS prev_revenue,
    ('2025-12-01'::date - uo.last_order_at::date) AS days_since_last_order,
    COALESCE(un.notifications_opened_cnt, 0) AS notifications_opened_cnt,
    CASE WHEN db.user_id IS NULL THEN 1 ELSE 0 END AS is_churn_30d
FROM public.users u
JOIN user_orders uo ON u.user_id = uo.user_id
LEFT JOIN public.countries c ON u.country_id = c.country_id
LEFT JOIN public.acquisition_sources acq ON u.acquisition_source_id = acq.acquisition_source_id
LEFT JOIN user_sessions us ON u.user_id = us.user_id
LEFT JOIN user_events ue ON u.user_id = ue.user_id
LEFT JOIN user_notifications un ON u.user_id = un.user_id
LEFT JOIN december_buyers db ON u.user_id = db.user_id
WHERE u.registration_date <= '2025-12-01';
