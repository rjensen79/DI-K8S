-- Fake data for DI scan tests. All values are random and invented. No real person is in it.
-- Idempotent: it does nothing when schema crm exists. Deterministic: same data on every run.
-- Sensitive types on purpose: names, e-mail, phone, US SSN, date of birth, address, IP address,
-- credit card (Luhn valid), IBAN (check digits valid), health data, salary, and free text with PII.
\set ON_ERROR_STOP on
SELECT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'crm') AS done \gset
\if :done
  \echo 'Schema crm exists. Seed skipped.'
  \quit
\endif

SELECT setseed(0.42);

CREATE SCHEMA crm; CREATE SCHEMA hr; CREATE SCHEMA health; CREATE SCHEMA finance; CREATE SCHEMA shop;

-- ---------- helper functions (schema public, kept: useful for more rows later) ----------
CREATE OR REPLACE FUNCTION public.pick(a text[]) RETURNS text LANGUAGE sql AS
  $$ SELECT a[1 + floor(random() * array_length(a, 1))::int] $$;

CREATE OR REPLACE FUNCTION public.fake_card(prefix text DEFAULT '4') RETURNS text LANGUAGE plpgsql AS $$
DECLARE body text; sum int := 0; d int; i int;
BEGIN
  body := prefix || lpad(floor(random() * 10 ^ (15 - length(prefix)))::bigint::text, 15 - length(prefix), '0');
  FOR i IN 1..15 LOOP                       -- Luhn: double every second digit, from the right
    d := substr(body, 16 - i, 1)::int;
    IF i % 2 = 1 THEN d := d * 2; IF d > 9 THEN d := d - 9; END IF; END IF;
    sum := sum + d;
  END LOOP;
  RETURN body || ((10 - sum % 10) % 10)::text;
END $$;

CREATE OR REPLACE FUNCTION public.fake_iban() RETURNS text LANGUAGE plpgsql AS $$
DECLARE bban text := lpad(floor(random() * 1e18)::bigint::text, 18, '0'); chk int;
BEGIN
  chk := 98 - ((bban || '131400')::numeric % 97)::int;   -- DE = 13 14, then 00
  RETURN 'DE' || lpad(chk::text, 2, '0') || bban;
END $$;

CREATE OR REPLACE FUNCTION public.fake_ssn() RETURNS text LANGUAGE sql AS $$
  SELECT lpad((100 + floor(random() * 566))::int::text, 3, '0') || '-' ||
         lpad((1 + floor(random() * 99))::int::text, 2, '0') || '-' ||
         lpad((1 + floor(random() * 9999))::int::text, 4, '0') $$;

CREATE OR REPLACE FUNCTION public.fake_phone() RETURNS text LANGUAGE sql AS $$
  SELECT '+1-' || (200 + floor(random() * 700))::int || '-555-' || lpad(floor(random() * 10000)::int::text, 4, '0') $$;

CREATE OR REPLACE FUNCTION public.fake_ip() RETURNS inet LANGUAGE sql AS $$
  SELECT ((1 + floor(random() * 222))::int || '.' || floor(random() * 256)::int || '.' ||
          floor(random() * 256)::int || '.' || (1 + floor(random() * 254))::int)::inet $$;

-- ---------- crm ----------
CREATE TABLE crm.customers (
  customer_id   serial PRIMARY KEY,
  first_name    text NOT NULL,
  last_name     text NOT NULL,
  email         text NOT NULL,
  phone         text,
  date_of_birth date,
  ssn           text,
  street        text,
  city          text,
  state         text,
  postal_code   text,
  country       text DEFAULT 'US',
  ip_address    inet,
  created_at    timestamptz DEFAULT now()
);
INSERT INTO crm.customers (first_name, last_name, email, phone, date_of_birth, ssn, street, city, state, postal_code, ip_address, created_at)
SELECT f, l,
       lower(f || '.' || l || g || '@' || public.pick(ARRAY['example.com','example.org','mail.test','demo.invalid'])),
       public.fake_phone(),
       date '1945-01-01' + floor(random() * 22000)::int,
       public.fake_ssn(),
       (1 + floor(random() * 9899))::int || ' ' || public.pick(ARRAY['Main','Oak','Maple','Cedar','Elm','Pine','Lake','Hill','Park','River']) || ' ' || public.pick(ARRAY['Street','Avenue','Road','Lane','Drive']),
       public.pick(ARRAY['Springfield','Riverton','Fairview','Georgetown','Clinton','Salem','Madison','Franklin','Arlington','Oxford']),
       public.pick(ARRAY['CA','NY','TX','WA','IL','MA','CO','FL','OH','GA']),
       lpad(floor(random() * 99999)::int::text, 5, '0'),
       public.fake_ip(),
       now() - (random() * interval '1500 days')
