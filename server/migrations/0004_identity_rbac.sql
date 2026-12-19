-- 0004_identity_rbac: users, dynamic roles/permissions, devices, sessions, OTP, audit log
-- (T101, T102, T105, T107; M01, M14). Down: drop in reverse order.

CREATE TABLE users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone         text UNIQUE,                    -- E.164; customers log in with phone + OTP
  email         text UNIQUE,
  password_hash text,                           -- Argon2id; NULL for OTP-only customers
  full_name     text,
  locale        text NOT NULL DEFAULT 'ar' CHECK (locale IN ('ar', 'en')),
  status        text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'deleted')),
  is_system     boolean NOT NULL DEFAULT false, -- protects the seeded Super Admin
  last_login_at timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT users_has_identifier CHECK (phone IS NOT NULL OR email IS NOT NULL)
);
CREATE TRIGGER users_set_updated_at BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE roles (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code        text NOT NULL UNIQUE,             -- e.g. super_admin, delivery
  name_ar     text NOT NULL,
  name_en     text NOT NULL,
  is_system   boolean NOT NULL DEFAULT false,   -- built-in roles cannot be deleted
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Registry of every permission the system knows: resource + action.
CREATE TABLE permissions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  resource    text NOT NULL,                    -- e.g. orders, stores.prices
  action      text NOT NULL,                    -- view, create, update, delete, approve, export...
  description text,
  UNIQUE (resource, action)
);

CREATE TABLE role_permissions (
  role_id       uuid NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  permission_id uuid NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  scope         text NOT NULL DEFAULT 'all' CHECK (scope IN ('all', 'zone', 'store', 'own')),
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE user_roles (
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role_id    uuid NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  granted_by uuid REFERENCES users(id),
  granted_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role_id)
);

-- Per-user exceptions on top of role permissions (allow or explicit deny).
CREATE TABLE user_permission_overrides (
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  permission_id uuid NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  effect        text NOT NULL CHECK (effect IN ('allow', 'deny')),
  scope         text NOT NULL DEFAULT 'all' CHECK (scope IN ('all', 'zone', 'store', 'own')),
  PRIMARY KEY (user_id, permission_id)
);

CREATE TABLE devices (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  fingerprint text NOT NULL,                    -- client-generated install id
  platform    text NOT NULL CHECK (platform IN ('android', 'ios', 'windows', 'web')),
  name        text,
  push_token  text,
  first_seen_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, fingerprint)
);

-- Refresh-token sessions with rotation. Only a hash of the token is stored.
CREATE TABLE sessions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id     uuid REFERENCES devices(id) ON DELETE SET NULL,
  family_id     uuid NOT NULL,                  -- all rotations of one login share a family
  token_hash    text NOT NULL UNIQUE,
  expires_at    timestamptz NOT NULL,
  rotated_at    timestamptz,                    -- set when exchanged for a newer token
  revoked_at    timestamptz,
  revoke_reason text,
  ip            inet,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sessions_user_idx ON sessions (user_id) WHERE revoked_at IS NULL;
CREATE INDEX sessions_family_idx ON sessions (family_id);

CREATE TABLE otp_codes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone       text NOT NULL,
  purpose     text NOT NULL CHECK (purpose IN ('login', 'delivery_confirm')),
  code_hash   text NOT NULL,                    -- never store the code itself
  expires_at  timestamptz NOT NULL,
  attempts    integer NOT NULL DEFAULT 0,
  max_attempts integer NOT NULL DEFAULT 5,
  consumed_at timestamptz,
  ip          inet,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX otp_codes_lookup_idx ON otp_codes (phone, purpose, created_at DESC);

CREATE TABLE login_attempts (
  id         bigserial PRIMARY KEY,
  identifier text NOT NULL,                     -- phone or email
  ip         inet,
  success    boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX login_attempts_idx ON login_attempts (identifier, created_at DESC);

-- Append-only audit trail (14-05).
CREATE TABLE audit_log (
  id          bigserial PRIMARY KEY,
  at          timestamptz NOT NULL DEFAULT now(),
  actor_id    uuid,
  actor_ip    inet,
  device_id   uuid,
  action      text NOT NULL,                    -- e.g. price.update, role.grant, login.success
  entity_type text,
  entity_id   text,
  before      jsonb,
  after       jsonb,
  request_id  text
);
CREATE INDEX audit_log_actor_idx ON audit_log (actor_id, at DESC);
CREATE INDEX audit_log_entity_idx ON audit_log (entity_type, entity_id, at DESC);
CREATE TRIGGER audit_log_append_only BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION forbid_modification();

-- Sensitive operations waiting for a second person (maker-checker, T108).
CREATE TABLE approvals (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind          text NOT NULL,                  -- e.g. refund, settlement, pay_rule_change
  payload       jsonb NOT NULL,
  requested_by  uuid NOT NULL REFERENCES users(id),
  status        text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'expired')),
  decided_by    uuid REFERENCES users(id),
  decided_at    timestamptz,
  decision_note text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  -- the approver must differ from the requester
  CONSTRAINT approvals_two_people CHECK (decided_by IS NULL OR decided_by <> requested_by)
);
CREATE INDEX approvals_pending_idx ON approvals (kind, created_at) WHERE status = 'pending';

-- Built-in roles (M01). Permissions are attached by seed code from the permission registry.
INSERT INTO roles (code, name_ar, name_en, is_system) VALUES
  ('super_admin',      'مدير النظام الأعلى', 'Super Admin',      true),
  ('admin',            'مدير',               'Admin',            true),
  ('supervisor',       'مشرف',               'Supervisor',       true),
  ('data_entry',       'مدخل بيانات',        'Data Entry',       true),
  ('accountant',       'محاسب',              'Accountant',       true),
  ('customer_support', 'خدمة الزبائن',       'Customer Support', true),
  ('delivery',         'دلفري',              'Delivery',         true),
  ('customer',         'زبون',               'Customer',         true);
