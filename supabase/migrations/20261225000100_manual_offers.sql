-- Medicines a supplier announces outside its PDF list (owner 2026-12-25: «يكتبه
-- في المجموعة وحده»): written by hand, by the admin or by the supplier's own
-- account; they stay when the next list comes, unless that list has them.
alter table public.offers add column if not exists manual boolean not null default false;
alter table public.offers add column if not exists added_at timestamptz not null default now();
alter table public.offers alter column price_list_id drop not null;

create or replace function public.catalog_data()
returns json language sql stable security invoker set search_path = '' as $$
  select json_build_object(
    'products', coalesce((select json_agg(json_build_array(p.id, p.name)) from public.products p), '[]'::json),
    'offers', coalesce((select json_agg(json_build_array(o.supplier_id, o.product_id, o.raw_name, o.price, o.is_new, o.manual)) from public.offers o), '[]'::json),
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
  -- what was added by hand stays, unless this list has it too (below)
  delete from public.offers where supplier_id = p_supplier and not manual;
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
      set raw_name = excluded.raw_name,
          -- one added by hand that the list now has: the list's line, its price
          price = case when public.offers.manual then excluded.price else least(public.offers.price, excluded.price) end,
          manual = false, price_list_id = v_list;
  end loop;
  return v_list;
end $$;

-- the admin or the supplier's account
create or replace function public.can_edit_supplier(p_supplier uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.is_admin() or exists (select 1 from public.profiles
    where id = (select auth.uid()) and role = 'supplier' and approved and supplier_id = p_supplier);
$$;

-- one medicine by hand: an existing one (p_product) or a new name
create or replace function public.add_manual_offer(p_supplier uuid, p_product uuid, p_name text, p_price numeric)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_product uuid := p_product;
begin
  if not public.can_edit_supplier(p_supplier) then raise exception 'not allowed'; end if;
  if coalesce(trim(p_name), '') = '' and v_product is null then raise exception 'no name'; end if;
  if v_product is null then
    select id into v_product from public.products
      where public.name_key(name) = public.name_key(p_name) order by created_at limit 1;
  end if;
  if v_product is null then
    insert into public.products (name) values (upper(trim(p_name))) returning id into v_product;
  end if;
  insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price, is_new, arrived, manual, added_at)
  values (p_supplier, v_product, null, coalesce(nullif(trim(p_name), ''), (select name from public.products where id = v_product)),
          p_price, true, true, true, now())
  on conflict (supplier_id, product_id) do update
    set price = excluded.price, raw_name = excluded.raw_name, is_new = true, added_at = now(),
        manual = public.offers.manual or public.offers.price_list_id is null;
  return v_product;
end $$;

create or replace function public.remove_manual_offer(p_supplier uuid, p_product uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_edit_supplier(p_supplier) then raise exception 'not allowed'; end if;
  delete from public.offers where supplier_id = p_supplier and product_id = p_product and manual;
end $$;

revoke execute on function public.can_edit_supplier(uuid) from public, anon;
revoke execute on function public.add_manual_offer(uuid, uuid, text, numeric) from public, anon;
revoke execute on function public.remove_manual_offer(uuid, uuid) from public, anon;
grant execute on function public.add_manual_offer(uuid, uuid, text, numeric) to authenticated;
grant execute on function public.remove_manual_offer(uuid, uuid) to authenticated;

-- The same medicine under two names (owner 2026-12-25: «CELESTENE GOUTTE …
-- CELESTENE GTTES BUV … واحد»): the admin joins them from the app; the
-- shortages follow too.
create or replace function public.admin_merge_product(p_keep uuid, p_dup uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if p_keep = p_dup then return; end if;
  delete from public.shortages s where s.product_id = p_dup
    and exists (select 1 from public.shortages t where t.product_id = p_keep and t.pharmacy_id = s.pharmacy_id);
  update public.shortages set product_id = p_keep where product_id = p_dup;
  perform public.merge_product(p_keep, p_dup);
end $$;
revoke execute on function public.admin_merge_product(uuid, uuid) from public, anon;
grant execute on function public.admin_merge_product(uuid, uuid) to authenticated;
