-- A supplier's name is remembered for its next lists only when it is sure:
-- the admin chose the medicine, or the name made a new medicine. A guess of
-- the matcher is not remembered (owner 2026-12-18: «ACLAV 1G INJ» guessed as
-- a sachet must not stay so): the next list guesses it again, better.
create or replace function public.publish_price_list(p_supplier uuid, p_file text, p_lines jsonb)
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
    if coalesce((l ->> 'remember')::boolean, true) then
      insert into public.name_links (supplier_id, raw_key, product_id)
      values (p_supplier, l ->> 'raw_key', v_product)
      on conflict (supplier_id, raw_key) do update set product_id = excluded.product_id;
    else
      delete from public.name_links where supplier_id = p_supplier and raw_key = l ->> 'raw_key';
    end if;
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric)
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;

-- the guesses remembered before: forgotten (their offers stay until the next list)
delete from public.name_links nl
using public.offers o, public.products p
where o.supplier_id = nl.supplier_id and o.product_id = nl.product_id and p.id = o.product_id
  and o.raw_name <> p.name;
