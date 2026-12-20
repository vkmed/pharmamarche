-- «notify-list» was refused every time (403): its server key could not read
-- the admin's profile. Now it asks as the admin who published, and the
-- database checks it: who is told, and of what.
create or replace function public.notify_plan(p_supplier uuid)
returns json language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  return json_build_object(
    'supplier', (select name from public.suppliers where id = p_supplier),
    'fresh', (select count(*) from public.offers where supplier_id = p_supplier and is_new),
    'camec', (select count(*) from public.offers o join public.products p on p.id = o.product_id
              where o.supplier_id = p_supplier and o.arrived and p.camec),
    'targets', (select coalesce(json_agg(t), '[]'::json) from public.push_targets(p_supplier) t),
    'hits', (select coalesce(json_agg(h), '[]'::json) from public.watch_hits(p_supplier) h));
end $$;
revoke execute on function public.notify_plan(uuid) from public, anon;
grant execute on function public.notify_plan(uuid) to authenticated;

-- a phone Apple no longer knows
create or replace function public.drop_push_token(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  delete from public.push_tokens where token = p_token;
end $$;
revoke execute on function public.drop_push_token(text) from public, anon;
grant execute on function public.drop_push_token(text) to authenticated;
