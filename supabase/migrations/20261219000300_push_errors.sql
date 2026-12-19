-- A phone that could not get its token leaves «error:<user>» with the reason
-- (platform «error …»), so it can be understood; only real tokens are told.
create or replace function public.push_targets(p_supplier uuid)
returns table (token text, drops int) language sql security definer set search_path = '' as $$
  with last as (
    select distinct on (o.pharmacy_id, ol.product_id) o.pharmacy_id, ol.product_id, ol.price
    from public.order_lines ol join public.orders o on o.id = ol.order_id
    where ol.price > 0 and ol.product_id is not null
    order by o.pharmacy_id, ol.product_id, o.created_at desc
  )
  select t.token,
         (select count(*)::int from last l
            join public.offers f on f.product_id = l.product_id and f.supplier_id = p_supplier
           where l.pharmacy_id = t.user_id and f.price < l.price * 0.98)
  from public.push_tokens t join public.profiles p on p.id = t.user_id
  where p.approved and t.platform = 'ios';
$$;
revoke execute on function public.push_targets(uuid) from public, anon, authenticated;
