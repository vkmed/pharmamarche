-- PharmaMarché, phase 1: suppliers' price lists (PDF) make one catalogue,
-- pharmacies order from it, each supplier's part goes to it by WhatsApp.
-- Every table has RLS; the app reaches only what the grants below allow.

-- ============================================================ accounts
create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  role text not null default 'pharmacy' check (role in ('admin', 'supplier', 'pharmacy')),
  name text not null default '',          -- the pharmacy's (or person's) name
  phone text not null default '',
  city text not null default '',
  supplier_id uuid,                       -- role supplier: the supplier it speaks for (phase 2)
  approved boolean not null default false, -- the admin lets the account in
  created_at timestamptz not null default now()
);

-- a new account: a pharmacy waiting for the admin
create function public.on_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, name, phone, city)
  values (new.id,
          coalesce(new.raw_user_meta_data ->> 'name', ''),
          coalesce(new.raw_user_meta_data ->> 'phone', ''),
          coalesce(new.raw_user_meta_data ->> 'city', ''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.on_new_user();

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = (select auth.uid()) and role = 'admin' and approved)
$$;

create function public.is_approved() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = (select auth.uid()) and approved)
$$;

-- an account cannot make itself admin or approve itself
create function public.profiles_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- (the SQL editor has no auth.uid(): the owner made admin there once)
  if (select auth.uid()) is not null and not public.is_admin() and (new.role is distinct from old.role or new.approved is distinct from old.approved
                                or new.supplier_id is distinct from old.supplier_id) then
    raise exception 'only the admin changes role, approval or supplier';
  end if;
  return new;
end $$;
create trigger profiles_guard before update on public.profiles
  for each row execute function public.profiles_guard();

-- ============================================================ suppliers and their lists
create table public.suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  whatsapp text not null default '',
  city text not null default '',
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.profiles add foreign key (supplier_id) references public.suppliers on delete set null;

-- the medicine itself, one for all suppliers (paracetamol once)
create table public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

-- each list sent (PDF), kept for its date
create table public.price_lists (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references public.suppliers on delete cascade,
  file_name text not null default '',
  line_count int not null default 0,
  uploaded_by uuid references auth.users on delete set null,
  uploaded_at timestamptz not null default now()
);
create index on public.price_lists (supplier_id, uploaded_at desc);

-- what a supplier has now, at what price (its last list)
create table public.offers (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references public.suppliers on delete cascade,
  product_id uuid not null references public.products on delete cascade,
  price_list_id uuid not null references public.price_lists on delete cascade,
  raw_name text not null,                 -- as the supplier writes it
  price numeric(12, 2),
  unique (supplier_id, product_id)
);
create index on public.offers (product_id);

-- a supplier's name for a medicine → the medicine (remembered for its next lists)
create table public.name_links (
  supplier_id uuid not null references public.suppliers on delete cascade,
  raw_key text not null,
  product_id uuid not null references public.products on delete cascade,
  primary key (supplier_id, raw_key)
);

-- ============================================================ a pharmacy's choices
create table public.supplier_prefs (
  pharmacy_id uuid not null references public.profiles on delete cascade,
  supplier_id uuid not null references public.suppliers on delete cascade,
  rank int not null,
  primary key (pharmacy_id, supplier_id)
);

create table public.product_prefs (
  pharmacy_id uuid not null references public.profiles on delete cascade,
  product_id uuid not null references public.products on delete cascade,
  supplier_id uuid not null references public.suppliers on delete cascade,
  primary key (pharmacy_id, product_id)
);

-- ============================================================ orders
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null default auth.uid() references public.profiles on delete cascade,
  created_at timestamptz not null default now()
);
create index on public.orders (pharmacy_id, created_at desc);

create table public.order_lines (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders on delete cascade,
  supplier_id uuid references public.suppliers on delete set null,
  product_id uuid references public.products on delete set null,
  name text not null,
  qty numeric(10, 2) not null check (qty > 0),
  price numeric(12, 2),
  sent_at timestamptz                      -- its supplier's message opened in WhatsApp
);
create index on public.order_lines (order_id);

