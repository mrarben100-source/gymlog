-- Gym Log: Schritte im Hintergrund vom iPhone-Kurzbefehl empfangen.
-- Einmal im Supabase-Dashboard unter "SQL Editor" einfügen und auf "Run" klicken.
-- Der Kurzbefehl ruft danach POST /rest/v1/rpc/gymlog_push_steps auf.
-- Sicherheit: Nur wer den persönlichen Schlüssel aus der App kennt (Zeile id='pushtoken'),
-- kann Schritte für dieses Konto schreiben – und nur Schritte, sonst nichts.

create or replace function public.gymlog_push_steps(p_token text, p_steps integer, p_day date default null)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid public.gymlog.user_id%type;
  v_d   text;
begin
  if p_token is null or length(p_token) < 32 then
    raise exception 'Ungültiger Schlüssel';
  end if;
  select user_id into v_uid from public.gymlog
   where id = 'pushtoken' and data->>'t' = p_token
   limit 1;
  if v_uid is null then
    raise exception 'Unbekannter Schlüssel';
  end if;
  if p_steps is null or p_steps < 0 or p_steps > 200000 then
    raise exception 'Ungültige Schrittzahl';
  end if;
  v_d := to_char(coalesce(p_day, (now() at time zone 'Europe/Zurich')::date), 'YYYY-MM-DD');
  execute format(
    'insert into public.gymlog (user_id, id, data, updated_at) values ($1, $2, %L, now())
     on conflict (user_id, id) do update set data = excluded.data, updated_at = now()',
    json_build_object('d', v_d, 'n', p_steps)::text)
  using v_uid, 'st_' || v_d;
  return v_d || ': ' || p_steps || ' Schritte';
end;
$$;

revoke all on function public.gymlog_push_steps(text, integer, date) from public;
grant execute on function public.gymlog_push_steps(text, integer, date) to anon, authenticated;

-- API sofort neu laden, damit der Kurzbefehl die Funktion findet
notify pgrst, 'reload schema';
