-- Munim: open permissions for the hackathon prototype.
--
-- Run this in the Neon SQL Editor (Console -> munim -> SQL Editor), or hand it
-- to whoever is administering the project. It is kept as a file rather than
-- applied automatically because it widens who can write to the database, and
-- that should be a decision someone makes on purpose.
--
-- What it does: lets the Data API's anonymous role read and write everything in
-- the public schema, with no row-level security, so neither the app nor a
-- teammate editing rows by hand ever hits a permission error.
--
-- Why that is acceptable here: the data is entirely simulated, no real money or
-- personal information is in it, and the worst case from a leaked URL is a
-- spoiled demo rather than a breach.
--
-- Why it is not a pattern to ship: the Data API URL travels inside the APK, so
-- anyone who receives that file can unzip it, read the URL out, and write to
-- this database. In production this needs real JWT auth and RLS, which is what
-- `auth_provider = neon_auth` on the Data API is for.

GRANT USAGE ON SCHEMA public TO anonymous, authenticated;

GRANT ALL PRIVILEGES ON ALL TABLES    IN SCHEMA public TO anonymous, authenticated;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO anonymous, authenticated;
GRANT ALL PRIVILEGES ON ALL FUNCTIONS IN SCHEMA public TO anonymous, authenticated;

-- Tables added later inherit the same grants, so extending the schema never
-- silently breaks the app with a permission error.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES    TO anonymous, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO anonymous, authenticated;
