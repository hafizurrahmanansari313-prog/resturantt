-- Initial Pande Restaurant record.
-- Run after schema.sql. Safe to re-run.
insert into public.restaurants (name, slug, address, currency, timezone)
values (
  'Pande Restaurant',
  'pande-restaurant',
  'Bagadi Road, Lumbini Province 32800, Nepal',
  'NPR',
  'Asia/Kathmandu'
)
on conflict (slug) do update
set name = excluded.name,
    address = excluded.address,
    currency = excluded.currency,
    timezone = excluded.timezone;

insert into public.restaurant_settings (restaurant_id, tax_percent, service_charge_percent)
select id, 0, 0
from public.restaurants
where slug = 'pande-restaurant'
on conflict (restaurant_id) do nothing;

insert into public.menu_categories (restaurant_id, name, sort_order)
select r.id, v.name, v.sort_order
from public.restaurants r
cross join (values
  ('Breakfast', 1),
  ('Lunch', 2),
  ('Dinner', 3),
  ('Snacks', 4),
  ('Main Course', 5),
  ('Fast Food', 6),
  ('Beverages', 7),
  ('Desserts', 8)
) as v(name, sort_order)
where r.slug = 'pande-restaurant'
on conflict (restaurant_id, name) do nothing;
