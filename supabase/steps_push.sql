-- Gym Log: Schritte und Rad-Trainings aus Apple Health im Hintergrund empfangen.
-- Einmal im Supabase-Dashboard (Projekt "Gymlog Project") unter "SQL Editor" einfügen und "Run" klicken.
-- Sicherheit: Nur wer den persönlichen Schlüssel aus der App kennt (Zeile id='pushtoken'),
-- kann Schritte/Trainings für dieses Konto schreiben – sonst nichts.

create or replace function public.gymlog_token_user(p_token text)
returns public.gymlog.user_id%type
language plpgsql security definer set search_path = public
as $$
declare v_uid public.gymlog.user_id%type;
begin
  if p_token is null or length(p_token) < 32 then raise exception 'Ungültiger Schlüssel'; end if;
  select user_id into v_uid from public.gymlog where id = 'pushtoken' and data->>'t' = p_token limit 1;
  if v_uid is null then raise exception 'Unbekannter Schlüssel'; end if;
  return v_uid;
end; $$;

-- Schritte eines Tages (ohne p_day = heute, Zeitzone Zürich). Überschreibt den Tageswert.
create or replace function public.gymlog_push_steps(p_token text, p_steps integer, p_day date default null)
returns text
language plpgsql security definer set search_path = public
as $$
declare v_uid public.gymlog.user_id%type; v_d text;
begin
  v_uid := public.gymlog_token_user(p_token);
  if p_steps is null or p_steps < 0 or p_steps > 200000 then raise exception 'Ungültige Schrittzahl'; end if;
  v_d := to_char(coalesce(p_day, (now() at time zone 'Europe/Zurich')::date), 'YYYY-MM-DD');
  execute format(
    'insert into public.gymlog (user_id, id, data, updated_at) values ($1, $2, %L, now())
     on conflict (user_id, id) do update set data = excluded.data, updated_at = now()',
    json_build_object('d', v_d, 'n', p_steps)::text)
  using v_uid, 'st_' || v_d;
  return v_d || ': ' || p_steps || ' Schritte';
end; $$;

-- Ein Training aus Health (z. B. Radfahren). Gleiche Startzeit = gleiches Training (wird überschrieben).
create or replace function public.gymlog_push_workout(p_token text, p_start timestamptz, p_minutes numeric,
  p_kcal numeric default null, p_km numeric default null, p_type text default 'Rad')
returns text
language plpgsql security definer set search_path = public
as $$
declare v_uid public.gymlog.user_id%type; v_id text;
begin
  v_uid := public.gymlog_token_user(p_token);
  if p_start is null or p_minutes is null or p_minutes <= 0 or p_minutes > 600 then raise exception 'Ungültige Dauer'; end if;
  v_id := 'hw_' || to_char(p_start at time zone 'Europe/Zurich', 'YYYYMMDDHH24MI');
  execute format(
    'insert into public.gymlog (user_id, id, data, updated_at) values ($1, $2, %L, now())
     on conflict (user_id, id) do update set data = excluded.data, updated_at = now()',
    json_build_object('start', p_start, 'min', round(p_minutes), 'kcal', round(coalesce(p_kcal, 0)),
                      'km', round(coalesce(p_km, 0), 1), 'type', left(coalesce(p_type, 'Rad'), 40))::text)
  using v_uid, v_id;
  return 'Training ' || to_char(p_start at time zone 'Europe/Zurich', 'DD.MM. HH24:MI') || ' gespeichert';
end; $$;

revoke all on function public.gymlog_token_user(text) from public, anon, authenticated;
revoke all on function public.gymlog_push_steps(text, integer, date) from public;
revoke all on function public.gymlog_push_workout(text, timestamptz, numeric, numeric, numeric, text) from public;
grant execute on function public.gymlog_push_steps(text, integer, date) to anon, authenticated;
grant execute on function public.gymlog_push_workout(text, timestamptz, numeric, numeric, numeric, text) to anon, authenticated;

-- API sofort neu laden, damit der Kurzbefehl die Funktionen findet
notify pgrst, 'reload schema';
