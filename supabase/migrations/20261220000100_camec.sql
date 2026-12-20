-- CAMEC (owner 2026-12-20): the state's medicines («Monopole» in the national
-- register), all of them shown in their own place, those no supplier has
-- too; a pharmacy keeps some as favourites and is told when one arrives.
alter table public.products add column if not exists camec boolean not null default false;
alter table public.products add column if not exists lab text; -- from the register

-- the pharmacy's favourites: told when a supplier brings one
create table if not exists public.watches (
  pharmacy_id uuid not null references public.profiles on delete cascade,
  product_id uuid not null references public.products on delete cascade,
  created_at timestamptz not null default now(),
  primary key (pharmacy_id, product_id)
);
alter table public.watches enable row level security;
create policy "all own" on public.watches for all to authenticated
  using (pharmacy_id = (select auth.uid())) with check (pharmacy_id = (select auth.uid()));
grant select, insert, delete on public.watches to authenticated;

-- an offer the supplier did not have before its last list: it arrived
alter table public.offers add column if not exists arrived boolean not null default false;

create or replace function public.catalog_data()
returns json language sql stable security invoker set search_path = '' as $$
  select json_build_object(
    'products', coalesce((select json_agg(json_build_array(p.id, p.name)) from public.products p), '[]'::json),
    'offers', coalesce((select json_agg(json_build_array(o.supplier_id, o.product_id, o.raw_name, o.price, o.is_new)) from public.offers o), '[]'::json),
    'camec', coalesce((select json_agg(json_build_array(p.id, p.lab)) from public.products p where p.camec), '[]'::json)
  );
$$;

create or replace function public.publish_price_list(p_supplier uuid, p_file text, p_lines jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_list uuid;
  l jsonb;
  v_product uuid;
  v_before uuid[];
  v_prev text[];
  v_prev_names text[];
begin
  if not (public.is_admin() or exists (select 1 from public.profiles
          where id = (select auth.uid()) and role = 'supplier' and approved and supplier_id = p_supplier)) then
    raise exception 'not allowed';
  end if;
  insert into public.price_lists (supplier_id, file_name, line_count, uploaded_by)
  values (p_supplier, coalesce(p_file, ''), jsonb_array_length(p_lines), (select auth.uid()))
  returning id into v_list;
  select coalesce(array_agg(product_id), '{}'), coalesce(array_agg(public.name_key(raw_name)), '{}')
    into v_before, v_prev_names from public.offers where supplier_id = p_supplier;
  -- the names of the supplier's list before this one
  select keys into v_prev from public.price_lists
    where supplier_id = p_supplier and id <> v_list and keys is not null order by uploaded_at desc limit 1;
  update public.price_lists set keys = (select coalesce(array_agg(distinct x ->> 'raw_key'), '{}') from jsonb_array_elements(p_lines) x)
    where id = v_list;
  delete from public.offers where supplier_id = p_supplier;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_product := nullif(l ->> 'product_id', '')::uuid;
    if v_product is null then
      -- a medicine of the very same name is that one, never a second copy
      select id into v_product from public.products
      where public.name_key(name) = public.name_key(l ->> 'new_name') order by created_at limit 1;
    end if;
    if v_product is null then
      insert into public.products (name) values (l ->> 'new_name') returning id into v_product;
    end if;
    if coalesce((l ->> 'remember')::boolean, true) then
      insert into public.name_links (supplier_id, raw_key, product_id)
      values (p_supplier, l ->> 'raw_key', v_product)
      on conflict (supplier_id, raw_key) do update set product_id = excluded.product_id;
    else
      delete from public.name_links where supplier_id = p_supplier and raw_key = l ->> 'raw_key';
    end if;
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price, is_new, arrived)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric,
            -- new: its name was not in the supplier's list before (owner 2026-12-19:
            -- «الأدوية التي في ملف PDF الجديد وليست في القديم»), whatever it is linked to
            case when v_prev is not null then not ((l ->> 'raw_key') = any (v_prev))
                 else cardinality(v_prev_names) > 0 and not (public.name_key(l ->> 'raw_name') = any (v_prev_names)) end,
            not (v_product = any (v_before)))
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;

-- who is told that a favourite arrived at this supplier, and which ones
create or replace function public.watch_hits(p_supplier uuid)
returns table (token text, names text[]) language sql security definer set search_path = '' as $$
  select t.token, array_agg(distinct p.name order by p.name)
  from public.watches w
  join public.offers f on f.product_id = w.product_id and f.supplier_id = p_supplier and f.arrived
  join public.products p on p.id = w.product_id
  join public.push_tokens t on t.user_id = w.pharmacy_id
  join public.profiles pr on pr.id = w.pharmacy_id and pr.approved
  group by t.token;
$$;
revoke execute on function public.watch_hits(uuid) from public, anon, authenticated;
