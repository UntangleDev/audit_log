CREATE TABLE __TABLE__ (
  id uuid PRIMARY KEY,
  occurred_at timestamptz NOT NULL DEFAULT transaction_timestamp(),
  action text NOT NULL,
  actor_type text NOT NULL,
  actor_id text NOT NULL,
  actor_label text,
  subject_type text NOT NULL,
  subject_id text NOT NULL,
  subject_version_at timestamptz,
  reason text,
  correlation_id uuid NOT NULL,
  causation_id uuid,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT audit_events_action_not_blank
    CHECK (btrim(action) <> ''),
  CONSTRAINT audit_events_action_trimmed
    CHECK (action !~ '^[[:space:]]|[[:space:]]$'),
  CONSTRAINT audit_events_actor_type_not_blank
    CHECK (btrim(actor_type) <> ''),
  CONSTRAINT audit_events_actor_id_not_blank
    CHECK (btrim(actor_id) <> ''),
  CONSTRAINT audit_events_subject_type_not_blank
    CHECK (btrim(subject_type) <> ''),
  CONSTRAINT audit_events_subject_id_not_blank
    CHECK (btrim(subject_id) <> ''),
  CONSTRAINT audit_events_reason_not_blank
    CHECK (reason IS NULL OR btrim(reason) <> ''),
  CONSTRAINT audit_events_metadata_object
    CHECK (jsonb_typeof(metadata) = 'object')
);

-- audit_log:split
CREATE INDEX __SUBJECT_INDEX__
  ON __TABLE__ (subject_type, subject_id, occurred_at DESC, id DESC);

-- audit_log:split
CREATE INDEX __CORRELATION_INDEX__
  ON __TABLE__ (correlation_id, occurred_at ASC, id ASC);

-- audit_log:split
CREATE INDEX __ACTOR_INDEX__
  ON __TABLE__ (actor_type, actor_id, occurred_at DESC, id DESC);

-- audit_log:split
CREATE INDEX __TIMELINE_INDEX__
  ON __TABLE__ (occurred_at DESC, id DESC);

-- audit_log:split
CREATE FUNCTION __FUNCTION__()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
BEGIN
  RAISE EXCEPTION
    'audit_events is append-only; UPDATE and DELETE are not allowed; insert a corrective event instead'
    USING ERRCODE = '55000';
END
$function$;

-- audit_log:split
CREATE TRIGGER audit_log_prevent_mutation
  BEFORE UPDATE OR DELETE ON __TABLE__
  FOR EACH ROW
  EXECUTE FUNCTION __FUNCTION__();

-- audit_log:split
ALTER TABLE __TABLE__
  ENABLE ALWAYS TRIGGER audit_log_prevent_mutation;
