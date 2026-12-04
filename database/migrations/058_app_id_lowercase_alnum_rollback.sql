-- Rollback of 058: back to digit-only app ids. Fails (and changes nothing) if a row with a
-- letter app id exists, since the re-added CHECKs are validated.

BEGIN;

DO $rollback$
DECLARE
    r record;
    def text;
BEGIN
    FOR r IN
        SELECT c.conrelid::regclass AS rel, c.conname, pg_get_constraintdef(c.oid) AS def
        FROM pg_constraint c
        WHERE c.contype = 'c'
          AND pg_get_constraintdef(c.oid) LIKE '%app_id ~ ''^[a-z0-9]+$''%'
    LOOP
        def := replace(r.def, '''^[a-z0-9]+$''', '''^[0-9]+$''');
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', r.rel, r.conname);
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I %s', r.rel, r.conname, def);
    END LOOP;

    FOR r IN
        SELECT p.oid
        FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
          AND (p.prosrc LIKE '%-([a-z0-9]+)-[0-9a-f]{12}%'
            OR p.prosrc LIKE '%-[a-z0-9]+-[0-9a-f]{12}%'
            OR p.prosrc LIKE '%app_id ~ ''^[a-z0-9]+$''%'
            OR p.prosrc LIKE '%workspace_app !~ ''^[a-z0-9]+$''%')
    LOOP
        def := pg_get_functiondef(r.oid);
        def := replace(def, '-([a-z0-9]+)-[0-9a-f]{12}', '-([0-9]+)-[0-9a-f]{12}');
        def := replace(def, '-[a-z0-9]+-[0-9a-f]{12}', '-[0-9]+-[0-9a-f]{12}');
        def := replace(def, 'app_id ~ ''^[a-z0-9]+$''', 'app_id ~ ''^[0-9]+$''');
        def := replace(def, 'workspace_app !~ ''^[a-z0-9]+$''', 'workspace_app !~ ''^[0-9]+$''');
        EXECUTE def;
    END LOOP;
END
$rollback$;

COMMIT;
