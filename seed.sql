insert into public.profiles (user_id, full_name, role)
values
  ('00000000-0000-0000-0000-000000000001','Cliente Demo','user')
, ('00000000-0000-0000-0000-000000000002','Funcionário Demo','staff')
on conflict (user_id) do nothing;

insert into public.customers (user_id, name, email)
values ('00000000-0000-0000-0000-000000000001','Cliente Demo','cliente@example.com')
on conflict (user_id) do nothing;

insert into public.products (name, sku, price_cents, active) values
('Camisa Azul', 'SKU-001', 4500, true),
('Tênis Preto', 'SKU-002', 12990, true),
('Meia Algodão', 'SKU-003', 1590, true)
on conflict do nothing;
