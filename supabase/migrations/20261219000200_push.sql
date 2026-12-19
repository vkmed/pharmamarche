-- Real notifications (owner 2026-12-19: «اريد ان يكون يظهر اشعار طبيعي»):
-- each phone's APNs token; the «notify-list» edge function reads them when
-- a supplier's list is published.
create table if not exists public.push_tokens (
  token text primary key,
  user_id uuid not null references public.profiles on delete cascade,
  platform text not null default 'ios',
  updated_at timestamptz not null default now()
);
alter table public.push_tokens enable row level security;
create policy "select own" on public.push_tokens for select to authenticated using (user_id = (select auth.uid()));
create policy "delete own" on public.push_tokens for delete to authenticated using (user_id = (select auth.uid()));
grant select, delete on public.push_tokens to authenticated;

-- a phone given to another account follows the account signed in
create or replace function public.save_push_token(p_token text, p_platform text default 'ios')
returns void language sql security definer set search_path = '' as $$
  insert into public.push_tokens (token, user_id, platform)
  values (p_token, (select auth.uid()), coalesce(p_platform, 'ios'))
  on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
$$;
revoke execute on function public.save_push_token(text, text) from public, anon;
grant execute on function public.save_push_token(text, text) to authenticated;

-- who is told of a supplier's new list, and how many medicines they ordered
-- before are cheaper in it (suggestions 1 and 7)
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
  where p.approved;
$$;
revoke execute on function public.push_targets(uuid) from public, anon, authenticated;
