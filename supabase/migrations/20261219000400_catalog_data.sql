-- The whole catalogue in one answer (owner 2026-12-19: «أحسه بطيئ»): the
-- products and the offers were read 1000 rows at a time, one page after the
-- other (11 round trips); now one, small (arrays, no column names).
create or replace function public.catalog_data()
returns json language sql stable security invoker set search_path = '' as $$
  select json_build_object(
    'products', coalesce((select json_agg(json_build_array(p.id, p.name)) from public.products p), '[]'::json),
    'offers', coalesce((select json_agg(json_build_array(o.supplier_id, o.product_id, o.raw_name, o.price, o.is_new)) from public.offers o), '[]'::json)
  );
$$;
revoke execute on function public.catalog_data() from public, anon;
grant execute on function public.catalog_data() to authenticated;
