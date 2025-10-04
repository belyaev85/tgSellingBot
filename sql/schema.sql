CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

CREATE TYPE "public"."gender" AS ENUM (
    'male',
    'female'
);

CREATE TYPE "public"."conversation_status_enum" AS ENUM (
    'blocked',
    'shipped',
    'delivered'
);
CREATE TYPE "public"."payment_status_enum" AS ENUM (
    'unpaid',
    'pending',
    'paid'
);
CREATE TYPE "public"."sender_enum" AS ENUM (
    'client',
    'bot'
);
CREATE TYPE "public"."shipping_method_enum" AS ENUM (
    'mail',
    'SDEK'
);
CREATE TYPE "public"."watched_live_enum" AS ENUM (
    'youtube',
    'telegram',
    'none'
);
CREATE OR REPLACE FUNCTION "public"."get_table_column_metadata"("p_table_name" "text" DEFAULT 'sessions'::"text", "p_sample_id" "text" DEFAULT NULL::"text", "p_show_all_columns" boolean DEFAULT true) RETURNS "jsonb"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $_$
DECLARE
  result jsonb := '{}'::jsonb;
  column_record record;
  enum_values text[];
  p_schema_name text := 'public';
  sample_data jsonb;
  sample_query text;
  primary_key_column text;
  column_type text;
BEGIN
  -- Get the primary key column name and its data type
  SELECT
    kcu.column_name,
    c.data_type
  INTO
    primary_key_column,
    column_type
  FROM information_schema.table_constraints tc
  JOIN information_schema.key_column_usage kcu
    ON tc.constraint_name = kcu.constraint_name
    AND tc.table_schema = kcu.table_schema
    AND tc.table_name = kcu.table_name
  JOIN information_schema.columns c
    ON kcu.column_name = c.column_name
    AND kcu.table_schema = c.table_schema
    AND kcu.table_name = c.table_name
  WHERE tc.constraint_type = 'PRIMARY KEY'
    AND tc.table_schema = p_schema_name
    AND tc.table_name = p_table_name
  LIMIT 1;
  -- Get sample data if ID is provided
  IF p_sample_id IS NOT NULL AND primary_key_column IS NOT NULL THEN
    -- Add type casting based on the column's data type
    IF column_type = 'uuid' THEN
      sample_query := format('SELECT row_to_json(t.*) FROM %I.%I t WHERE %I = $1::uuid',
                          p_schema_name, p_table_name, primary_key_column);
    ELSE
      sample_query := format('SELECT row_to_json(t.*) FROM %I.%I t WHERE %I = $1',
                          p_schema_name, p_table_name, primary_key_column);
    END IF;
    EXECUTE sample_query INTO sample_data USING p_sample_id;
  END IF;
  -- Rest of the function remains the same
  FOR column_record IN (
    SELECT
      cols.column_name,
      cols.ordinal_position,
      cols.data_type,
      cols.udt_name,
      pgd.description
    FROM information_schema.columns cols
    LEFT JOIN pg_catalog.pg_statio_all_tables st
      ON st.relname = cols.table_name AND st.schemaname = cols.table_schema
    LEFT JOIN pg_catalog.pg_description pgd
      ON pgd.objoid = st.relid AND pgd.objsubid = cols.ordinal_position
    WHERE
      cols.table_schema = p_schema_name
      AND cols.table_name = p_table_name
    ORDER BY cols.ordinal_position
  ) LOOP
    -- Reset enum_values for each column
    enum_values := NULL;
    -- Skip columns without descriptions if p_show_all_columns is false
    IF NOT p_show_all_columns AND (column_record.description IS NULL OR column_record.description = '') THEN
      CONTINUE;
    END IF;
    -- If this is a user-defined type (enum), get its values
    IF column_record.data_type = 'USER-DEFINED' THEN
      BEGIN
        SELECT array_agg(e.enumlabel)
        INTO enum_values
        FROM pg_type t
        JOIN pg_enum e ON e.enumtypid = t.oid
        JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
        WHERE t.typname = column_record.udt_name;
      EXCEPTION WHEN OTHERS THEN
        -- If there's an error, just continue without enum values
        NULL;
      END;
    END IF;
    -- Build the column metadata
    IF enum_values IS NOT NULL THEN
      -- Include enum values if available
      result := result || jsonb_build_object(
        column_record.column_name,
        jsonb_build_object(
          'description', COALESCE(column_record.description, ''),
          'allowed_values', enum_values,
          'value', CASE
                    WHEN sample_data IS NOT NULL THEN
                      sample_data->>column_record.column_name
                    ELSE
                      NULL
                   END
        )
      );
    ELSE
      -- Standard column without enum values
      result := result || jsonb_build_object(
        column_record.column_name,
        jsonb_build_object(
          'data_type', column_record.data_type,
          'description', COALESCE(column_record.description, ''),
          'value', CASE
                    WHEN sample_data IS NOT NULL THEN
                      sample_data->>column_record.column_name
                    ELSE
                      NULL
                   END
        )
      );
    END IF;
  END LOOP;
  -- Return the result
  RETURN result;
END;
$_$;