-- ============================================================ publishing a list
-- lines: [{"raw_key": "...", "raw_name": "...", "price": 12.5,
--          "product_id": "<uuid>" | null, "new_name": "..." (when null)}]
-- One call: the supplier's offers become exactly this list.
create function public.publish_price_list(p_supplier uuid, p_file text, p_lines jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_list uuid;
  l jsonb;
  v_product uuid;
begin
  if not (public.is_admin() or exists (select 1 from public.profiles
          where id = (select auth.uid()) and role = 'supplier' and approved and supplier_id = p_supplier)) then
    raise exception 'not allowed';
  end if;
  insert into public.price_lists (supplier_id, file_name, line_count, uploaded_by)
  values (p_supplier, coalesce(p_file, ''), jsonb_array_length(p_lines), (select auth.uid()))
  returning id into v_list;
  delete from public.offers where supplier_id = p_supplier;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_product := nullif(l ->> 'product_id', '')::uuid;
    if v_product is null then
      insert into public.products (name) values (l ->> 'new_name') returning id into v_product;
    end if;
    insert into public.name_links (supplier_id, raw_key, product_id)
    values (p_supplier, l ->> 'raw_key', v_product)
    on conflict (supplier_id, raw_key) do update set product_id = excluded.product_id;
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric)
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;

-- ============================================================ access
alter table public.profiles enable row level security;
alter table public.suppliers enable row level security;
alter table public.products enable row level security;
alter table public.price_lists enable row level security;
alter table public.offers enable row level security;
alter table public.name_links enable row level security;
alter table public.supplier_prefs enable row level security;
alter table public.product_prefs enable row level security;
alter table public.orders enable row level security;
alter table public.order_lines enable row level security;

create policy "select own or admin" on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));
create policy "update own or admin" on public.profiles for update to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));

-- the catalogue: every approved account reads it, the admin writes it
create policy "select approved read" on public.suppliers for select to authenticated using ((select public.is_approved()));
create policy "all admin write" on public.suppliers for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "select approved read" on public.products for select to authenticated using ((select public.is_approved()));
create policy "all admin write" on public.products for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "select approved read" on public.price_lists for select to authenticated using ((select public.is_approved()));
create policy "select approved read" on public.offers for select to authenticated using ((select public.is_approved()));
create policy "select admin read" on public.name_links for select to authenticated using ((select public.is_admin()));
create policy "all admin write" on public.name_links for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- a pharmacy's own choices and orders
create policy "all own" on public.supplier_prefs for all to authenticated
  using (pharmacy_id = (select auth.uid())) with check (pharmacy_id = (select auth.uid()));
create policy "all own" on public.product_prefs for all to authenticated
  using (pharmacy_id = (select auth.uid())) with check (pharmacy_id = (select auth.uid()));
create policy "select own or admin" on public.orders for select to authenticated
  using (pharmacy_id = (select auth.uid()) or (select public.is_admin()));
create policy "insert own" on public.orders for insert to authenticated
  with check (pharmacy_id = (select auth.uid()) and (select public.is_approved()));
create policy "delete own" on public.orders for delete to authenticated using (pharmacy_id = (select auth.uid()));
create policy "select own or admin" on public.order_lines for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id
                 and (o.pharmacy_id = (select auth.uid()) or (select public.is_admin()))));
create policy "insert own" on public.order_lines for insert to authenticated
  with check (exists (select 1 from public.orders o where o.id = order_id and o.pharmacy_id = (select auth.uid())));
create policy "update own" on public.order_lines for update to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id and o.pharmacy_id = (select auth.uid())));

-- the new project does not expose tables by itself: only these
grant usage on schema public to authenticated;
grant select, update on public.profiles to authenticated;
grant select, insert, update, delete on public.suppliers, public.products, public.name_links,
  public.supplier_prefs, public.product_prefs to authenticated;
grant select on public.price_lists, public.offers to authenticated;
grant select, insert, delete on public.orders to authenticated;
grant select, insert, update on public.order_lines to authenticated;
revoke execute on function public.publish_price_list(uuid, text, jsonb) from public, anon;
grant execute on function public.publish_price_list(uuid, text, jsonb) to authenticated;
revoke execute on function public.is_admin(), public.is_approved() from public, anon;
grant execute on function public.is_admin(), public.is_approved() to authenticated;
revoke execute on function public.on_new_user(), public.profiles_guard() from public, anon, authenticated;

-- the admin (the owner) is made by hand once, after signing up:
--   update public.profiles set role = 'admin', approved = true where phone = '<the owner''s number>';
