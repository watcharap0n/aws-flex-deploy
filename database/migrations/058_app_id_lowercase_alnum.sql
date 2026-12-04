-- 058: an app id may hold lowercase letters as well as digits (e.g. Glue apps "l..."),
-- not only digits. Uppercase stays rejected: callers lowercase the app id before upload,
-- and landing already only accepts lowercase batch refs.
--
-- Widens, in place and on whatever is live:
--   * every CHECK of the form app_id ~ '^[0-9]+$' (also target_app_id, platform.workspace);
--   * every function whose body parses the app out of a batch_ref
--     (YYYY-MM-DD-HHMMSS-<app>-<12 hex>) or checks an app with '^[0-9]+$'.
-- Existing rows are all digits, so they still pass. Idempotent: a second run finds nothing.
-- Rollback: 058_app_id_lowercase_alnum_rollback.sql (fails if a letter app id was stored since).

BEGIN;

DO $migration$
DECLARE
    r record;
    def text;
    n_checks int := 0;
    n_funcs int := 0;
BEGIN
    FOR r IN
        SELECT c.conrelid::regclass AS rel, c.conname, pg_get_constraintdef(c.oid) AS def
        FROM pg_constraint c
        WHERE c.contype = 'c'
          AND pg_get_constraintdef(c.oid) LIKE '%app_id ~ ''^[0-9]+$''%'
    LOOP
        def := replace(r.def, '''^[0-9]+$''', '''^[a-z0-9]+$''');
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', r.rel, r.conname);
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I %s NOT VALID', r.rel, r.conname, def);
        EXECUTE format('ALTER TABLE %s VALIDATE CONSTRAINT %I', r.rel, r.conname);
        n_checks := n_checks + 1;
    END LOOP;

    FOR r IN
        SELECT p.oid
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
          AND (p.prosrc LIKE '%-([0-9]+)-[0-9a-f]{12}%'
            OR p.prosrc LIKE '%-[0-9]+-[0-9a-f]{12}%'
            OR p.prosrc LIKE '%app_id ~ ''^[0-9]+$''%'
            OR p.prosrc LIKE '%workspace_app !~ ''^[0-9]+$''%')
    LOOP
        def := pg_get_functiondef(r.oid);
        def := replace(def, '-([0-9]+)-[0-9a-f]{12}', '-([a-z0-9]+)-[0-9a-f]{12}');
        def := replace(def, '-[0-9]+-[0-9a-f]{12}', '-[a-z0-9]+-[0-9a-f]{12}');
        def := replace(def, 'app_id ~ ''^[0-9]+$''', 'app_id ~ ''^[a-z0-9]+$''');
        def := replace(def, 'workspace_app !~ ''^[0-9]+$''', 'workspace_app !~ ''^[a-z0-9]+$''');
        EXECUTE def;
        n_funcs := n_funcs + 1;
    END LOOP;

    -- Nothing numeric-only may be left for app ids.
    IF EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'c'
               AND pg_get_constraintdef(c.oid) LIKE '%app_id ~ ''^[0-9]+$''%')
       OR EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
                 AND (p.prosrc LIKE '%-([0-9]+)-[0-9a-f]{12}%'
                   OR p.prosrc LIKE '%-[0-9]+-[0-9a-f]{12}%'
                   OR p.prosrc LIKE '%app_id ~ ''^[0-9]+$''%'
                   OR p.prosrc LIKE '%workspace_app !~ ''^[0-9]+$''%')) THEN
        RAISE EXCEPTION '058: numeric-only app id rules remain';
    END IF;

    RAISE NOTICE '058: widened % checks and % functions', n_checks, n_funcs;
END
$migration$;

COMMIT;