FROM (SELECT g,
             public.pick(ARRAY['James','Mary','Robert','Patricia','John','Jennifer','Michael','Linda','David','Elizabeth','William','Barbara','Richard','Susan','Joseph','Jessica','Thomas','Sarah','Charles','Karen','Daniel','Nancy','Matthew','Lisa','Anthony','Betty','Mark','Helen','Paul','Sandra','Steven','Donna','Andrew','Carol','Kevin','Ruth','Brian','Sharon','George','Laura']) AS f,
             public.pick(ARRAY['Smith','Johnson','Williams','Brown','Jones','Garcia','Miller','Davis','Rodriguez','Martinez','Hernandez','Lopez','Gonzalez','Wilson','Anderson','Thomas','Taylor','Moore','Jackson','Martin','Lee','Perez','Thompson','White','Harris','Sanchez','Clark','Ramirez','Lewis','Robinson','Walker','Young','Allen','King','Wright','Scott','Torres','Nguyen','Hill','Flores']) AS l
      FROM generate_series(1, 5000) g) s;

CREATE TABLE crm.support_tickets (
  ticket_id   serial PRIMARY KEY,
  customer_id int REFERENCES crm.customers,
  subject     text,
  body        text,           -- free text with PII inside
  created_at  timestamptz DEFAULT now()
);
INSERT INTO crm.support_tickets (customer_id, subject, body, created_at)
SELECT c.customer_id,
       public.pick(ARRAY['Cannot log in','Wrong invoice','Change of address','Card declined','Delete my data','Order not delivered']),
       'Hello, this is ' || c.first_name || ' ' || c.last_name || '. Please call me at ' || c.phone ||
       ' or write to ' || c.email || '. ' ||
       public.pick(ARRAY['My card ending ' || right(public.fake_card(), 4) || ' was charged twice.',
                         'My SSN ' || c.ssn || ' is wrong in your records.',
                         'I moved to ' || c.street || ', ' || c.city || '.',
                         'Please send the refund to IBAN ' || public.fake_iban() || '.']),
       c.created_at + random() * interval '200 days'
FROM crm.customers c, generate_series(1, 1) WHERE random() < 0.6;

-- ---------- hr ----------
CREATE TABLE hr.employees (
  employee_id   serial PRIMARY KEY,
  first_name    text, last_name text,
  work_email    text,
  personal_email text,
  phone         text,
  date_of_birth date,
  national_id   text,
  iban          text,
  department    text,
  job_title     text,
  salary        numeric(10,2),
  hire_date     date
);
INSERT INTO hr.employees (first_name, last_name, work_email, personal_email, phone, date_of_birth, national_id, iban, department, job_title, salary, hire_date)
SELECT c.first_name, c.last_name,
       lower(c.first_name || '.' || c.last_name || c.customer_id) || '@company.test',
       c.email, c.phone, c.date_of_birth, c.ssn, public.fake_iban(),
       public.pick(ARRAY['Engineering','Sales','Finance','HR','Support','Legal','Marketing']),
       public.pick(ARRAY['Engineer','Manager','Analyst','Director','Specialist','Administrator']),
       round((35000 + random() * 140000)::numeric, 2),
       date '2005-01-01' + floor(random() * 7000)::int
FROM crm.customers c WHERE c.customer_id <= 500;

-- ---------- health ----------
CREATE TABLE health.patients (
  patient_id       serial PRIMARY KEY,
  first_name       text, last_name text,
  date_of_birth    date,
  gender           text,
  insurance_number text,
  phone            text,
  email            text
);
INSERT INTO health.patients (first_name, last_name, date_of_birth, gender, insurance_number, phone, email)
SELECT first_name, last_name, date_of_birth, public.pick(ARRAY['F','M','X']),
       'INS-' || lpad(floor(random() * 1e9)::bigint::text, 9, '0'), phone, email
FROM crm.customers WHERE customer_id > 3000 AND customer_id <= 5000;

