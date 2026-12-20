-- One medicine kept twice (owner 2026-12-20: «AMAREL … ولم يظهر انه اتى»): a
-- CAMEC medicine from the register and the same one named by a supplier. All
-- of the second goes to the first; the CAMEC mark, the lab, the favourites too.
create or replace function public.merge_product(p_keep uuid, p_dup uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_keep = p_dup then return; end if;
  update public.products k set camec = k.camec or d.camec, lab = coalesce(k.lab, d.lab)
    from public.products d where k.id = p_keep and d.id = p_dup;
  -- a supplier with both: its cheaper offer stays, on the kept one
  update public.offers k set price = least(k.price, o.price), arrived = k.arrived or o.arrived, is_new = k.is_new or o.is_new
    from public.offers o where o.product_id = p_dup and k.product_id = p_keep and k.supplier_id = o.supplier_id;
  delete from public.offers o where o.product_id = p_dup
    and exists (select 1 from public.offers k where k.product_id = p_keep and k.supplier_id = o.supplier_id);
  update public.offers set product_id = p_keep where product_id = p_dup;
  update public.name_links set product_id = p_keep where product_id = p_dup;
  delete from public.product_prefs p where p.product_id = p_dup
    and exists (select 1 from public.product_prefs q where q.product_id = p_keep and q.pharmacy_id = p.pharmacy_id);
  update public.product_prefs set product_id = p_keep where product_id = p_dup;
  delete from public.watches w where w.product_id = p_dup
    and exists (select 1 from public.watches v where v.product_id = p_keep and v.pharmacy_id = w.pharmacy_id);
  update public.watches set product_id = p_keep where product_id = p_dup;
  update public.order_lines set product_id = p_keep where product_id = p_dup;
  delete from public.products where id = p_dup;
end $$;
revoke execute on function public.merge_product(uuid, uuid) from public, anon, authenticated;
