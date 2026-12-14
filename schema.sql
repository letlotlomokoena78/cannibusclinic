CREATE TABLE IF NOT EXISTS orders (
  id uuid PRIMARY KEY,
  order_number varchar(20) NOT NULL UNIQUE,
  items jsonb NOT NULL,
  delivery_address jsonb NOT NULL,
  currency char(3) NOT NULL DEFAULT 'ZAR' CHECK (currency = 'ZAR'),
  subtotal_cents integer NOT NULL CHECK (subtotal_cents > 0),
  shipping_cents integer NOT NULL CHECK (shipping_cents >= 0),
  total_cents integer NOT NULL CHECK (total_cents = subtotal_cents + shipping_cents),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'paid', 'cancelled', 'failed', 'returned')),
  fulfillment_status text NOT NULL DEFAULT 'awaiting_fulfillment'
    CHECK (fulfillment_status IN ('awaiting_fulfillment', 'processing', 'shipped', 'delivered', 'inventory_review')),
  tracking_reference varchar(100),
  ozow_transaction_id varchar(50) UNIQUE,
  ozow_status_message varchar(150),
  payment_attempts integer NOT NULL DEFAULT 0 CHECK (payment_attempts >= 0),
  payment_session_started_at timestamptz,
  inventory_reserved boolean NOT NULL DEFAULT false,
  terms_accepted boolean NOT NULL DEFAULT false,
  terms_version varchar(20),
  terms_accepted_at timestamptz,
  idempotency_key uuid,
  request_fingerprint char(64),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE orders
  DROP CONSTRAINT IF EXISTS orders_status_check;
ALTER TABLE orders
  ADD CONSTRAINT orders_status_check
  CHECK (status IN ('pending', 'paid', 'cancelled', 'failed', 'returned'));

ALTER TABLE orders
  ADD COLUMN IF NOT EXISTS payment_session_started_at timestamptz,
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS request_fingerprint char(64),
  ADD COLUMN IF NOT EXISTS fulfillment_status text NOT NULL DEFAULT 'awaiting_fulfillment',
  ADD COLUMN IF NOT EXISTS tracking_reference varchar(100),
  ADD COLUMN IF NOT EXISTS inventory_reserved boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS terms_accepted boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS terms_version varchar(20),
  ADD COLUMN IF NOT EXISTS terms_accepted_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'orders_fulfillment_status_check'
      AND conrelid = 'orders'::regclass
  ) THEN
    ALTER TABLE orders ADD CONSTRAINT orders_fulfillment_status_check
      CHECK (fulfillment_status IN ('awaiting_fulfillment', 'processing', 'shipped', 'delivered', 'inventory_review'));
  END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS staff_admins (
  admin_id varchar(40) PRIMARY KEY CHECK (admin_id ~ '^[A-Z0-9][A-Z0-9._@-]{5,39}$'),
  display_name varchar(80) NOT NULL,
  role text NOT NULL CHECK (role IN ('website_management', 'delivery_management', 'staff_management', 'top_management')),
  email varchar(254),
  cell_number varchar(30),
  age smallint CHECK (age IS NULL OR age BETWEEN 18 AND 120),
  login_pin_hash char(64),
  password_reset_required boolean NOT NULL DEFAULT false,
  password_hash varchar(200),
  activation_pin_hash char(64),
  activation_expires_at timestamptz,
  reset_pin_hash char(64),
  reset_expires_at timestamptz,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((activation_pin_hash IS NULL) = (activation_expires_at IS NULL)),
  CHECK ((reset_pin_hash IS NULL) = (reset_expires_at IS NULL))
);

ALTER TABLE staff_admins
  DROP CONSTRAINT IF EXISTS staff_admins_role_check;
ALTER TABLE staff_admins
  ADD CONSTRAINT staff_admins_role_check
  CHECK (role IN ('website_management', 'delivery_management', 'staff_management', 'top_management'));

