-- =====================================================================
-- Tablero del turno · Esquema relacional
-- =====================================================================
-- Catálogos:      tipos_turno, tipos_checklist
-- Configuración:  locales -> empleados, plantillas_meta, checklist_grupos -> checklist_tareas
-- Operación:      turnos -> turno_metas, turno_tareas, firmas_checklist
-- Auditoría:      bitacora (se llena sola con triggers)
-- =====================================================================

-- ---------- Función común: actualiza la marca de tiempo ----------
create or replace function public.set_actualizado_en()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.actualizado_en := now();
  return new;
end $$;

-- =====================================================================
-- CATÁLOGOS
-- =====================================================================
create table public.tipos_turno (
  id          smallint generated always as identity primary key,
  nombre      text not null unique check (length(btrim(nombre)) between 1 and 40),
  hora_inicio time,
  hora_fin    time,
  orden       smallint not null default 0
);
comment on table public.tipos_turno is 'Catálogo de turnos: Mañana, Tarde, Noche.';

create table public.tipos_checklist (
  codigo text primary key check (codigo ~ '^[a-z_]+$'),
  nombre text not null,
  orden  smallint not null default 0
);
comment on table public.tipos_checklist is 'Catálogo de checklists: apertura y cierre.';

-- =====================================================================
-- CONFIGURACIÓN DEL LOCAL
-- =====================================================================
create table public.locales (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null check (length(btrim(nombre)) between 1 and 120),
  moneda         text not null default 'S/' check (length(moneda) between 1 and 5),
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
comment on table public.locales is 'Restaurantes o tiendas que usan el tablero.';

create table public.empleados (
  id             uuid primary key default gen_random_uuid(),
  local_id       uuid not null references public.locales(id) on delete cascade,
  nombre         text not null check (length(btrim(nombre)) between 1 and 80),
  rol            text not null default 'encargado'
                 check (rol in ('encargado','cocina','caja','salon','otro')),
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create unique index empleados_local_nombre_uk on public.empleados (local_id, lower(btrim(nombre)));
comment on table public.empleados is 'Personas que lideran turnos y firman checklists.';

create table public.plantillas_meta (
  id             uuid primary key default gen_random_uuid(),
  local_id       uuid not null references public.locales(id) on delete cascade,
  clave          text check (clave ~ '^[a-z_]+$'),
  nombre         text not null check (length(btrim(nombre)) between 1 and 120),
  unidad         text not null default 'count' check (unidad in ('money','count','min','pct')),
  direccion      text not null default 'up' check (direccion in ('up','down')),
  objetivo       numeric(12,2) not null default 0 check (objetivo >= 0),
  paso           numeric(12,2) not null default 1 check (paso > 0),
  icono          text not null default 'target',
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index plantillas_meta_local_idx on public.plantillas_meta (local_id, orden);
create unique index plantillas_meta_clave_uk on public.plantillas_meta (local_id, clave)
  where clave is not null and activo;
comment on table public.plantillas_meta is 'Metas configuradas por local. clave identifica metas especiales (ventas, tickets) para los KPI.';
comment on column public.plantillas_meta.direccion is 'up = llegar a la meta; down = no pasar el límite';

create table public.checklist_grupos (
  id             uuid primary key default gen_random_uuid(),
  local_id       uuid not null references public.locales(id) on delete cascade,
  tipo_checklist text not null references public.tipos_checklist(codigo) on update cascade,
  nombre         text not null check (length(btrim(nombre)) between 1 and 80),
  icono          text not null default 'target',
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index checklist_grupos_local_idx on public.checklist_grupos (local_id, tipo_checklist, orden);
create index checklist_grupos_tipo_idx on public.checklist_grupos (tipo_checklist);
comment on table public.checklist_grupos is 'Áreas de cada checklist (Cocina, Salón, Caja...).';

create table public.checklist_tareas (
  id             uuid primary key default gen_random_uuid(),
  grupo_id       uuid not null references public.checklist_grupos(id) on delete cascade,
  texto          text not null check (length(btrim(texto)) between 1 and 300),
  critica        boolean not null default false,
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index checklist_tareas_grupo_idx on public.checklist_tareas (grupo_id, orden);
comment on table public.checklist_tareas is 'Tareas plantilla. critica = obligatoria para firmar.';

-- =====================================================================
-- OPERACIÓN DEL TURNO
-- =====================================================================
create table public.turnos (
  id             uuid primary key default gen_random_uuid(),
  local_id       uuid not null references public.locales(id) on delete cascade,
  tipo_turno_id  smallint not null references public.tipos_turno(id),
  encargado_id   uuid references public.empleados(id) on delete set null,
  estado         text not null default 'abierto' check (estado in ('abierto','cerrado')),
  inicio         timestamptz not null default now(),
  fin            timestamptz,
  notas          text not null default '' check (length(notas) <= 5000),
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  constraint turnos_fechas_ck check (fin is null or fin >= inicio),
  constraint turnos_cierre_ck check ((estado = 'cerrado') = (fin is not null))
);
create unique index turnos_un_abierto_por_local on public.turnos (local_id) where estado = 'abierto';
create index turnos_local_inicio_idx on public.turnos (local_id, inicio desc);
create index turnos_tipo_idx on public.turnos (tipo_turno_id);
create index turnos_encargado_idx on public.turnos (encargado_id);
comment on table public.turnos is 'Cada turno trabajado. Solo puede haber un turno abierto por local.';

create table public.turno_metas (
  id                uuid primary key default gen_random_uuid(),
  turno_id          uuid not null references public.turnos(id) on delete cascade,
  plantilla_meta_id uuid not null references public.plantillas_meta(id) on delete restrict,
  objetivo          numeric(12,2) not null check (objetivo >= 0),
  valor_actual      numeric(12,2) not null default 0 check (valor_actual >= 0),
  creado_en         timestamptz not null default now(),
  actualizado_en    timestamptz not null default now(),
  constraint turno_metas_uk unique (turno_id, plantilla_meta_id)
);
create index turno_metas_plantilla_idx on public.turno_metas (plantilla_meta_id);
comment on table public.turno_metas is 'Avance de cada meta en un turno. objetivo es la foto del objetivo vigente en ese turno.';

create table public.turno_tareas (
  id             uuid primary key default gen_random_uuid(),
  turno_id       uuid not null references public.turnos(id) on delete cascade,
  tarea_id       uuid not null references public.checklist_tareas(id) on delete restrict,
  hecha          boolean not null default false,
  hecha_en       timestamptz,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  constraint turno_tareas_uk unique (turno_id, tarea_id),
  constraint turno_tareas_hecha_ck check (hecha = (hecha_en is not null))
);
create index turno_tareas_tarea_idx on public.turno_tareas (tarea_id);
comment on table public.turno_tareas is 'Estado de cada tarea del checklist en un turno.';

create table public.firmas_checklist (
  id                uuid primary key default gen_random_uuid(),
  turno_id          uuid not null references public.turnos(id) on delete cascade,
  tipo_checklist    text not null references public.tipos_checklist(codigo) on update cascade,
  empleado_id       uuid references public.empleados(id) on delete set null,
  firmado_por       text not null check (length(btrim(firmado_por)) between 1 and 80),
  firmado_en        timestamptz not null default now(),
  tareas_pendientes integer not null default 0 check (tareas_pendientes >= 0),
  constraint firmas_checklist_uk unique (turno_id, tipo_checklist)
);
create index firmas_tipo_idx on public.firmas_checklist (tipo_checklist);
create index firmas_empleado_idx on public.firmas_checklist (empleado_id);
comment on table public.firmas_checklist is 'Firma del encargado al terminar apertura o cierre. Una por checklist y turno.';

-- =====================================================================
-- AUDITORÍA
-- =====================================================================
create table public.bitacora (
  id          bigint generated always as identity primary key,
  tabla       text not null,
  operacion   text not null check (operacion in ('INSERT','UPDATE','DELETE')),
  registro_id text,
  antes       jsonb,
  despues     jsonb,
  en          timestamptz not null default now()
);
create index bitacora_tabla_idx on public.bitacora (tabla, en desc);
comment on table public.bitacora is 'Historial automático de todo lo que se agrega, modifica o elimina.';

create or replace function public.registrar_bitacora()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_row jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
  insert into public.bitacora (tabla, operacion, registro_id, antes, despues)
  values (tg_table_name, tg_op, v_row->>'id',
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return null;
end $$;
revoke all on function public.registrar_bitacora() from public, anon, authenticated;

-- ---------- Triggers de marca de tiempo y bitácora ----------
do $$
declare t text;
begin
  foreach t in array array['locales','empleados','plantillas_meta','checklist_grupos','checklist_tareas',
                           'turnos','turno_metas','turno_tareas'] loop
    execute format('create trigger %I before update on public.%I for each row execute function public.set_actualizado_en()',
                   t || '_actualizado', t);
  end loop;
  foreach t in array array['locales','empleados','plantillas_meta','checklist_grupos','checklist_tareas',
                           'turnos','turno_metas','turno_tareas','firmas_checklist'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.registrar_bitacora()',
                   t || '_bitacora', t);
  end loop;
end $$;

-- =====================================================================
-- REGLAS DE NEGOCIO (triggers)
-- =====================================================================

-- Nueva meta o cambio de objetivo -> se refleja en el turno abierto
create or replace function public.sync_meta_turno_abierto()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.activo then
    insert into public.turno_metas (turno_id, plantilla_meta_id, objetivo)
    select t.id, new.id, new.objetivo from public.turnos t
     where t.local_id = new.local_id and t.estado = 'abierto'
    on conflict do nothing;
  elsif tg_op = 'UPDATE' and new.objetivo is distinct from old.objetivo then
    update public.turno_metas tm set objetivo = new.objetivo
      from public.turnos t
     where tm.turno_id = t.id and t.estado = 'abierto' and tm.plantilla_meta_id = new.id;
  end if;
  return null;
end $$;
create trigger plantillas_meta_sync after insert or update on public.plantillas_meta
  for each row execute function public.sync_meta_turno_abierto();

-- Nueva tarea -> se agrega al checklist del turno abierto
create or replace function public.sync_tarea_turno_abierto()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.activo then
    insert into public.turno_tareas (turno_id, tarea_id)
    select t.id, new.id
      from public.checklist_grupos g join public.turnos t on t.local_id = g.local_id and t.estado = 'abierto'
     where g.id = new.grupo_id
    on conflict do nothing;
  end if;
  return null;
end $$;
create trigger checklist_tareas_sync after insert on public.checklist_tareas
  for each row execute function public.sync_tarea_turno_abierto();

-- No se puede marcar tareas de un checklist firmado ni de un turno cerrado
create or replace function public.validar_turno_tarea()
returns trigger language plpgsql set search_path = '' as $$
declare v_tipo text; v_estado text;
begin
  if new.hecha is distinct from old.hecha then
    select estado into v_estado from public.turnos where id = new.turno_id;
    if v_estado <> 'abierto' then
      raise exception 'El turno ya está cerrado: no se pueden cambiar sus tareas';
    end if;
    select g.tipo_checklist into v_tipo
      from public.checklist_tareas ct join public.checklist_grupos g on g.id = ct.grupo_id
     where ct.id = new.tarea_id;
    if exists (select 1 from public.firmas_checklist f where f.turno_id = new.turno_id and f.tipo_checklist = v_tipo) then
      raise exception 'El checklist de % ya está firmado. Reábrelo para modificarlo.', v_tipo;
    end if;
    new.hecha_en := case when new.hecha then now() else null end;
  end if;
  return new;
end $$;
create trigger turno_tareas_validar before update on public.turno_tareas
  for each row execute function public.validar_turno_tarea();

-- No se puede cambiar el avance de metas de un turno cerrado
create or replace function public.validar_turno_meta()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.valor_actual is distinct from old.valor_actual
     and exists (select 1 from public.turnos where id = new.turno_id and estado <> 'abierto') then
    raise exception 'El turno ya está cerrado: no se puede cambiar el avance de sus metas';
  end if;
  return new;
end $$;
create trigger turno_metas_validar before update on public.turno_metas
  for each row execute function public.validar_turno_meta();

-- =====================================================================
-- FUNCIONES (operaciones completas y atómicas)
-- =====================================================================

-- Cierra el turno abierto y abre uno nuevo con todas las metas y tareas en cero
create or replace function public.abrir_turno(p_local uuid, p_tipo smallint default null)
returns uuid language plpgsql set search_path = '' as $$
declare v_id uuid; v_tipo smallint;
begin
  if not exists (select 1 from public.locales where id = p_local) then
    raise exception 'El local no existe';
  end if;
  select tipo_turno_id into v_tipo from public.turnos where local_id = p_local and estado = 'abierto';
  update public.turnos set estado = 'cerrado', fin = now() where local_id = p_local and estado = 'abierto';
  v_tipo := coalesce(p_tipo, v_tipo, (select id from public.tipos_turno order by orden, id limit 1));
  insert into public.turnos (local_id, tipo_turno_id) values (p_local, v_tipo) returning id into v_id;
  insert into public.turno_metas (turno_id, plantilla_meta_id, objetivo)
    select v_id, p.id, p.objetivo from public.plantillas_meta p where p.local_id = p_local and p.activo;
  insert into public.turno_tareas (turno_id, tarea_id)
    select v_id, ct.id from public.checklist_tareas ct
      join public.checklist_grupos g on g.id = ct.grupo_id
     where g.local_id = p_local and g.activo and ct.activo;
  return v_id;
end $$;

-- Asigna el encargado del turno (lo crea en empleados si no existe)
create or replace function public.asignar_encargado(p_turno uuid, p_nombre text)
returns uuid language plpgsql set search_path = '' as $$
declare v_local uuid; v_emp uuid; v_nom text := nullif(btrim(coalesce(p_nombre,'')), '');
begin
  select local_id into v_local from public.turnos where id = p_turno;
  if v_local is null then raise exception 'El turno no existe'; end if;
  if v_nom is not null then
    if length(v_nom) > 80 then raise exception 'El nombre del encargado es muy largo (máx. 80)'; end if;
    select id into v_emp from public.empleados where local_id = v_local and lower(btrim(nombre)) = lower(v_nom);
    if v_emp is null then
      insert into public.empleados (local_id, nombre) values (v_local, v_nom) returning id into v_emp;
    elsif not (select activo from public.empleados where id = v_emp) then
      update public.empleados set activo = true where id = v_emp;
    end if;
  end if;
  update public.turnos set encargado_id = v_emp where id = p_turno;
  return v_emp;
end $$;

-- Firma un checklist validando encargado y tareas críticas
create or replace function public.firmar_checklist(p_turno uuid, p_tipo text, p_nombre text)
returns uuid language plpgsql set search_path = '' as $$
declare v_emp uuid; v_crit int; v_pend int; v_id uuid; v_nom text := nullif(btrim(coalesce(p_nombre,'')), '');
begin
  if v_nom is null then raise exception 'Escribe el nombre del encargado antes de firmar'; end if;
  if not exists (select 1 from public.turnos where id = p_turno and estado = 'abierto') then
    raise exception 'Solo se puede firmar en un turno abierto';
  end if;
  if exists (select 1 from public.firmas_checklist where turno_id = p_turno and tipo_checklist = p_tipo) then
    raise exception 'Este checklist ya está firmado';
  end if;
  select count(*) filter (where not tt.hecha and ct.critica), count(*) filter (where not tt.hecha)
    into v_crit, v_pend
    from public.turno_tareas tt
    join public.checklist_tareas ct on ct.id = tt.tarea_id
    join public.checklist_grupos g on g.id = ct.grupo_id
   where tt.turno_id = p_turno and g.tipo_checklist = p_tipo;
  if v_crit > 0 then
    raise exception 'Faltan % tarea(s) crítica(s) para poder firmar', v_crit;
  end if;
  v_emp := public.asignar_encargado(p_turno, v_nom);
  insert into public.firmas_checklist (turno_id, tipo_checklist, empleado_id, firmado_por, tareas_pendientes)
  values (p_turno, p_tipo, v_emp, v_nom, v_pend) returning id into v_id;
  return v_id;
end $$;

-- Elimina una meta. Si ya tiene historia en turnos cerrados, se archiva en vez de borrarse.
create or replace function public.eliminar_plantilla_meta(p_id uuid)
returns text language plpgsql set search_path = '' as $$
begin
  delete from public.turno_metas tm using public.turnos t
   where tm.turno_id = t.id and t.estado = 'abierto' and tm.plantilla_meta_id = p_id;
  if exists (select 1 from public.turno_metas where plantilla_meta_id = p_id) then
    update public.plantillas_meta set activo = false where id = p_id;
    return 'archivada';
  end if;
  delete from public.plantillas_meta where id = p_id;
  return 'eliminada';
end $$;

-- Elimina una tarea con la misma lógica (archiva si tiene historia)
create or replace function public.eliminar_tarea(p_id uuid)
returns text language plpgsql set search_path = '' as $$
begin
  delete from public.turno_tareas tt using public.turnos t
   where tt.turno_id = t.id and t.estado = 'abierto' and tt.tarea_id = p_id;
  if exists (select 1 from public.turno_tareas where tarea_id = p_id) then
    update public.checklist_tareas set activo = false where id = p_id;
    return 'archivada';
  end if;
  delete from public.checklist_tareas where id = p_id;
  return 'eliminada';
end $$;

-- Elimina un área completa con sus tareas
create or replace function public.eliminar_grupo(p_id uuid)
returns text language plpgsql set search_path = '' as $$
declare r record;
begin
  for r in select id from public.checklist_tareas where grupo_id = p_id loop
    perform public.eliminar_tarea(r.id);
  end loop;
  if exists (select 1 from public.checklist_tareas where grupo_id = p_id) then
    update public.checklist_grupos set activo = false where id = p_id;
    return 'archivada';
  end if;
  delete from public.checklist_grupos where id = p_id;
  return 'eliminada';
end $$;

-- =====================================================================
-- VISTA DE RESUMEN (historial)
-- =====================================================================
create or replace view public.v_turnos_resumen with (security_invoker = true) as
select t.id, t.local_id, l.nombre as local, l.moneda, tt.nombre as turno,
       e.nombre as encargado, t.estado, t.inicio, t.fin, t.notas,
       m.venta, m.tickets, coalesce(m.metas_logradas, 0) as metas_logradas, coalesce(m.metas_total, 0) as metas_total,
       coalesce(c.apertura_hechas, 0) as apertura_hechas, coalesce(c.apertura_total, 0) as apertura_total,
       coalesce(c.cierre_hechas, 0) as cierre_hechas, coalesce(c.cierre_total, 0) as cierre_total,
       fa.firmado_por as firma_apertura, fc.firmado_por as firma_cierre
  from public.turnos t
  join public.locales l on l.id = t.local_id
  join public.tipos_turno tt on tt.id = t.tipo_turno_id
  left join public.empleados e on e.id = t.encargado_id
  left join lateral (
    select max(tm.valor_actual) filter (where p.clave = 'ventas')  as venta,
           max(tm.valor_actual) filter (where p.clave = 'tickets') as tickets,
           count(*) filter (where (p.direccion = 'up' and tm.objetivo > 0 and tm.valor_actual >= tm.objetivo)
                               or (p.direccion = 'down' and tm.valor_actual > 0 and tm.valor_actual <= tm.objetivo)) as metas_logradas,
           count(*) as metas_total
      from public.turno_metas tm join public.plantillas_meta p on p.id = tm.plantilla_meta_id
     where tm.turno_id = t.id) m on true
  left join lateral (
    select count(*) filter (where g.tipo_checklist = 'apertura' and x.hecha) as apertura_hechas,
           count(*) filter (where g.tipo_checklist = 'apertura')             as apertura_total,
           count(*) filter (where g.tipo_checklist = 'cierre' and x.hecha)   as cierre_hechas,
           count(*) filter (where g.tipo_checklist = 'cierre')               as cierre_total
      from public.turno_tareas x
      join public.checklist_tareas ct on ct.id = x.tarea_id
      join public.checklist_grupos g on g.id = ct.grupo_id
     where x.turno_id = t.id) c on true
  left join public.firmas_checklist fa on fa.turno_id = t.id and fa.tipo_checklist = 'apertura'
  left join public.firmas_checklist fc on fc.turno_id = t.id and fc.tipo_checklist = 'cierre';

-- =====================================================================
-- SEGURIDAD (RLS) — el tablero se usa sin login desde las tablets
-- =====================================================================
alter table public.tipos_turno      enable row level security;
alter table public.tipos_checklist  enable row level security;
alter table public.locales          enable row level security;
alter table public.empleados        enable row level security;
alter table public.plantillas_meta  enable row level security;
alter table public.checklist_grupos enable row level security;
alter table public.checklist_tareas enable row level security;
alter table public.turnos           enable row level security;
alter table public.turno_metas      enable row level security;
alter table public.turno_tareas     enable row level security;
alter table public.firmas_checklist enable row level security;
alter table public.bitacora         enable row level security;

-- Catálogos y bitácora: solo lectura
create policy lectura on public.tipos_turno     for select to anon, authenticated using (true);
create policy lectura on public.tipos_checklist for select to anon, authenticated using (true);
create policy lectura on public.bitacora        for select to anon, authenticated using (true);

-- Locales: leer y modificar (no crear ni borrar desde la app)
create policy lectura   on public.locales for select to anon, authenticated using (true);
create policy modificar on public.locales for update to anon, authenticated using (true) with check (true);

-- Configuración y operación: CRUD completo
do $$
declare t text;
begin
  foreach t in array array['empleados','plantillas_meta','checklist_grupos','checklist_tareas',
                           'turno_metas','turno_tareas','firmas_checklist'] loop
    execute format('create policy lectura on public.%I for select to anon, authenticated using (true)', t);
    execute format('create policy agregar on public.%I for insert to anon, authenticated with check (true)', t);
    execute format('create policy modificar on public.%I for update to anon, authenticated using (true) with check (true)', t);
    execute format('create policy eliminar on public.%I for delete to anon, authenticated using (true)', t);
  end loop;
end $$;

-- Turnos: solo se pueden eliminar turnos cerrados
create policy lectura   on public.turnos for select to anon, authenticated using (true);
create policy agregar   on public.turnos for insert to anon, authenticated with check (estado = 'abierto');
create policy modificar on public.turnos for update to anon, authenticated using (true) with check (true);
create policy eliminar  on public.turnos for delete to anon, authenticated using (estado = 'cerrado');

-- =====================================================================
-- TIEMPO REAL (todas las tablets ven los cambios al momento)
-- =====================================================================
alter publication supabase_realtime add table
  public.locales, public.empleados, public.plantillas_meta, public.checklist_grupos, public.checklist_tareas,
  public.turnos, public.turno_metas, public.turno_tareas, public.firmas_checklist;
