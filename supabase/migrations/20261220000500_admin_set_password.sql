-- A pharmacy forgot its password (owner 2026-12-20: «نسيت كلمة سري»): the
-- sign-in is a phone number, no mail can be sent; the admin gives it a new one.
create or replace function public.admin_set_password(p_user uuid, p_password text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if length(coalesce(p_password, '')) < 6 then raise exception 'password too short'; end if;
  if exists (select 1 from public.profiles where id = p_user and role = 'admin') and p_user <> (select auth.uid()) then
    raise exception 'not allowed';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')), updated_at = now()
  where id = p_user;
end $$;
revoke execute on function public.admin_set_password(uuid, text) from public, anon;
grant execute on function public.admin_set_password(uuid, text) to authenticated;
