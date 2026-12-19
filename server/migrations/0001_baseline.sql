-- 0001_baseline: extensions, shared domains and helpers used by all modules.
-- Down: not reversible by design (extensions/domains are depended on by every later migration).

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid(), digest()
CREATE EXTENSION IF NOT EXISTS pg_trgm;    -- Arabic/English fuzzy search (T210)

-- Money: always NUMERIC(18,4), never floating point (AGENTS.md).
CREATE DOMAIN money_amount AS NUMERIC(18,4);

-- ISO currency code restricted to the two supported currencies (GEN-4).
CREATE DOMAIN currency_code AS CHAR(3)
  CHECK (VALUE IN ('USD', 'LBP'));

-- Generic trigger function: keeps updated_at current.
CREATE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Generic trigger function: makes a table append-only (audit log, ledger, price history).
-- Attach with: CREATE TRIGGER ... BEFORE UPDATE OR DELETE ON <table>
--              FOR EACH ROW EXECUTE FUNCTION forbid_modification();
CREATE FUNCTION forbid_modification() RETURNS trigger AS $$
BEGIN
  RAISE EXCEPTION 'table % is append-only', TG_TABLE_NAME
    USING ERRCODE = 'restrict_violation';
END;
$$ LANGUAGE plpgsql;