CREATE TABLE IF NOT EXISTS "public"."name_translations" (
    "id" bigint NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "firstname_original" "text",
    "firstname_russian" "text",
    "firstname_probability" smallint,
    "lastname_original" "text",
    "lastname_russian" "text",
    "lastname_probability" smallint,
    "gender" "public"."gender",
    "gender_probability" smallint,
    "model" "text",
    "temperature" real,
    "gender_from_dataset" "public"."gender",
    "category" "text",
    "complexity" "text"
);
ALTER TABLE "public"."name_translations" ALTER COLUMN "id" ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME "public"."name_translations_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE IF NOT EXISTS "public"."sessions" (
    "session_id" "uuid" DEFAULT "uuid_generate_v4"() NOT NULL,
    "telegram_nickname" "text",
    "telegram_id" "text" NOT NULL,
    "phone" "text",
    "first_name" "text",
    "middle_name" "text",
    "last_name" "text",
    "height" smallint,
    "current_weight" smallint,
    "age" smallint,
    "ideal_weight" smallint,
    "country" "text",
    "main_goal" "text",
    "barriers" "text",
    "medical_notes" "text",
    "diet_history" "text",
    "watched_live" "public"."watched_live_enum",
    "shipping_postal_address" "text",
    "shipping_method" "public"."shipping_method_enum",
    "payment_method" character varying(100),
    "payment_products_ordered" "jsonb",
    "payment_order_price" numeric(10,2),
    "payment_actual_payment" numeric(10,2),
    "preferred_flavors" "jsonb",
    "measurements" "jsonb",
    "photos" "jsonb",
    "date_first_contact" timestamp with time zone DEFAULT "now"() NOT NULL,
    "date_last_interaction" timestamp with time zone,
    "conversation_status" "public"."conversation_status_enum" DEFAULT 'active'::"public"."conversation_status_enum",
    "current_funnel_step_number" smallint DEFAULT '1'::smallint,
    "payment_status" "public"."payment_status_enum",
    "order_status" "public"."order_status_enum",
    "blocked_reason" "text",
    "gender" "public"."gender",
    "shipping_postcode" "text"
);
COMMENT ON COLUMN "public"."sessions"."telegram_nickname" IS 'Ник клиента в Telegram';
COMMENT ON COLUMN "public"."sessions"."telegram_id" IS 'Telegram ID клиента';
COMMENT ON COLUMN "public"."sessions"."phone" IS 'Номер телефона клиента';
COMMENT ON COLUMN "public"."sessions"."first_name" IS 'Имя клиента';
COMMENT ON COLUMN "public"."sessions"."middle_name" IS 'Отчество клиента';
COMMENT ON COLUMN "public"."sessions"."last_name" IS 'Фамилия клиента';
COMMENT ON COLUMN "public"."sessions"."height" IS 'Рост клиента';
COMMENT ON COLUMN "public"."sessions"."current_weight" IS 'Текущий вес клиента';
COMMENT ON COLUMN "public"."sessions"."age" IS 'Возраст клиента';
COMMENT ON COLUMN "public"."sessions"."ideal_weight" IS 'Вес, до которого клиент хочет похудеть';
COMMENT ON COLUMN "public"."sessions"."country" IS 'Страна проживания клиента';
COMMENT ON COLUMN "public"."sessions"."main_goal" IS 'Главная причина похудеть';
COMMENT ON COLUMN "public"."sessions"."barriers" IS 'Что мешает похудеть';
COMMENT ON COLUMN "public"."sessions"."medical_notes" IS 'Медицинские особенности, наличие аллергии';
COMMENT ON COLUMN "public"."sessions"."diet_history" IS 'Диеты, которые клиент пробовал раньше';
COMMENT ON COLUMN "public"."sessions"."watched_live" IS 'Платформа просмотра прямого эфира (Youtube, Telegram, не смотрел)';
COMMENT ON COLUMN "public"."sessions"."shipping_postal_address" IS 'Полный адрес клиента (город, улица, дом, корпус, квартира)';
COMMENT ON COLUMN "public"."sessions"."shipping_method" IS 'Способ доставки';
COMMENT ON COLUMN "public"."sessions"."current_funnel_step_number" IS 'Номер текущего этапа воронки';
COMMENT ON COLUMN "public"."sessions"."payment_status" IS 'Статус оплаты заказа';
COMMENT ON COLUMN "public"."sessions"."order_status" IS 'Статус доставки заказа';
COMMENT ON COLUMN "public"."sessions"."gender" IS 'Пол клиента (мужчина/женщина)';
COMMENT ON COLUMN "public"."sessions"."shipping_postcode" IS 'Почтовый индекс клиента для доставки';
ALTER TABLE ONLY "public"."sessions"
    ADD CONSTRAINT "clients_pkey" PRIMARY KEY ("session_id");
ALTER TABLE ONLY "public"."name_translations"
    ADD CONSTRAINT "name_translations_id_key" UNIQUE ("id");
ALTER TABLE ONLY "public"."name_translations"
    ADD CONSTRAINT "name_translations_pkey" PRIMARY KEY ("id");
