-- An order made on the phone, perhaps without the internet (owner
-- 2026-12-19: «يعمل بدون النت»): its id and time come from the phone, and it
-- is saved whole or not at all; saved twice (sent again after a cut) it stays one.
create or replace function public.save_order(p_id uuid, p_at timestamptz, p_lines jsonb)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if exists (select 1 from public.orders where id = p_id) then return; end if;
  insert into public.orders (id, pharmacy_id, created_at) values (p_id, (select auth.uid()), coalesce(p_at, now()));
  insert into public.order_lines (order_id, supplier_id, product_id, name, qty, price, sent_at)
  select p_id, (l->>'supplier_id')::uuid, (l->>'product_id')::uuid, l->>'name', (l->>'qty')::numeric,
         (l->>'price')::numeric, (l->>'sent_at')::timestamptz
  from jsonb_array_elements(p_lines) l;
end;
$$;
revoke execute on function public.save_order(uuid, timestamptz, jsonb) from public, anon;
grant execute on function public.save_order(uuid, timestamptz, jsonb) to authenticated;
