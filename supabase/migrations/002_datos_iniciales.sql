-- Datos iniciales: catálogos, un local con sus metas y checklists, y el primer turno abierto
insert into public.tipos_turno (nombre, hora_inicio, hora_fin, orden) values
  ('Mañana', '07:00', '15:00', 1), ('Tarde', '15:00', '23:00', 2), ('Noche', '23:00', '07:00', 3);

insert into public.tipos_checklist (codigo, nombre, orden) values
  ('apertura', 'Apertura', 1), ('cierre', 'Cierre', 2);

do $$
declare
  v_local uuid; v_g uuid; g jsonb; t text; i int; gi int := 0;
  v_grupos jsonb := '[
    {"tipo":"apertura","nombre":"Cocina","icono":"flame","tareas":[
      "Encender plancha, freidoras y hornos; verificar temperatura",
      "!Temperatura de cámaras: refrigeración ≤ 5 °C, congelación ≤ -18 °C",
      "!Revisar vencimientos y rotar insumos (primero en entrar, primero en salir)",
      "Mise en place completa según el par de producción",
      "!Lavaderos de manos con jabón, papel y desinfectante"]},
    {"tipo":"apertura","nombre":"Salón","icono":"table","tareas":[
      "Mesas y sillas limpias y montadas","Baños limpios y abastecidos",
      "Luces, música y climatización encendidas","Cartas y material de promoción vigentes"]},
    {"tipo":"apertura","nombre":"Caja","icono":"register","tareas":[
      "!Fondo de caja contado y registrado","POS y datáfono encendidos y con conexión",
      "Rollos de papel para tickets disponibles","Revisar reservas y pedidos de delivery del día"]},
    {"tipo":"apertura","nombre":"Personal y seguridad","icono":"shield","tareas":[
      "Equipo completo y con uniforme","Reunión de inicio: metas, sugeridos y faltantes del día",
      "!Extintores visibles y salidas de emergencia despejadas"]},
    {"tipo":"cierre","nombre":"Cocina","icono":"flame","tareas":[
      "!Guardar, rotular y fechar la producción sobrante","Registrar la merma del turno",
      "Limpiar y desinfectar superficies, plancha y campana","Anotar temperaturas finales de cámaras",
      "!Cerrar llaves de gas y apagar equipos"]},
    {"tipo":"cierre","nombre":"Salón","icono":"table","tareas":[
      "Mesas, sillas y pisos limpios","Baños limpios","Basura retirada y contenedores lavados"]},
    {"tipo":"cierre","nombre":"Caja","icono":"register","tareas":[
      "!Arqueo de caja y cuadre con el POS","!Efectivo en sobre y dentro de la caja fuerte",
      "Reporte de ventas impreso o enviado"]},
    {"tipo":"cierre","nombre":"Seguridad","icono":"shield","tareas":[
      "Luces, aire y música apagados","!Puertas y ventanas cerradas, alarma activada"]}
  ]';
begin
  insert into public.locales (nombre, moneda) values ('Mi restaurante', 'S/') returning id into v_local;

  insert into public.plantillas_meta (local_id, clave, nombre, unidad, direccion, objetivo, paso, icono, orden) values
    (v_local, 'ventas',   'Venta del turno',                    'money', 'up',   4500, 50, 'cash',    0),
    (v_local, 'tickets',  'Tickets atendidos',                  'count', 'up',    120,  1, 'receipt', 1),
    (v_local, 'despacho', 'Tiempo de despacho',                 'min',   'down',   12,  1, 'clock',   2),
    (v_local, 'sugeridos','Venta sugerida (postres y bebidas)', 'count', 'up',     40,  1, 'plus',    3),
    (v_local, 'merma',    'Merma registrada',                   'money', 'down',   80,  5, 'trash',   4),
    (v_local, 'encuesta', 'Clientes satisfechos (encuesta)',    'count', 'up',     20,  1, 'smile',   5);

  for g in select * from jsonb_array_elements(v_grupos) loop
    insert into public.checklist_grupos (local_id, tipo_checklist, nombre, icono, orden)
    values (v_local, g->>'tipo', g->>'nombre', g->>'icono', gi) returning id into v_g;
    gi := gi + 1; i := 0;
    for t in select * from jsonb_array_elements_text(g->'tareas') loop
      insert into public.checklist_tareas (grupo_id, texto, critica, orden)
      values (v_g, case when left(t,1) = '!' then substr(t,2) else t end, left(t,1) = '!', i);
      i := i + 1;
    end loop;
  end loop;

  perform public.abrir_turno(v_local, (select id from public.tipos_turno where nombre = 'Mañana'));
end $$;
