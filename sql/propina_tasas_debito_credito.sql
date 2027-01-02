-- Comisión de la máquina Point en propinas: un porcentaje para débito y otro para crédito.
-- Tasas de enero 2027 según el correo de Mercado Pago del 1 de enero (Nivel 2): débito 1,99%, crédito 2,59%.
-- Se aplica junto con el cambio de agenda-equipo.html de la misma rama.

alter table public.config_reservas
  add column if not exists propina_pct_debito numeric(5,2) not null default 1.99,
  add column if not exists propina_pct_credito numeric(5,2) not null default 2.59;

update public.config_reservas set propina_pct_debito = 1.99, propina_pct_credito = 2.59 where id = 1;

create or replace function public.registrar_pago(p_id bigint, p_medio text, p_monto integer, p_propina integer default null)
 returns json
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare yo public.barberos; r public.reservas_web; adm boolean := public.es_admin_actual();
  pct numeric; com integer := null; neta integer := null; prop integer := nullif(p_propina, 0);
begin
  yo := public.mi_barbero();
  if yo.id is null and not adm then raise exception 'NO_AUTORIZADO'; end if;
  select * into r from public.reservas_web where id = p_id;
  if r.id is null or not (adm or r.barbero_id = yo.id) then raise exception 'NO_AUTORIZADO'; end if;
  if p_medio not in ('debito','credito','transferencia','efectivo') then raise exception 'MEDIO_INVALIDO'; end if;
  if p_monto is null or p_monto < 0 or p_monto > 10000000 then raise exception 'MONTO_INVALIDO'; end if;
  if prop is not null and (prop < 0 or prop > 1000000) then raise exception 'PROPINA_INVALIDA'; end if;
  if prop is not null then
    -- La máquina Point cobra distinto con débito y con crédito; efectivo y transferencia llegan completos.
    select case p_medio when 'debito' then propina_pct_debito when 'credito' then propina_pct_credito else 0 end
      into pct from public.config_reservas where id = 1;
    com := round(prop * coalesce(pct, 0) / 100.0)::integer;
    neta := prop - com;
  end if;
  update public.reservas_web
     set asistencia = 'asistio', aviso = null, medio_pago = p_medio, monto = p_monto,
         propina = prop, propina_comision = com, propina_neta = neta,
         marcado_en = now(), marcado_por = auth.jwt() ->> 'email'
   where id = p_id;
  return json_build_object('propina', prop, 'comision', com, 'neta', neta, 'porcentaje', pct);
end $function$;

create or replace function public.tasas_propina()
 returns json
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
begin
  if not public.es_equipo_actual() then raise exception 'NO_AUTORIZADO'; end if;
  return (select json_build_object('debito', propina_pct_debito, 'credito', propina_pct_credito) from public.config_reservas where id = 1);
end $function$;

create or replace function public.admin_guardar_tasas_propina(p_debito numeric, p_credito numeric)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if not public.es_admin_actual() then raise exception 'NO_AUTORIZADO'; end if;
  if p_debito is null or p_credito is null or p_debito < 0 or p_credito < 0 or p_debito > 10 or p_credito > 10 then raise exception 'DATOS'; end if;
  update public.config_reservas set propina_pct_debito = round(p_debito, 2), propina_pct_credito = round(p_credito, 2), actualizado_en = now() where id = 1;
end $function$;

revoke all on function public.tasas_propina() from public, anon;
revoke all on function public.admin_guardar_tasas_propina(numeric, numeric) from public, anon;
grant execute on function public.tasas_propina() to authenticated, service_role;
grant execute on function public.admin_guardar_tasas_propina(numeric, numeric) to authenticated, service_role;