CREATE TABLE health.visits (
  visit_id   serial PRIMARY KEY,
  patient_id int REFERENCES health.patients,
  visit_date date,
  icd10_code text,
  diagnosis  text,
  medication text,
  notes      text
);
INSERT INTO health.visits (patient_id, visit_date, icd10_code, diagnosis, medication, notes)
SELECT p.patient_id, current_date - floor(random() * 1500)::int, d.code, d.name,
       public.pick(ARRAY['Metformin 500 mg','Lisinopril 10 mg','Atorvastatin 20 mg','Ibuprofen 400 mg','Amoxicillin 500 mg','Salbutamol inhaler']),
       'Patient ' || p.first_name || ' ' || p.last_name || ' reports improvement. Follow-up in ' || (1 + floor(random() * 12))::int || ' weeks.'
FROM health.patients p
CROSS JOIN LATERAL (SELECT * FROM (VALUES ('E11.9','Type 2 diabetes'),('I10','Hypertension'),('J45.909','Asthma'),('M54.5','Low back pain'),('F32.9','Depression'),('J06.9','Upper respiratory infection'),('E78.5','Hyperlipidemia')) v(code, name)
                    ORDER BY random() LIMIT 1 + (p.patient_id % 3)) d;

-- ---------- finance ----------
CREATE TABLE finance.payment_methods (
  payment_method_id serial PRIMARY KEY,
  customer_id  int REFERENCES crm.customers,
  card_number  text,
  card_brand   text,
  card_expiry  text,
  card_holder  text,
  iban         text
);
INSERT INTO finance.payment_methods (customer_id, card_number, card_brand, card_expiry, card_holder, iban)
SELECT customer_id, public.fake_card(CASE b WHEN 0 THEN '4' WHEN 1 THEN '51' ELSE '6011' END),
       CASE b WHEN 0 THEN 'VISA' WHEN 1 THEN 'MASTERCARD' ELSE 'DISCOVER' END,
       lpad((1 + floor(random() * 12))::int::text, 2, '0') || '/' || (27 + floor(random() * 5))::int,
       upper(first_name || ' ' || last_name),
       CASE WHEN random() < 0.5 THEN public.fake_iban() END
FROM (SELECT *, floor(random() * 3)::int AS b FROM crm.customers WHERE customer_id <= 3000) c;

-- ---------- shop (mostly not sensitive: a control group for the scan) ----------
CREATE TABLE shop.products (
  product_id serial PRIMARY KEY,
  name       text, category text, price numeric(8,2), stock int
);
INSERT INTO shop.products (name, category, price, stock)
SELECT public.pick(ARRAY['Blue','Red','Green','Smart','Eco','Pro','Mini','Ultra']) || ' ' ||
       public.pick(ARRAY['Widget','Gadget','Lamp','Chair','Bottle','Backpack','Cable','Speaker']) || ' ' || g,
       public.pick(ARRAY['Home','Office','Outdoor','Electronics','Kitchen']),
       round((3 + random() * 300)::numeric, 2), floor(random() * 500)::int
FROM generate_series(1, 200) g;

CREATE TABLE shop.orders (
  order_id    serial PRIMARY KEY,
  customer_id int REFERENCES crm.customers,
  product_id  int REFERENCES shop.products,
  quantity    int,
  total       numeric(10,2),
  status      text,
  ship_to     text,
  client_ip   inet,
  ordered_at  timestamptz
);
INSERT INTO shop.orders (customer_id, product_id, quantity, total, status, ship_to, client_ip, ordered_at)
SELECT c.customer_id, p.product_id, q, round(p.price * q, 2),
       public.pick(ARRAY['new','paid','shipped','delivered','returned']),
       c.street || ', ' || c.postal_code || ' ' || c.city, public.fake_ip(),
       now() - random() * interval '700 days'
FROM generate_series(1, 15000) g
JOIN LATERAL (SELECT 1 + floor(random() * 5)::int AS q) qq ON true
JOIN crm.customers c ON c.customer_id = 1 + (g * 7919) % 5000
JOIN shop.products p ON p.product_id = 1 + (g * 104729) % 200;

-- ---------- access for scan: read on everything ----------
GRANT USAGE ON SCHEMA crm, hr, health, finance, shop TO PUBLIC;
GRANT SELECT ON ALL TABLES IN SCHEMA crm, hr, health, finance, shop TO PUBLIC;

\echo 'Seed done.'
