-- 0003_settings: runtime-editable settings and feature flags with full history (T014, 08-14).
-- Down: DROP TABLE feature_flags; DROP TABLE settings_history; DROP TABLE settings;

CREATE TABLE settings (
  key         text PRIMARY KEY,
  value       jsonb NOT NULL,
  description text,
  version     integer NOT NULL DEFAULT 1,
  updated_by  uuid,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE settings_history (
  id         bigserial PRIMARY KEY,
  key        text NOT NULL,
  value      jsonb NOT NULL,
  version    integer NOT NULL,
  changed_by uuid,
  changed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX settings_history_key_idx ON settings_history (key, version);

CREATE TRIGGER settings_history_append_only
  BEFORE UPDATE OR DELETE ON settings_history
  FOR EACH ROW EXECUTE FUNCTION forbid_modification();

CREATE FUNCTION settings_track() RETURNS trigger AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.version = OLD.version + 1;
    NEW.updated_at = now();
  END IF;
  INSERT INTO settings_history (key, value, version, changed_by)
  VALUES (NEW.key, NEW.value, NEW.version, NEW.updated_by);
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- BEFORE so NEW.version can be adjusted; the history row is written in the same statement.
CREATE TRIGGER settings_track_ins BEFORE INSERT ON settings
  FOR EACH ROW EXECUTE FUNCTION settings_track();
CREATE TRIGGER settings_track_upd BEFORE UPDATE ON settings
  FOR EACH ROW EXECUTE FUNCTION settings_track();

CREATE TABLE feature_flags (
  key             text PRIMARY KEY,
  enabled         boolean NOT NULL DEFAULT false,
  rollout_percent integer NOT NULL DEFAULT 100 CHECK (rollout_percent BETWEEN 0 AND 100),
  description     text,
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER feature_flags_set_updated_at BEFORE UPDATE ON feature_flags
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
