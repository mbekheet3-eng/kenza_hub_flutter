REVOKE ALL PRIVILEGES ON TABLE storage.objects FROM anon;
REVOKE ALL PRIVILEGES ON TABLE storage.buckets FROM anon;
GRANT SELECT ON TABLE storage.objects TO anon;
GRANT SELECT ON TABLE storage.buckets TO anon;
