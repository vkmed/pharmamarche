-- One medicine, one product (owner 2026-12-19: «لماذا تتكرر كل مرة»): a line
-- left undecided was published as a new medicine even when the catalogue had
-- that very name, so the name was there twice and every next list asked
-- again. The copies are merged into the oldest, and publishing reuses a
-- product of the same name (the app's SupplierFile.key).
create or replace function public.name_key(p text) returns text
language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(upper(coalesce(p, '')), '[^A-Z0-9]+', ' ', 'g'))
$$;

do $$
declare
  g record;
  d uuid;
begin
  for g in
    select public.name_key(name) k, (array_agg(id order by created_at, id))[1] keep,
           (array_agg(id order by created_at, id))[2:] dups
    from public.products group by 1 having count(*) > 1
  loop
    foreach d in array g.dups loop
      -- a supplier with both: its cheaper offer stays, on the kept one
      update public.offers k set price = least(k.price, o.price)
        from public.offers o
        where o.product_id = d and k.product_id = g.keep and k.supplier_id = o.supplier_id;
      delete from public.offers o where o.product_id = d
        and exists (select 1 from public.offers k where k.product_id = g.keep and k.supplier_id = o.supplier_id);
      update public.offers set product_id = g.keep where product_id = d;
      update public.name_links set product_id = g.keep where product_id = d;
      delete from public.product_prefs p where p.product_id = d
        and exists (select 1 from public.product_prefs q where q.product_id = g.keep and q.pharmacy_id = p.pharmacy_id);
      update public.product_prefs set product_id = g.keep where product_id = d;
      update public.order_lines set product_id = g.keep where product_id = d;
      delete from public.products where id = d;
    end loop;
  end loop;
end $$;

create index if not exists products_name_key on public.products (public.name_key(name));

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
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price, is_new)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric,
            cardinality(v_before) > 0 and not (v_product = any (v_before)))
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;