CREATE TABLE IF NOT EXISTS products (
  id varchar(30) PRIMARY KEY,
  name varchar(120) NOT NULL,
  description varchar(500) NOT NULL,
  image text NOT NULL DEFAULT '',
  price_cents integer NOT NULL CHECK (price_cents > 0),
  stock_quantity integer NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE products ALTER COLUMN image TYPE text;

-- Deactivate only the original seeded demo rows. Renamed or edited products are untouched.
UPDATE products
SET active = false, updated_at = now()
WHERE (id, name, description) IN (
  ('mug', 'Sunday stoneware', 'Hand-finished ceramic mug for slow mornings.'),
  ('planter', 'Little leaf planter', 'A cheerful home for your favorite small plant.'),
  ('candle', 'Evening glow candle', 'A soft cedar and citrus blend, poured by hand.'),
  ('tote', 'Market day tote', 'Roomy recycled-cotton carryall for daily errands.')
);

ALTER TABLE staff_admins
  DROP CONSTRAINT IF EXISTS staff_admins_admin_id_check;

ALTER TABLE staff_admins
  ADD CONSTRAINT staff_admins_admin_id_check
  CHECK (admin_id ~ '^[A-Z0-9][A-Z0-9._@-]{5,39}$');

ALTER TABLE staff_admins
  ADD COLUMN IF NOT EXISTS display_name varchar(80) NOT NULL DEFAULT 'Staff member',
  ADD COLUMN IF NOT EXISTS role text NOT NULL DEFAULT 'website_management'
    CHECK (role IN ('website_management', 'delivery_management', 'staff_management', 'top_management')),
  ADD COLUMN IF NOT EXISTS email varchar(254),
  ADD COLUMN IF NOT EXISTS cell_number varchar(30),
  ADD COLUMN IF NOT EXISTS age smallint,
  ADD COLUMN IF NOT EXISTS login_pin_hash char(64),
  ADD COLUMN IF NOT EXISTS password_reset_required boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS password_hash varchar(200),
  ADD COLUMN IF NOT EXISTS activation_pin_hash char(64),
  ADD COLUMN IF NOT EXISTS activation_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS reset_pin_hash char(64),
  ADD COLUMN IF NOT EXISTS reset_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS active boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

UPDATE staff_admins SET password_hash = NULL WHERE password_hash IS NOT NULL;

UPDATE staff_admins
SET active = false, activation_pin_hash = NULL, activation_expires_at = NULL
WHERE login_pin_hash IS NULL;

CREATE TABLE IF NOT EXISTS admin_signups (
  id uuid PRIMARY KEY,
  display_name varchar(80) NOT NULL,
  email varchar(254) NOT NULL,
  cell_number varchar(30) NOT NULL,
  age smallint NOT NULL CHECK (age BETWEEN 18 AND 120),
  requested_role text NOT NULL CHECK (requested_role IN ('website_management', 'delivery_management', 'staff_management')),
  id_number_ciphertext text,
  id_number_iv varchar(32),
  id_number_tag varchar(32),
  status text NOT NULL DEFAULT 'pending_email'
    CHECK (status IN ('pending_email', 'pending_review', 'approved', 'rejected')),
  email_verified_at timestamptz,
  email_verification_hash char(64),
  verification_expires_at timestamptz,
  verification_sent_at timestamptz NOT NULL DEFAULT now(),
  verification_attempts smallint NOT NULL DEFAULT 0 CHECK (verification_attempts BETWEEN 0 AND 5),
  approved_role text CHECK (approved_role IS NULL OR approved_role IN ('website_management', 'delivery_management', 'staff_management', 'top_management')),
  approved_admin_id varchar(40) REFERENCES staff_admins(admin_id) ON DELETE SET NULL,
  credentials_sent_at timestamptz,
  reviewed_by varchar(40) REFERENCES staff_admins(admin_id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE admin_signups
  ADD COLUMN IF NOT EXISTS email_verified_at timestamptz,
  ADD COLUMN IF NOT EXISTS verification_sent_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN IF NOT EXISTS approved_admin_id varchar(40) REFERENCES staff_admins(admin_id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS credentials_sent_at timestamptz;

CREATE UNIQUE INDEX IF NOT EXISTS admin_signups_pending_email_idx
  ON admin_signups (email) WHERE status IN ('pending_email', 'pending_review');
CREATE UNIQUE INDEX IF NOT EXISTS staff_admins_email_unique_idx
  ON staff_admins (lower(email)) WHERE email IS NOT NULL AND active = true;

CREATE TABLE IF NOT EXISTS admin_sessions (
  token_hash char(64) PRIMARY KEY,
  email varchar(254),
  admin_id varchar(40) REFERENCES staff_admins(admin_id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE admin_sessions
  ADD COLUMN IF NOT EXISTS admin_id varchar(40) REFERENCES staff_admins(admin_id) ON DELETE CASCADE;

ALTER TABLE admin_sessions
  ALTER COLUMN email DROP NOT NULL;

CREATE TABLE IF NOT EXISTS admin_delivery_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  recipient_name varchar(100) NOT NULL,
  email text NOT NULL,
  phone varchar(30) NOT NULL,
  address varchar(150) NOT NULL,
  address2 varchar(100) NOT NULL DEFAULT '',
  city varchar(100) NOT NULL,
  province varchar(50) NOT NULL,
  postal_code varchar(16) NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admin_ozow_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  site_code varchar(100) NOT NULL,
  private_key_ciphertext text NOT NULL,
  api_key_ciphertext text NOT NULL,
  is_test boolean NOT NULL DEFAULT true,
  api_base_url varchar(255) NOT NULL DEFAULT 'https://api.ozow.com',
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admin_smtp_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  host varchar(255) NOT NULL,
  port integer NOT NULL CHECK (port BETWEEN 1 AND 65535),
  secure boolean NOT NULL DEFAULT false,
  auth_enabled boolean NOT NULL DEFAULT true,
  username varchar(254) NOT NULL DEFAULT '',
  password_ciphertext text NOT NULL,
  sender varchar(254) NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE admin_smtp_settings
  ADD COLUMN IF NOT EXISTS auth_enabled boolean NOT NULL DEFAULT true,
  ALTER COLUMN username SET DEFAULT '',
  ALTER COLUMN username SET NOT NULL;

CREATE TABLE IF NOT EXISTS site_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  store_open boolean NOT NULL DEFAULT true,
  announcement_text varchar(240) NOT NULL DEFAULT 'Thoughtful goods, delivered across South Africa',
  shipping_fee_cents integer NOT NULL DEFAULT 6000 CHECK (shipping_fee_cents BETWEEN 0 AND 999999999),
  free_shipping_threshold_cents integer NOT NULL DEFAULT 75000 CHECK (free_shipping_threshold_cents BETWEEN 0 AND 999999999),
  advert_enabled boolean NOT NULL DEFAULT false,
  advert_media_type varchar(10) NOT NULL DEFAULT '',
  advert_media text NOT NULL DEFAULT '',
  advert_alt_text varchar(160) NOT NULL DEFAULT '',
  advert_headline varchar(120) NOT NULL DEFAULT '',
  advert_message varchar(300) NOT NULL DEFAULT '',
  advert_button_text varchar(40) NOT NULL DEFAULT '',
  advert_button_url varchar(500) NOT NULL DEFAULT '',
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_enabled boolean NOT NULL DEFAULT false;
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_media_type varchar(10) NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_media text NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_alt_text varchar(160) NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_headline varchar(120) NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_message varchar(300) NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_button_text varchar(40) NOT NULL DEFAULT '';
ALTER TABLE site_settings ADD COLUMN IF NOT EXISTS advert_button_url varchar(500) NOT NULL DEFAULT '';

INSERT INTO site_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

ALTER TABLE admin_delivery_settings ALTER COLUMN email TYPE text;

CREATE TABLE IF NOT EXISTS admin_audit_log (
  id bigserial PRIMARY KEY,
  admin_email varchar(254),
  admin_id varchar(40),
  action varchar(50) NOT NULL,
  entity_type varchar(30) NOT NULL,
  entity_id varchar(80) NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE admin_audit_log
  ADD COLUMN IF NOT EXISTS admin_id varchar(40);

ALTER TABLE admin_audit_log
  ALTER COLUMN admin_email DROP NOT NULL;

CREATE TABLE IF NOT EXISTS admin_login_challenges (
  token_hash char(64) PRIMARY KEY,
  admin_id varchar(40) NOT NULL REFERENCES staff_admins(admin_id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS orders_idempotency_key_idx ON orders (idempotency_key);
CREATE UNIQUE INDEX IF NOT EXISTS staff_admins_login_pin_hash_idx
  ON staff_admins (login_pin_hash) WHERE login_pin_hash IS NOT NULL;

CREATE INDEX IF NOT EXISTS orders_created_at_idx ON orders (created_at DESC);
CREATE INDEX IF NOT EXISTS orders_status_created_at_idx ON orders (status, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_fulfillment_created_at_idx ON orders (fulfillment_status, created_at DESC);
CREATE INDEX IF NOT EXISTS admin_sessions_expires_at_idx ON admin_sessions (expires_at);
CREATE INDEX IF NOT EXISTS admin_sessions_admin_id_idx ON admin_sessions (admin_id);
CREATE INDEX IF NOT EXISTS admin_login_challenges_expires_at_idx ON admin_login_challenges (expires_at);
CREATE INDEX IF NOT EXISTS admin_login_challenges_admin_id_idx ON admin_login_challenges (admin_id);
CREATE INDEX IF NOT EXISTS admin_audit_log_created_at_idx ON admin_audit_log (created_at DESC);
