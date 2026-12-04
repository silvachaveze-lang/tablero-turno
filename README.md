# Tablero del turno

Tablero para tablets de restaurante: metas del turno, checklists de apertura y cierre con firma del encargado, novedades, historial de turnos y equipo. Los datos se guardan en una base de datos relacional en **Supabase** (PostgreSQL) y se sincronizan en tiempo real entre todas las tablets.

## Arquitectura

- `index.html`: la app completa (HTML + CSS + JS). Usa `@supabase/supabase-js` desde CDN.
- `build.sh`: build para Render. Copia la app a `public/` y genera `config.js` con las variables `SUPABASE_URL` y `SUPABASE_KEY`.
- `supabase/migrations/`: esquema y datos iniciales de la base.

## Modelo de datos

```mermaid
erDiagram
  locales ||--o{ empleados : tiene
  locales ||--o{ plantillas_meta : configura
  locales ||--o{ checklist_grupos : configura
  locales ||--o{ turnos : registra
  tipos_checklist ||--o{ checklist_grupos : clasifica
  tipos_checklist ||--o{ firmas_checklist : clasifica
  checklist_grupos ||--o{ checklist_tareas : contiene
  tipos_turno ||--o{ turnos : clasifica
  empleados |o--o{ turnos : lidera
  empleados |o--o{ firmas_checklist : firma
  turnos ||--o{ turno_metas : mide
  turnos ||--o{ turno_tareas : controla
  turnos ||--o{ firmas_checklist : cierra
  plantillas_meta ||--o{ turno_metas : origina
  checklist_tareas ||--o{ turno_tareas : origina
```

| Tabla | Para qué sirve |
|---|---|
| `tipos_turno` | Catálogo: Mañana, Tarde, Noche (con horario). |
| `tipos_checklist` | Catálogo: apertura, cierre. |
| `locales` | Restaurante o tienda; nombre y moneda. |
| `empleados` | Personas que lideran turnos (nombre único por local, rol, activo). |
| `plantillas_meta` | Metas configuradas: unidad, dirección (llegar / no pasar), objetivo, paso. `clave` marca ventas y tickets para los KPI. |
| `checklist_grupos` | Áreas de cada checklist (Cocina, Salón, Caja…). |
| `checklist_tareas` | Tareas plantilla; `critica` = obligatoria para firmar. |
| `turnos` | Cada turno trabajado; un solo turno abierto por local. |
| `turno_metas` | Avance de cada meta en el turno (guarda el objetivo vigente para el historial). |
| `turno_tareas` | Estado de cada tarea en el turno y hora en que se marcó. |
| `firmas_checklist` | Firma de apertura / cierre: quién, cuándo y cuántas tareas quedaron pendientes. |
| `bitacora` | Auditoría automática de todo INSERT / UPDATE / DELETE. |
| `v_turnos_resumen` | Vista con el resumen de cada turno para el historial. |

### Reglas que valida la base de datos

- No se puede firmar sin encargado ni con tareas críticas pendientes (`firmar_checklist`).
- No se pueden marcar tareas de un checklist firmado ni de un turno cerrado (trigger).
- No se puede cambiar el avance de metas de un turno cerrado (trigger).
- Solo puede haber un turno abierto por local (índice único parcial) y solo se eliminan turnos cerrados (RLS).
- Valores numéricos no negativos, textos no vacíos y con largo máximo (CHECK).
- Al eliminar una meta, tarea o área que ya tiene historia, se **archiva** en vez de borrarse, para no romper los turnos pasados.
- Nuevo turno (`abrir_turno`): cierra el actual y crea el nuevo con todas las metas y tareas en cero, en una sola transacción.

## Uso local

1. Copia `config.example.js` como `config.js` y pon tu URL y clave publicable de Supabase.
2. Abre `index.html` en el navegador (o sirve la carpeta con cualquier servidor estático).

## Despliegue en Render

Sitio estático con:
- Build command: `sh build.sh`
- Publish directory: `public`
- Variables de entorno: `SUPABASE_URL`, `SUPABASE_KEY` (clave publicable)

## Seguridad

La app se usa sin inicio de sesión desde las tablets del local, así que las políticas RLS permiten leer y escribir con la clave publicable. Cualquiera que tenga el enlace puede modificar los datos. Para producción, conviene agregar Supabase Auth y restringir las políticas a usuarios autenticados del local.
