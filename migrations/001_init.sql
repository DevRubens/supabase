create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique not null,
  full_name text,
  role text not null default 'user',
  created_at timestamptz not null default now()
);

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique not null,
  name text not null,
  email text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  sku text unique not null,
  price_cents integer not null check (price_cents >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

do $$
begin
  if not exists (select 1 from pg_type where typname = 'order_status') then
    create type order_status as enum ('draft','pending','paid','canceled');
  end if;
end$$;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  total_cents integer not null default 0 check (total_cents >= 0),
  status order_status not null default 'draft',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid not null references public.products(id),
  quantity integer not null check (quantity > 0),
  unit_price_cents integer not null check (unit_price_cents >= 0),
  created_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_orders_set_updated_at on public.orders;
create trigger trg_orders_set_updated_at
before update on public.orders
for each row execute function public.set_updated_at();

create or replace function public.recalc_order_total(p_order_id uuid)
returns void language sql as $$
  update public.orders o
  set total_cents = coalesce((
    select sum(oi.quantity * oi.unit_price_cents)::int
    from public.order_items oi
    where oi.order_id = o.id
  ), 0)
  where o.id = p_order_id;
$$;

create or replace function public.trg_order_items_after_write()
returns trigger language plpgsql as $$
begin
  perform public.recalc_order_total(coalesce(new.order_id, old.order_id));
  return null;
end $$;

drop trigger if exists trg_order_items_aiud on public.order_items;
create trigger trg_order_items_aiud
after insert or update or delete on public.order_items
for each row execute function public.trg_order_items_after_write();

create or replace function public.trg_orders_after_update()
returns trigger language plpgsql as $$
begin
  if new.status <> old.status and new.status = 'paid' then
    null;
  end if;
  return null;
end $$;

drop trigger if exists trg_orders_au on public.orders;
create trigger trg_orders_au
after update on public.orders
for each row execute function public.trg_orders_after_update();

create or replace view public.v_order_details as
select
  o.id as order_id,
  o.customer_id,
  c.name as customer_name,
  c.email as customer_email,
  o.status,
  o.total_cents,
  o.created_at,
  oi.id as item_id,
  p.name as product_name,
  p.sku as product_sku,
  oi.quantity,
  oi.unit_price_cents,
  (oi.quantity * oi.unit_price_cents) as line_total_cents
from public.orders o
join public.customers c on c.id = o.customer_id
left join public.order_items oi on oi.order_id = o.id
left join public.products p on p.id = oi.product_id;

alter view public.v_order_details set (security_barrier = true);

alter table public.profiles enable row level security;
alter table public.customers enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

create or replace function public.is_staff()
returns boolean language sql stable as $$
  select coalesce( (auth.jwt() ->> 'role') in ('staff','admin'), false );
$$;

drop policy if exists "profiles staff full" on public.profiles;
create policy "profiles staff full"
on public.profiles for all
to authenticated
using (public.is_staff())
with check (public.is_staff());

drop policy if exists "profiles owner read" on public.profiles;
create policy "profiles owner read"
on public.profiles for select
to authenticated
using (user_id = auth.uid());

drop policy if exists "customers staff full" on public.customers;
create policy "customers staff full"
on public.customers for all
to authenticated
using (public.is_staff())
with check (public.is_staff());

drop policy if exists "customers owner readwrite" on public.customers;
create policy "customers owner readwrite"
on public.customers for select
to authenticated
using (user_id = auth.uid());

drop policy if exists "customers owner insert" on public.customers;
create policy "customers owner insert"
on public.customers for insert
to authenticated
with check (user_id = auth.uid());

drop policy if exists "customers owner update" on public.customers;
create policy "customers owner update"
on public.customers for update
to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

drop policy if exists "products read to all auth" on public.products;
create policy "products read to all auth"
on public.products for select
to authenticated
using (true);

drop policy if exists "products staff write" on public.products;
create policy "products staff write"
on public.products for insert
to authenticated
with check (public.is_staff());

drop policy if exists "products staff modify" on public.products;
create policy "products staff modify"
on public.products for update
to authenticated
using (public.is_staff())
with check (public.is_staff());

drop policy if exists "products staff delete" on public.products;
create policy "products staff delete"
on public.products for delete
to authenticated
using (public.is_staff());

drop policy if exists "orders staff full" on public.orders;
create policy "orders staff full"
on public.orders for all
to authenticated
using (public.is_staff())
with check (public.is_staff());

drop policy if exists "orders owner read" on public.orders;
create policy "orders owner read"
on public.orders for select
to authenticated
using (
  exists (select 1 from public.customers c
          where c.id = orders.customer_id and c.user_id = auth.uid())
);

drop policy if exists "orders owner insert" on public.orders;
create policy "orders owner insert"
on public.orders for insert
to authenticated
with check (
  exists (select 1 from public.customers c
          where c.id = orders.customer_id and c.user_id = auth.uid())
);

drop policy if exists "orders owner update" on public.orders;
create policy "orders owner update"
on public.orders for update
to authenticated
using (
  exists (select 1 from public.customers c
          where c.id = orders.customer_id and c.user_id = auth.uid())
)
with check (
  exists (select 1 from public.customers c
          where c.id = orders.customer_id and c.user_id = auth.uid())
);

drop policy if exists "order_items staff full" on public.order_items;
create policy "order_items staff full"
on public.order_items for all
to authenticated
using (public.is_staff())
with check (public.is_staff());

drop policy if exists "order_items owner read" on public.order_items;
create policy "order_items owner read"
on public.order_items for select
to authenticated
using (
  exists (
    select 1
    from public.orders o
    join public.customers c on c.id = o.customer_id
    where o.id = order_items.order_id and c.user_id = auth.uid()
  )
);

drop policy if exists "order_items owner write" on public.order_items;
create policy "order_items owner write"
on public.order_items for insert
to authenticated
with check (
  exists (
    select 1
    from public.orders o
    join public.customers c on c.id = o.customer_id
    where o.id = order_items.order_id and c.user_id = auth.uid()
  )
);

drop policy if exists "order_items owner update" on public.order_items;
create policy "order_items owner update"
on public.order_items for update
to authenticated
using (
  exists (
    select 1
    from public.orders o
    join public.customers c on c.id = o.customer_id
    where o.id = order_items.order_id and c.user_id = auth.uid()
  )
)
with check (
  exists (
    select 1
    from public.orders o
    join public.customers c on c.id = o.customer_id
    where o.id = order_items.order_id and c.user_id = auth.uid()
  )
);

drop policy if exists "order_items owner delete" on public.order_items;
create policy "order_items owner delete"
on public.order_items for delete
to authenticated
using (
  exists (
    select 1
    from public.orders o
    join public.customers c on c.id = o.customer_id
    where o.id = order_items.order_id and c.user_id = auth.uid()
  )
);

create index if not exists idx_orders_customer on public.orders(customer_id);
create index if not exists idx_order_items_order on public.order_items(order_id);
create index if not exists idx_products_active on public.products(active);
