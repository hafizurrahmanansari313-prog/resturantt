-- Pande Restaurant – Stage 1 database schema
-- Run this file in Supabase SQL Editor on a NEW project.
-- Safe to re-run for most objects; review before applying to an existing production DB.

create extension if not exists pgcrypto;

create type public.app_role as enum (
  'super_admin', 'owner', 'manager', 'waiter', 'kitchen', 'cashier'
);

create type public.order_status as enum (
  'received', 'confirmed', 'preparing', 'ready', 'served', 'cancelled'
);

create type public.payment_method as enum (
  'khalti', 'esewa', 'cash_table', 'cash_counter'
);

create type public.payment_status as enum (
  'pending', 'initiated', 'paid', 'failed', 'refunded'
);

create type public.waiter_request_status as enum (
  'open', 'acknowledged', 'completed', 'cancelled'
);

create table if not exists public.restaurants (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  address text,
  phone text,
  currency char(3) not null default 'NPR',
  timezone text not null default 'Asia/Kathmandu',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  email text,
  phone text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  restaurant_id uuid references public.restaurants(id) on delete cascade,
  role public.app_role not null,
  created_at timestamptz not null default now(),
  unique (user_id, restaurant_id, role)
);

create table if not exists public.restaurant_tables (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  table_number text not null,
  display_name text,
  qr_token_hash text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (restaurant_id, table_number)
);

create table if not exists public.menu_categories (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  name text not null,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (restaurant_id, name)
);

create table if not exists public.menu_items (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  category_id uuid references public.menu_categories(id) on delete set null,
  name text not null,
  description text,
  image_path text,
  price_paisa bigint not null check (price_paisa >= 0),
  is_vegetarian boolean,
  preparation_minutes integer check (preparation_minutes is null or preparation_minutes >= 0),
  is_available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete restrict,
  table_id uuid references public.restaurant_tables(id) on delete set null,
  order_number bigint generated always as identity,
  status public.order_status not null default 'received',
  customer_note text,
  subtotal_paisa bigint not null check (subtotal_paisa >= 0),
  tax_paisa bigint not null default 0 check (tax_paisa >= 0),
  service_charge_paisa bigint not null default 0 check (service_charge_paisa >= 0),
  total_paisa bigint not null check (total_paisa >= 0),
  estimated_minutes integer check (estimated_minutes is null or estimated_minutes >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  menu_item_id uuid references public.menu_items(id) on delete set null,
  item_name_snapshot text not null,
  unit_price_paisa bigint not null check (unit_price_paisa >= 0),
  quantity integer not null check (quantity > 0),
  special_instructions text,
  line_total_paisa bigint not null check (line_total_paisa >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete restrict,
  method public.payment_method not null,
  status public.payment_status not null default 'pending',
  amount_paisa bigint not null check (amount_paisa >= 0),
  provider_reference text,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.waiter_requests (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  table_id uuid not null references public.restaurant_tables(id) on delete cascade,
  request_type text not null check (request_type in ('call_waiter', 'water', 'bill', 'other')),
  note text,
  status public.waiter_request_status not null default 'open',
  handled_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create table if not exists public.inventory_items (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  name text not null,
  unit text not null,
  quantity numeric(12,3) not null default 0 check (quantity >= 0),
  minimum_quantity numeric(12,3) not null default 0 check (minimum_quantity >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (restaurant_id, name)
);

create table if not exists public.stock_transactions (
  id uuid primary key default gen_random_uuid(),
  inventory_item_id uuid not null references public.inventory_items(id) on delete cascade,
  change_quantity numeric(12,3) not null,
  reason text not null,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  food_rating smallint check (food_rating between 1 and 5),
  service_rating smallint check (service_rating between 1 and 5),
  comment text,
  created_at timestamptz not null default now()
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  recipient_user_id uuid references public.profiles(id) on delete cascade,
  channel text not null check (channel in ('in_app', 'whatsapp')),
  event_type text not null,
  payload jsonb not null default '{}'::jsonb,
  sent_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.restaurant_settings (
  restaurant_id uuid primary key references public.restaurants(id) on delete cascade,
  wifi_name text,
  wifi_password text,
  google_review_url text,
  tax_percent numeric(5,2) not null default 0 check (tax_percent >= 0),
  service_charge_percent numeric(5,2) not null default 0 check (service_charge_percent >= 0),
  opening_hours jsonb not null default '{}'::jsonb,
  whatsapp_number text,
  daily_report_time time,
  updated_at timestamptz not null default now()
);

create index if not exists idx_roles_user on public.user_roles(user_id);
create index if not exists idx_tables_restaurant on public.restaurant_tables(restaurant_id);
create index if not exists idx_menu_restaurant_category on public.menu_items(restaurant_id, category_id);
create index if not exists idx_orders_restaurant_created on public.orders(restaurant_id, created_at desc);
create index if not exists idx_orders_status on public.orders(status);
create index if not exists idx_order_items_order on public.order_items(order_id);
create index if not exists idx_payments_order on public.payments(order_id);
create index if not exists idx_waiter_requests_restaurant_status on public.waiter_requests(restaurant_id, status);
create index if not exists idx_inventory_restaurant on public.inventory_items(restaurant_id);

-- Helper: checks whether the signed-in user has a role for a restaurant.
create or replace function public.has_restaurant_role(
  target_restaurant uuid,
  allowed_roles public.app_role[]
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = auth.uid()
      and ur.restaurant_id = target_restaurant
      and ur.role = any(allowed_roles)
      and p.is_active = true
  );
$$;

revoke all on function public.has_restaurant_role(uuid, public.app_role[]) from public;
grant execute on function public.has_restaurant_role(uuid, public.app_role[]) to authenticated;

-- Profiles are private to the signed-in user and authorized restaurant managers.
alter table public.restaurants enable row level security;
alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.restaurant_tables enable row level security;
alter table public.menu_categories enable row level security;
alter table public.menu_items enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payments enable row level security;
alter table public.waiter_requests enable row level security;
alter table public.inventory_items enable row level security;
alter table public.stock_transactions enable row level security;
alter table public.reviews enable row level security;
alter table public.notifications enable row level security;
alter table public.restaurant_settings enable row level security;

-- Public read access only for active restaurant/menu catalogue.
create policy "Public can view active restaurants"
on public.restaurants for select
to anon, authenticated
using (is_active = true);

create policy "Public can view active categories"
on public.menu_categories for select
to anon, authenticated
using (
  is_active = true and exists (
    select 1 from public.restaurants r
    where r.id = restaurant_id and r.is_active = true
  )
);

create policy "Public can view available menu items"
on public.menu_items for select
to anon, authenticated
using (
  is_available = true and exists (
    select 1 from public.restaurants r
    where r.id = restaurant_id and r.is_active = true
  )
);

-- Profiles: own profile or owner/manager/super-admin within same restaurant.
create policy "Users can view own profile"
on public.profiles for select to authenticated
using (id = auth.uid());

-- Profile edits and staff-directory access will be added through
-- validated server-side endpoints in a later stage. No broad profile
-- update policy is granted here, preventing users from changing is_active.

create policy "Users can view their own role assignments"
on public.user_roles for select to authenticated
using (user_id = auth.uid());

-- Staff table reads. QR token hash is never exposed through anon policies.
create policy "Authorized staff can view tables"
on public.restaurant_tables for select to authenticated
using (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter','kitchen','cashier'
]::public.app_role[]));

create policy "Managers can manage tables"
on public.restaurant_tables for all to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

-- Categories and menu: staff reads; managers write.
create policy "Staff can view categories"
on public.menu_categories for select to authenticated
using (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter','kitchen','cashier'
]::public.app_role[]));

create policy "Managers can manage categories"
on public.menu_categories for all to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

create policy "Staff can view all menu items"
on public.menu_items for select to authenticated
using (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter','kitchen','cashier'
]::public.app_role[]));

