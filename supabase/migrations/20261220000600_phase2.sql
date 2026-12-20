-- Phase 2 (owner 2026-12-20, «مرحلة تجريبية»): the shortages list (2), the
-- suppliers' own accounts (7), the status of an order at its supplier (8),
-- the admin's figures (9).

-- the supplier an account speaks for (role supplier, approved)
create or replace function public.my_supplier() returns uuid
language sql stable security definer set search_path = '' as $$
  select supplier_id from public.profiles where id = (select auth.uid()) and role = 'supplier' and approved
$$;
revoke execute on function public.my_supplier() from public, anon;
grant execute on function public.my_supplier() to authenticated;

-- ============================================================ 2. shortages
create table if not exists public.shortages (
  pharmacy_id uuid not null default auth.uid() references public.profiles on delete cascade,
  product_id uuid not null references public.products on delete cascade,
  qty numeric(10, 2) not null default 1 check (qty > 0),
  created_at timestamptz not null default now(),
  primary key (pharmacy_id, product_id)
);
alter table public.shortages enable row level security;
create policy "all own" on public.shortages for all to authenticated
  using (pharmacy_id = (select auth.uid())) with check (pharmacy_id = (select auth.uid()));
grant select, insert, update, delete on public.shortages to authenticated;

-- ============================================================ 7. suppliers' accounts
-- a supplier reads its own names (to publish its list itself)
create policy "select own supplier" on public.name_links for select to authenticated
  using (supplier_id = (select public.my_supplier()));

-- its incoming orders: the parts the pharmacies sent it
create or replace function public.supplier_inbox(p_days int default 30)
returns json language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(x order by x.at desc), '[]'::json) from (
    select o.id, o.created_at at, p.name pharmacy, p.phone, p.city,
           max(l.sent_at) sent_at, max(l.status) status, max(l.status_at) status_at,
           json_agg(json_build_object('name', l.name, 'qty', l.qty, 'price', l.price) order by l.name) lines
    from public.orders o
    join public.order_lines l on l.order_id = o.id
    join public.profiles p on p.id = o.pharmacy_id
    where l.supplier_id = public.my_supplier() and l.sent_at is not null
      and o.created_at > now() - make_interval(days => p_days)
    group by o.id, o.created_at, p.name, p.phone, p.city
  ) x
$$;
revoke execute on function public.supplier_inbox(int) from public, anon;
grant execute on function public.supplier_inbox(int) to authenticated;

-- ============================================================ 8. status at the supplier
alter table public.order_lines add column if not exists status text check (status in ('received', 'ready', 'delivered'));
alter table public.order_lines add column if not exists status_at timestamptz;

