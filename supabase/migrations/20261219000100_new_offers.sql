-- «الأدوية الجديدة» (owner 2026-12-19): an offer is new when its supplier
-- did not have the medicine in its list before this one (a supplier's
-- first list marks nothing new).
alter table public.offers add column if not exists is_new boolean not null default false;

create or replace function public.publish_price_list(p_supplier uuid, p_file text, p_lines jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_list uuid;
  l jsonb;
  v_product uuid;
  v_before uuid[];
begin
  if not (public.is_admin() or exists (select 1 from public.profiles
          where id = (select auth.uid()) and role = 'supplier' and approved and supplier_id = p_supplier)) then
    raise exception 'not allowed';
  end if;
  insert into public.price_lists (supplier_id, file_name, line_count, uploaded_by)
  values (p_supplier, coalesce(p_file, ''), jsonb_array_length(p_lines), (select auth.uid()))
  returning id into v_list;
  select coalesce(array_agg(product_id), '{}') into v_before from public.offers where supplier_id = p_supplier;
  delete from public.offers where supplier_id = p_supplier;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_product := nullif(l ->> 'product_id', '')::uuid;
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
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price, is_new)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric,
            cardinality(v_before) > 0 and not (v_product = any (v_before)))
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;
