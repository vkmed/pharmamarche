-- a pharmacy sent its order to a supplier (owner 2026-12-20): the supplier's
-- accounts are told. Only the pharmacy whose order it is may ask.
create or replace function public.new_order_plan(p_order uuid, p_supplier uuid)
returns json language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.orders where id = p_order and pharmacy_id = (select auth.uid())) then
    raise exception 'not allowed';
  end if;
  return json_build_object(
    'pharmacy', (select coalesce(nullif(p.name, ''), p.phone) from public.profiles p where p.id = (select auth.uid())),
    'lines', (select count(*) from public.order_lines where order_id = p_order and supplier_id = p_supplier),
    'tokens', (select coalesce(json_agg(t.token), '[]'::json) from public.push_tokens t
               join public.profiles p on p.id = t.user_id
               where p.supplier_id = p_supplier and p.role = 'supplier' and p.approved and t.token not like 'error:%'));
end $$;
revoke execute on function public.new_order_plan(uuid, uuid) from public, anon;
grant execute on function public.new_order_plan(uuid, uuid) to authenticated;