create or replace function public.set_order_status(p_order uuid, p_status text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_sup uuid := public.my_supplier();
begin
  if v_sup is null then raise exception 'not allowed'; end if;
  if p_status not in ('received', 'ready', 'delivered') then raise exception 'bad status'; end if;
  update public.order_lines set status = p_status, status_at = now()
  where order_id = p_order and supplier_id = v_sup;
end $$;
revoke execute on function public.set_order_status(uuid, text) from public, anon;
grant execute on function public.set_order_status(uuid, text) to authenticated;

-- who is told of it: the pharmacy's phones
create or replace function public.order_push_plan(p_order uuid)
returns json language plpgsql security definer set search_path = '' as $$
declare v_sup uuid := public.my_supplier();
begin
  if v_sup is null or not exists (select 1 from public.order_lines where order_id = p_order and supplier_id = v_sup) then
    raise exception 'not allowed';
  end if;
  return json_build_object(
    'supplier', (select name from public.suppliers where id = v_sup),
    'status', (select max(status) from public.order_lines where order_id = p_order and supplier_id = v_sup),
    'tokens', (select coalesce(json_agg(t.token), '[]'::json) from public.push_tokens t
               join public.orders o on o.pharmacy_id = t.user_id where o.id = p_order and t.token not like 'error:%'));
end $$;
revoke execute on function public.order_push_plan(uuid) from public, anon;
grant execute on function public.order_push_plan(uuid) to authenticated;

-- a supplier tells the pharmacies of its own new list too
create or replace function public.notify_plan(p_supplier uuid)
returns json language plpgsql security definer set search_path = '' as $$
begin
  if not (public.is_admin() or public.my_supplier() = p_supplier) then raise exception 'not allowed'; end if;
  return json_build_object(
    'supplier', (select name from public.suppliers where id = p_supplier),
    'fresh', (select count(*) from public.offers where supplier_id = p_supplier and is_new),
    'camec', (select count(*) from public.offers o join public.products p on p.id = o.product_id
              where o.supplier_id = p_supplier and o.arrived and p.camec),
    'targets', (select coalesce(json_agg(t), '[]'::json) from public.push_targets(p_supplier) t),
    'hits', (select coalesce(json_agg(h), '[]'::json) from public.watch_hits(p_supplier) h));
end $$;

create or replace function public.drop_push_token(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (public.is_admin() or public.my_supplier() is not null) then raise exception 'not allowed'; end if;
  delete from public.push_tokens where token = p_token;
end $$;

-- ============================================================ 9. the admin's figures
-- what was searched and not found (a medicine the suppliers do not have)
create table if not exists public.search_misses (
  id bigserial primary key,
  pharmacy_id uuid default auth.uid() references public.profiles on delete set null,
  q text not null,
  at timestamptz not null default now()
);
alter table public.search_misses enable row level security;
create policy "insert own" on public.search_misses for insert to authenticated
  with check (pharmacy_id = (select auth.uid()) and (select public.is_approved()));
create policy "select admin" on public.search_misses for select to authenticated using ((select public.is_admin()));
grant select, insert on public.search_misses to authenticated;
grant usage on sequence public.search_misses_id_seq to authenticated;

create or replace function public.admin_stats(p_days int default 30)
returns json language plpgsql stable security definer set search_path = '' as $$
declare since timestamptz := now() - make_interval(days => p_days);
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  return json_build_object(
    'orders', (select count(*) from public.orders where created_at > since),
    'value', (select coalesce(sum(l.qty * l.price), 0) from public.order_lines l join public.orders o on o.id = l.order_id where o.created_at > since),
    'pharmacies', (select count(distinct pharmacy_id) from public.orders where created_at > since),
    'accounts', (select count(*) from public.profiles where approved and role = 'pharmacy'),
    'products', (select coalesce(json_agg(x), '[]'::json) from (
        select l.name, count(distinct l.order_id) orders, sum(l.qty) qty
        from public.order_lines l join public.orders o on o.id = l.order_id where o.created_at > since
        group by l.name order by 2 desc, 3 desc limit 15) x),
    'buyers', (select coalesce(json_agg(x), '[]'::json) from (
        select p.name, count(distinct o.id) orders, coalesce(sum(l.qty * l.price), 0) value
        from public.orders o join public.profiles p on p.id = o.pharmacy_id join public.order_lines l on l.order_id = o.id
        where o.created_at > since group by p.name order by 3 desc limit 10) x),
    'suppliers', (select coalesce(json_agg(x), '[]'::json) from (
        select s.name, count(distinct l.order_id) orders, coalesce(sum(l.qty * l.price), 0) value
        from public.order_lines l join public.orders o on o.id = l.order_id join public.suppliers s on s.id = l.supplier_id
        where o.created_at > since group by s.name order by 3 desc limit 10) x),
    'misses', (select coalesce(json_agg(x), '[]'::json) from (
        select lower(btrim(q)) q, count(*) n, count(distinct pharmacy_id) who
        from public.search_misses where at > since group by 1 order by 2 desc limit 25) x)
  );
end $$;
revoke execute on function public.admin_stats(int) from public, anon;
grant execute on function public.admin_stats(int) to authenticated;

-- merging two products keeps the shortages too
create or replace function public.merge_product(p_keep uuid, p_dup uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_keep = p_dup then return; end if;
  update public.products k set camec = k.camec or d.camec, lab = coalesce(k.lab, d.lab)
    from public.products d where k.id = p_keep and d.id = p_dup;
  update public.offers k set price = least(k.price, o.price), arrived = k.arrived or o.arrived, is_new = k.is_new or o.is_new
    from public.offers o where o.product_id = p_dup and k.product_id = p_keep and k.supplier_id = o.supplier_id;
  delete from public.offers o where o.product_id = p_dup
    and exists (select 1 from public.offers k where k.product_id = p_keep and k.supplier_id = o.supplier_id);
  update public.offers set product_id = p_keep where product_id = p_dup;
  update public.name_links set product_id = p_keep where product_id = p_dup;
  delete from public.product_prefs p where p.product_id = p_dup
    and exists (select 1 from public.product_prefs q where q.product_id = p_keep and q.pharmacy_id = p.pharmacy_id);
  update public.product_prefs set product_id = p_keep where product_id = p_dup;
  delete from public.watches w where w.product_id = p_dup
    and exists (select 1 from public.watches v where v.product_id = p_keep and v.pharmacy_id = w.pharmacy_id);
  update public.watches set product_id = p_keep where product_id = p_dup;
  delete from public.shortages w where w.product_id = p_dup
    and exists (select 1 from public.shortages v where v.product_id = p_keep and v.pharmacy_id = w.pharmacy_id);
  update public.shortages set product_id = p_keep where product_id = p_dup;
  update public.order_lines set product_id = p_keep where product_id = p_dup;
  delete from public.products where id = p_dup;
end $$;
revoke execute on function public.merge_product(uuid, uuid) from public, anon, authenticated;