create policy "Managers can manage menu items"
on public.menu_items for all to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

-- Orders: only authenticated staff can access in Stage 1.
create policy "Staff can view restaurant orders"
on public.orders for select to authenticated
using (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter','kitchen','cashier'
]::public.app_role[]));

-- Order mutations are deliberately server-mediated. Stage 3 will expose
-- validated endpoints for order status changes and prevent browser-side
-- edits to totals, table assignments or restaurant ownership.

create policy "Staff can view order items"
on public.order_items for select to authenticated
using (exists (
  select 1 from public.orders o
  where o.id = order_id and public.has_restaurant_role(o.restaurant_id, array[
    'super_admin','owner','manager','waiter','kitchen','cashier'
  ]::public.app_role[])
));

create policy "Staff can view payments"
on public.payments for select to authenticated
using (exists (
  select 1 from public.orders o
  where o.id = order_id and public.has_restaurant_role(o.restaurant_id, array[
    'super_admin','owner','manager','cashier'
  ]::public.app_role[])
));

-- Payment status and amounts must only be changed by verified server-side
-- payment callbacks or authorized server actions, never by browser updates.

create policy "Staff can manage waiter requests"
on public.waiter_requests for all to authenticated
using (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter'
]::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array[
  'super_admin','owner','manager','waiter'
]::public.app_role[]));

create policy "Managers can manage inventory"
on public.inventory_items for all to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

create policy "Managers can view stock transactions"
on public.stock_transactions for select to authenticated
using (exists (
  select 1 from public.inventory_items i
  where i.id = inventory_item_id and public.has_restaurant_role(i.restaurant_id, array[
    'super_admin','owner','manager'
  ]::public.app_role[])
));

create policy "Managers can add stock transactions"
on public.stock_transactions for insert to authenticated
with check (exists (
  select 1 from public.inventory_items i
  where i.id = inventory_item_id and public.has_restaurant_role(i.restaurant_id, array[
    'super_admin','owner','manager'
  ]::public.app_role[])
));

create policy "Customers can view reviews"
on public.reviews for select to anon, authenticated
using (true);

create policy "Managers can view notifications"
on public.notifications for select to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

create policy "Managers can manage restaurant settings"
on public.restaurant_settings for all to authenticated
using (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]))
with check (public.has_restaurant_role(restaurant_id, array['super_admin','owner','manager']::public.app_role[]));

-- Storage bucket for menu images. Keep private; serve images through signed URLs in later stages.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('menu-images', 'menu-images', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy "Restaurant managers can upload menu images"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'menu-images'
  and exists (
    select 1 from public.user_roles ur
    where ur.user_id = auth.uid()
      and ur.role in ('super_admin','owner','manager')
  )
);

create policy "Authenticated staff can read menu images"
on storage.objects for select to authenticated
using (
  bucket_id = 'menu-images'
  and exists (
    select 1 from public.user_roles ur
    where ur.user_id = auth.uid()
  )
);
