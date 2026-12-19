-- «جديد» is a name in the supplier's new PDF that its last PDF did not have
-- (owner 2026-12-19): a line linked to another medicine is not new. Each
-- list keeps its names; the lists before keep their offers' names.
alter table public.price_lists add column if not exists keys text[];

update public.price_lists l set keys = (
  select coalesce(array_agg(distinct public.name_key(o.raw_name)), '{}') from public.offers o where o.supplier_id = l.supplier_id)
where l.id = (select p.id from public.price_lists p where p.supplier_id = l.supplier_id order by p.uploaded_at desc limit 1);

-- ESMV's last list was the same file as the one before: nothing in it is new
update public.offers o set is_new = false
from public.price_lists pl
where o.price_list_id = pl.id and pl.file_name = (
  select p2.file_name from public.price_lists p2 where p2.supplier_id = pl.supplier_id and p2.id <> pl.id
  and p2.uploaded_at < pl.uploaded_at order by p2.uploaded_at desc limit 1);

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
    insert into public.offers (supplier_id, product_id, price_list_id, raw_name, price, is_new)
    values (p_supplier, v_product, v_list, l ->> 'raw_name', nullif(l ->> 'price', '')::numeric,
            -- new: its name was not in the supplier's list before (owner 2026-12-19:
            -- «الأدوية التي في ملف PDF الجديد وليست في القديم»), whatever it is linked to
            case when v_prev is not null then not ((l ->> 'raw_key') = any (v_prev))
                 else cardinality(v_prev_names) > 0 and not (public.name_key(l ->> 'raw_name') = any (v_prev_names)) end)
    on conflict (supplier_id, product_id) do update
      set raw_name = excluded.raw_name, price = least(public.offers.price, excluded.price), price_list_id = v_list;
  end loop;
  return v_list;
end $$;
