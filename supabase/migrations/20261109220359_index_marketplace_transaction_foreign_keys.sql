
create index product_orders_product_id_idx on public.product_orders(product_id);
create index product_offers_product_id_idx on public.product_offers(product_id);
create index messages_sender_id_idx on public.messages(sender_id);
