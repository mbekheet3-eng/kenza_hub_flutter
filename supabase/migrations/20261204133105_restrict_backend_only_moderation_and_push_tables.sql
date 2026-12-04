REVOKE ALL ON TABLE public.product_moderation, public.push_notification_deliveries FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.product_moderation, public.push_notification_deliveries TO service_role;
