-- More fake data for DI demos and policies. All values are random and invented.
-- Idempotent: it does nothing when schema eu exists. It needs the helper functions from seed.sql (schema public).
-- New data types: UK NI number, UK postcode, US passport, US driver license, US ZIP code, secrets (tokens, keys), stale records.
\set ON_ERROR_STOP on
SELECT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'eu') AS done \gset
\if :done
  \echo 'Schema eu exists. Extra seed skipped.'
  \quit
\endif

SELECT setseed(0.2026);
CREATE SCHEMA eu; CREATE SCHEMA legal; CREATE SCHEMA ops; CREATE SCHEMA archive;

CREATE OR REPLACE FUNCTION public.fake_ni() RETURNS text LANGUAGE sql AS $$
  SELECT substr('ABCEGHJKLMNPRSTWXYZ', 1 + floor(random()*19)::int, 1) || substr('ABCEGHJKLMNPRSTWXYZ', 1 + floor(random()*19)::int, 1)
         || lpad(floor(random()*1000000)::int::text, 6, '0') || substr('ABCD', 1 + floor(random()*4)::int, 1) $$;
CREATE OR REPLACE FUNCTION public.fake_ukpost() RETURNS text LANGUAGE sql AS $$
  SELECT public.pick(ARRAY['SW','EC','M','B','LS','EH']) || (1 + floor(random()*20))::int || ' ' || (1 + floor(random()*9))::int
         || substr('ABDEFGHJLNPQRSTUWXYZ', 1 + floor(random()*20)::int, 1) || substr('ABDEFGHJLNPQRSTUWXYZ', 1 + floor(random()*20)::int, 1) $$;
CREATE OR REPLACE FUNCTION public.rand_str(n int, chars text DEFAULT 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789') RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(substr(chars, 1 + floor(random()*length(chars))::int, 1), '') FROM generate_series(1, n) $$;

-- eu: GDPR customers (NI number, UK postcode, IBAN, e-mail, phone)
CREATE TABLE eu.customers (
  id serial PRIMARY KEY, full_name text, email text, ni_number text, postcode text, iban text, phone text, date_of_birth date);
INSERT INTO eu.customers (full_name, email, ni_number, postcode, iban, phone, date_of_birth)
SELECT f || ' ' || l, lower(f || '.' || l) || i || '@example-eu.co.uk', public.fake_ni(), public.fake_ukpost(), public.fake_iban(),
       '+44 7' || lpad(floor(random()*1e9)::bigint::text, 9, '0'), date '1950-01-01' + floor(random()*17000)::int
FROM generate_series(1, 1500) i,
     LATERAL (SELECT public.pick(ARRAY['Oliver','Amelia','George','Isla','Harry','Ava','Jack','Mia','Charlie','Grace']) f,
                     public.pick(ARRAY['Smith','Jones','Taylor','Brown','Wilson','Evans','Thomas','Roberts','Walker','Wright']) l) n;

-- legal: ID documents (passport, driver license, ZIP code)
CREATE TABLE legal.id_documents (
  id serial PRIMARY KEY, full_name text, passport_no text, driver_license text, issuing_state text, zip_code text, date_of_birth date);
INSERT INTO legal.id_documents (full_name, passport_no, driver_license, issuing_state, zip_code, date_of_birth)
SELECT public.pick(ARRAY['James','Mary','Robert','Patricia','John','Jennifer','Michael','Linda']) || ' ' ||
       public.pick(ARRAY['Miller','Davis','Garcia','Martinez','Anderson','Thomas','Moore','Martin']),
       lpad(floor(random()*1e9)::bigint::text, 9, '0'),
       substr('ABCDEFGHJKLMNPRSTUVWXYZ', 1 + floor(random()*23)::int, 1) || lpad(floor(random()*1e7)::bigint::text, 7, '0'),
       public.pick(ARRAY['TX','CA','NY','IL','FL','CO']), lpad(floor(10000 + random()*89999)::int::text, 5, '0'),
       date '1950-01-01' + floor(random()*17000)::int
FROM generate_series(1, 800);

-- ops: secrets stored in plain text (fake values with the right format)
CREATE TABLE ops.service_credentials (
  id serial PRIMARY KEY, service text, owner_team text, api_key text, access_key_id text, secret_access_key text, github_token text, created date);
INSERT INTO ops.service_credentials (service, owner_team, api_key, access_key_id, secret_access_key, github_token, created)
SELECT public.pick(ARRAY['billing','crm','etl','reporting','mailer','search']), public.pick(ARRAY['platform','data','web','finance']),
       'sk_live_' || public.rand_str(24), 'AKIA' || public.rand_str(16, 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'), public.rand_str(40),
       'ghp_' || public.rand_str(36), date '2022-01-01' + floor(random()*1000)::int
FROM generate_series(1, 150);

-- archive: old customer records, last change 2016-2019 (stale data)
CREATE TABLE archive.legacy_customers (
  id serial PRIMARY KEY, full_name text, email text, ssn text, card_number text, date_of_birth date, last_modified date);
INSERT INTO archive.legacy_customers (full_name, email, ssn, card_number, date_of_birth, last_modified)
SELECT public.pick(ARRAY['Barbara','William','Elizabeth','David','Susan','Joseph']) || ' ' || public.pick(ARRAY['Clark','Lewis','Lee','Hall','Allen','Young']),
       'old' || i || '@example-legacy.com', public.fake_ssn(), public.fake_card('4'), date '1945-01-01' + floor(random()*18000)::int,
       date '2016-01-01' + floor(random()*1400)::int
FROM generate_series(1, 1200) i;

\echo 'Extra seed done: eu.customers 1500, legal.id_documents 800, ops.service_credentials 150, archive.legacy_customers 1200.'
