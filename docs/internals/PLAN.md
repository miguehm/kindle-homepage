> **Archived development record.** This is the original phase plan and
> verification ledger, kept for historical context only. It is not user
> documentation: phase codes (`F0`–`F28`), device verification notes and dated
> ledgers describe how the plugin was built and tested in 2026. For current
> setup and behavior, see [README.md](../../README.md); for the quality gates,
> see [CONTRIBUTING.md](../../CONTRIBUTING.md).

# Plan de implementación — Kindle Home (plugin KOReader)

> Objetivo: plugin KOReader (`kindlehome.koplugin`) tipo “homepage” para Kindle (KUAL + KOReader) con reloj/fecha, estado del dispositivo, clima (Open-Meteo) y **Hacker News vía `hnmd`** (`https://hnmd.miguehm.com/top`); lectura en Markdown (persistencia `.md` + render HTML en crengine).  
> Fuente técnica base: investigación 2026-11-15 sobre KOReader v2026.07.1 en `/usr/lib/koreader`.  
> Este documento es el **contrato de implementación** (fases, dependencias, criterios, riesgos y registros). **No iniciar implementación** fuera de lo que la fase activa autorice.

## 1) Estado, alcance y convenciones

- **Estado del repo:** F0–F7 implementadas; **F8 (8.1–8.5) preparada**, **F9 (rediseño UI/fullscreen)**, **F10 (migración a artículos Markdown descargados)** y **F11 (dashboard nativo)** implementadas y **F12 (fallback de artículos con pager nativo)** implementadas en repo; **F13 (cierre MVP)** preparada en repo con versión `_meta.lua` **1.0.0** (`check_lua51`, `check_invariants`, `smoke_ui` con 9 smokes PASS; docs/`CHANGELOG.md`). **Hotfix 0.3.1** validado en Kindle PW5; F11 (dashboard nativo) validado en dispositivo; F13.8 retorna al dashboard al cerrar `ReaderUI`; `ui_force_article_fallback` se conserva como flag dev (decisión confirmada). **Matriz de verificación F13 en Kindle PW5 PASS (2026-11-16, confirmada por el usuario): MVP cerrado formalmente** (pager, retorno desde `ReaderUI`, UI/e-ink, descargas/errores, clima, digest, menús, rendimiento/seguridad e instalación limpia desde zip). `PLAN.md` §10 registrado; zip `kindlehome.koplugin-v1.0.0.zip`. **8.6 y 5.10 diferidos (post-MVP)**. **Fase 14 (mitigaciones post-MVP de `REVIEW.md`, release 2.0.0) cerrada** (F14.1–F14.5; gates PASS, 12 smokes; matriz en Kindle PW5 PASS confirmada por el usuario 2026-11-16). **Fase 15 (mitigaciones de los 2 nuevos ítems de `REVIEW.md`, release 2.1.0) F15.1–F15.3 cerrada** (gates PASS, 15 smokes; matriz en Kindle PW5 PASS confirmada por el usuario 2026-11-16). **F15.4 (selector nativo de carpeta + Reset) implementada en repo; pendiente verificación en Kindle.** **Fase 16 (rediseño `DESIGN.md`/`dashboard.png`, release 2.2.0) implementada en repo** (hero+clima combinado, Top Stories paginado, cabecera propia, nav fija, clima ampliado; gates PASS con 15 smokes y verificación de render con módulos reales de KOReader en Linux; primer intento en Kindle PW5 falló en `shell.lua:73` por un header sin `getSize`, corregido; segundo fallo por `handleEvent` en el glifo de batería también corregido; pendiente de re-verificación en dispositivo). **Fase 17 (dashboard a una sola pantalla, release 2.3.0) implementada en repo** con 4 filas por página, tiempo de refresco compacto en el header de Top Stories y scroll nativo solo como fallback medido; gates PASS, pendiente verificación en Kindle. **Fase 18 (anclaje superior-izquierda, dedup de avisos y degradación 4→3→2→1 antes del scroll, release 2.3.1) implementada en repo**; gates PASS, pendiente verificación en Kindle. **Fase 19 (release 2.4.0/2.4.1) y Fase 20 (2.5.0, superada) y Fase 21 (2.6.0) implementadas en repo**; gates PASS, verificación visual en Kindle pendiente. **Fase 22 (cabecera alineada al grid y paginador anclado al fondo de la tarjeta HN, release 2.7.0) implementada en repo**; gates PASS con 16 smokes; verificación visual en Kindle PW5 pendiente. **Fase 23 (memoria de página en sesión y filas configurables de Top Stories, release 2.8.0) cerrada**; gates PASS con 16 smokes; matriz en Kindle PW5 PASS confirmada por el usuario 2026-11-21. **Fase 24 (artículos Markdown-only con HTML efímero en caché, release 2.9.0) cerrada**; gates PASS con 16 smokes; matriz en Kindle PW5 PASS confirmada por el usuario 2026-11-21. **Fase 25 (imágenes Markdown como enlaces de texto alternativo, release 2.10.0) cerrada**; gates PASS con 16 smokes; matriz en Kindle PW5 PASS confirmada por el usuario 2026-11-21.
- **Tier de método:** `Standard` (mhproject) — `PLAN.md` + `AGENTS.md` + `README.md`, fases con dependencias, verificación por fase y registro de desviaciones/ledger.
- **Plataforma objetivo:** **Kindle con KOReader (e-ink)**. El plugin está enfocado a Kindle; **no** se orienta ni garantiza para KOReader en PC/desktop.
- **Entorno de desarrollo:** KOReader en Linux desktop puede usarse solo como entorno auxiliar de iteración rápida (sin ser objetivo). La referencia de comportamiento, UX y validación final es **Kindle real**.
- **Idioma UI (MVP):** inglés. Usar `_()` donde aplique; fallback manual permitido si no se compila `l10n`.
- **Rutas KOReader (referencia):**
  - Kindle (objetivo): `/mnt/us/koreader/plugins/kindlehome.koplugin/` (requiere reinicio de KOReader)
  - Desktop auxiliar (opcional, solo dev): `~/.config/koreader/plugins/kindlehome.koplugin/`
  - Settings: `<DataStorage:getSettingsDir()>/kindlehome.lua` (vía `LuaSettings`)
  - Cache: `<DataStorage:getDataDir()>/cache/kindlehome/`
- **Datos persistidos (default, visible al usuario):** `documents/KindleHome/` dentro del home de documentos de KOReader/Kindle.
  - Artículos HN: `documents/KindleHome/articles/hn/`
  - Link cards de fallback: `documents/KindleHome/articles/hn/<id>-<slug>-links.md` y `.md.html` (persistentes; el digest fue eliminado en 2.0.0)
  - Alternativa documentada (si se decide ocultar del explorador): `<DataDir>/news/kindlehome/` (configurable).
- **Lectura por defecto:** overlay `ScrollHtmlWidget` con retorno al dashboard. “Abrir en lector” (`ReaderUI:showReader`) es opcional y debe aislarse (no acoplar al flujo base).
- **Red:** solo bajo demanda o según política de refresh; siempre cache-first con fallback a caché válida/obsoleta + mensaje claro.
- **Soporte de contenido:** **solo Hacker News vía `hnmd`**. No hay soporte RSS/Atom en el MVP.

## 2) Decisiones cerradas y supuestos

### Cerradas (usuario)
- **HN vía `hnmd`**: `GET {base_url}/top` (default `https://hnmd.miguehm.com`).
- **Auth:** `Authorization: Bearer <hnmd_api_key>` configurable **desde menú UI y edición manual** de `settings/kindlehome.lua` (`hnmd_api_key`).
- **Manejo requerido:** `200`, `401`, `503 warming_up`, errores de red/JSON inválido.
- **Sin RSS/Atom:** retirado del alcance (2026-11-15).
- **Fase 14 (2026-11-16, post-MVP):** versión final **2.0.0** (eliminación de digest rompe la API de usuario); las link cards de fallback **se conservan** definitivamente, incluso cuando una descarga posterior tenga éxito; los enlaces HN/source van **solo en el documento** (`.md.html`), sin cambios en el dashboard nativo; se mantienen los 5 ítems de `REVIEW.md` como alcance de F14.
- **Fase 15 (2026-11-16, post-2.0.0):** versión **2.1.0** para los 2 nuevos ítems de `REVIEW.md`. La carpeta custom acepta **ruta absoluta arbitraria y anidada**, se configura desde el menú (opción visible) y **no migra** los archivos ya descargados: permanecen en su carpeta anterior y se re-descargan al abrirlos (decisiones confirmadas por el usuario). Vacía, el comportamiento de `storage_mode`/`documents_subdir` queda intacto. **F15.4:** el ajuste se elige con el selector nativo `PathChooser` de KOReader (sin entrada manual) y se añade una entrada **Reset** para volver a la ruta por defecto; ambas acciones comparten la validación/sanitización existente.

### Supuestos operativos
- `hnmd` expone `/v1/top` como índice **sin cuerpos** y `/v1/articles/{id}.md` por artículo (Bearer en ambos); `content_url` llega origin-absolute (`/v1/...`), `content_length` permite verificar la descarga y `content_status` (`ok|no_content|warming_up|error`) indica si hay cuerpo. `url` puede ser `null` (Ask HN).
- KOReader expone utilidades estándar: `socketutil`, `dkjson/json`, `LuaSettings`, `NetworkMgr`, `UIManager`, `ScrollHtmlWidget`, `util`, `datetime`, `DataStorage`.
- Se prioriza robustez en e-ink: HTML/CSS simple, timeouts cortos, límites de bytes, sin trabajos pesados bloqueantes.

### Fuera de alcance (MVP, salvo fase opcional)
- **RSS/Atom y feeds externos.**
- Extracción full-text avanzada de artículos externos (web) como comportamiento garantizado.
- Imágenes remotas embebidas/descargadas en artículos.
- Screensaver userpatch soportado oficialmente.
- Sincronización multi-dispositivo o cifrado de secretos.

## 3) Contratos transversales (obligatorios)

### 3.1 Configuración (`lib/config.lua`, `LuaSettings`)
- **Archivo:** `settings/kindlehome.lua`
- **Reglas:** defaults centralizados, getters/setters tipados, validación y saneamiento al cargar (valores fuera de rango → default), escritura explícita (`flush` cuando aplique).
- **Claves mínimas (MVP):**
  - General/UI: `refresh_on_open` (bool), `show_battery` (bool), `show_network` (bool)
  - Rutas: `storage_mode` (`documents|datadir`), `documents_subdir` (`KindleHome`)
  - Clima: `weather_enabled`, `weather_lat`, `weather_lon`, `weather_place_name`, `weather_ttl_minutes`
  - HN/hnmd: `hnmd_enabled`, `hnmd_base_url` (default `https://hnmd.miguehm.com/v1`; un host sin path recibe `/v1`), `hnmd_api_key`, `hnmd_max_items` (1–20), `hnmd_ttl_minutes`, `index_max_bytes` (32–256 KiB, default 128 KiB), `article_max_bytes` (16 KiB–1 MiB, default 512 KiB)
  - Red: `http_timeout_s`, `http_max_bytes` (JSON de clima/otros), `refresh_budget_s` (presupuesto total por actualización)
- **Seguridad:** `hnmd_api_key` se guarda en texto plano local (limitación KOReader). No loguear nunca; en UI mostrar enmascarada con opción de revelar/editar. Validar `hnmd_base_url` con esquema `https://` por defecto.

### 3.2 Rutas y persistencia (`lib/paths.lua`)
- Resolver rutas base desde config + `DataStorage` y crear directorios bajo demanda.
- Normalizar nombres/slug de archivos (evitar caracteres inválidos, colisiones por id/fecha/hash corto).
- Todas las escrituras de contenido/cache deben ser **atómicas** (tmp + rename) para evitar corrupción parcial.

### 3.3 Cache (`lib/cache.lua`)
- Ubicación: `<DataDir>/cache/kindlehome/*.json`
- Namespaces sugeridos: `weather.json`, `hnmd.json`, `dashboard_meta.json`
- **Envelope común:**
  - `schema_version` (int), `fetched_at` (epoch), `ttl_seconds` (int), `source` (string), `status` (`ok|stale|error`), `error` (opcional), `payload` (objeto)
- **Política:** cache-first al abrir; refresh si TTL vencido y hay red, o por acción explícita. Si fetch falla, conservar último payload válido y marcar `stale/error` con mensaje corto.
- **Recuperación:** JSON corrupto o `schema_version` incompatible → mover/ignorar archivo y regenerar (sin crashear).

### 3.4 HTTP (`lib/http.lua`) y red
- `Http.get`/`get_json` (pequeños JSON en RAM: `/v1/top`, clima) y `Http.get_to_file` (cuerpos de artículo: streaming a `.tmp`, `Content-Length` verificado, `os.rename` atómico, `.tmp` borrado en fallo) con `socketutil` timeouts, límites de bytes, `User-Agent` y resultado tipado `{ok,status,body|bytes,headers?,error_kind}`.
- **Error kinds mínimos:** `timeout`, `network`, `http_401`, `http_404`, `http_503`, `http_other`, `parse`, `too_large`, `incomplete`.
- Retries: solo para fallos transitorios de red/timeout (máx. 1 reintento corto) y **nunca** en bucle para `401`.
- Respetar presupuesto global de actualización (`refresh_budget_s`) y fetch secuencial por fuente para no congelar UI.

### 3.5 Logging y UX de errores (`lib/logger.lua` + UI)
- Log acotado y estructurado por módulo/evento (`http_fetch`, `cache_load`, `refresh_done`, etc.) sin secretos ni payloads sensibles.
- Usuario final: mensajes breves y accionables (“Offline, showing cached data”, “Invalid API key in Settings”, “hnmd server is starting, try again in a few minutes”).

### 3.6 Modelos de dominio normalizados (internos)
- `DashboardState`: hora (12/24 h), batería, red, clima, hn, errores/resumen de refresh, `refreshed_at`, `refreshed_stale`, timestamps.
- `WeatherView`: actual, min/max, viento, humedad, mañana (min/max + icono), código WMO+texto+icono, `place_name`, `observed_at/fetched_at`, `is_stale`.
- `DashboardViewModel` (F16): `hero` (reloj/meridiém/fecha corta/estado), `weather`, `hn` con `page/pages/page_size` y 5 filas visibles, `last_refreshed`, `nav`.
- `HnItemView` (índice, sin cuerpo): `id`, `rank`, `type`, `title`, `hn_url`, `url?`, `by`, `score`, `descendants`, `published_at`, `domain`, `content_status` (`ok|no_content|warming_up|error`), `content_error?`, `content_url`, `content_type`, `content_length`, `updated_at`.
- `ArticleDoc`: metadatos + `.md` descargado (canónico) + `.md.html` derivado + rutas de archivo.

## 4) Arquitectura objetivo (estructura de archivos)

> Estructura lógica objetivo del plugin (autocontenible para copiar a KOReader). Ajustes menores permitidos si se registra en desviaciones.

```text
repo/
  PLAN.md
  AGENTS.md
  README.md
  CHANGELOG.md                 # cuando exista primera entrega funcional
  LICENSE                      # si aplica

  kindlehome.koplugin/
    _meta.lua
    main.lua                   # bootstrap, menú, dispatcher, orquestación
    lib/
      config.lua
      paths.lua
      cache.lua
      http.lua
      logger.lua
      wmo.lua
      geocoding.lua
      weather.lua
      hnmd.lua
      dashboard_model.lua          # modelo de vista puro (sin KOReader)
      render/
        md_to_html.lua
    ui/
      dashboard.lua
      dashboard_body.lua           # cuerpo nativo + ScrollableContainer
      article_view.lua
      article_html_pager.lua       # fallback paginado nativo (sin ScrollHtmlWidget)
      menus.lua                # ajustes/configuración (incl. HN)
      actions.lua              # acciones internas y ruteo (fallback sin deep-links HTML)
    assets/                    # solo si hay recursos reales
```

**Notas de arquitectura**
- Separar `fetch/parse/normalize` de `render/persist` para testear lógica en desktop.
- `ui/actions.lua` centraliza acciones `refresh`, `open_hn`, `close`, con IDs estables (evitar depender exclusivamente de enlaces HTML clicables).

## 5) Flujo de implementación corregido (orden y dependencias)

**Secuencia recomendada (MVP):**
1. **Fase 0** — Scaffold y panel mínimo
2. **Fase 1** — Dashboard offline (estado local dispositivo)
3. **Fase 2** — Base transversal (config/paths/cache/http/logger) + contratos
4. **Fase 3** — Renderer, navegación y persistencia de lectura (prerrequisito compartido)
5. **Fase 4** — Clima (Open-Meteo + geocoding)
6. **Fase 5** — Hacker News vía `hnmd` (datos, caché, UI, lectura con markdown)
7. **Fase 6** — Digest y pulido de lectura
8. **Fase 7** — Ajustes completos, gestos y automatización
9. **Fase 8** — Endurecimiento, pruebas dispositivo y empaquetado

**Cambio clave:** se retira RSS/Atom; la lectura (overlay/persistencia/renderer/ruteo) se resuelve en **Fase 3** antes de integrar fuentes de contenido.

## 6) Fases detalladas (con dependencias y verificación)

### Fase 0 — Scaffold y panel mínimo (sin red)
**Depende de:** —
- [x] **0.1** Crear estructura base `kindlehome.koplugin/` (`lib/`, `ui/`, `lib/render/`) sin archivos basura.
- [x] **0.2** `_meta.lua`: `fullname`, `description` (EN, preparado para `_()`).
- [x] **0.3** `main.lua`: `WidgetContainer` (`name="kindlehome"`), registro en menú principal.
- [x] **0.4** Dispatcher: acción `kindlehome_show_dashboard` + handler `onKindlehomeShowDashboard`.
- [x] **0.5** `ui/dashboard.lua`: render HTML estático en `ScrollHtmlWidget` full-screen (acciones mínimas: Refresh stub, Close).
- [x] **0.6** Documentar en `README.md` (borrador) instalación dev/Kindle y reinicio requerido.

**Criterio de salida:** plugin carga, aparece en menú y abre/cierra dashboard sin errores en **Kindle (objetivo)**; smoke test en desktop auxiliar opcional.  
**Verificación (ledger):** en Kindle real (referencia) validar carga, abrir/cerrar 3 veces, ejecutar acción Dispatcher y revisar log sin stack traces; desktop solo como apoyo opcional.

### Fase 1 — Dashboard offline (hora, fecha, batería, red)
**Depende de:** Fase 0
- [x] **1.1** `lib/config.lua` inicial con defaults y `LuaSettings` (`settings/kindlehome.lua`).
- [x] **1.2** Encabezado con fecha/hora legible en inglés.
- [x] **1.3** Estado de batería (`getCapacity`, `isCharging`) con fallback seguro si no disponible (comportamiento de referencia en Kindle).
- [x] **1.4** Estado de red (`NetworkMgr:isConnected`) y SSID si es seguro/posible en Kindle; fallback seguro en otros entornos.
- [x] **1.5** Contrato de refresco de vista: función única `refresh()` que reconstruye estado/HTML y reemplaza/reabre widget de forma controlada (documentar comportamiento de scroll).
- [x] **1.6** `lib/logger.lua` básico (niveles/eventos) sin datos sensibles.

**Criterio de salida:** dashboard muestra datos locales y se refresca sin crashear en **Kindle (objetivo)**.  
**Verificación:** en Kindle real, cambiar WiFi/energía cuando aplique, refrescar manualmente y confirmar actualización visible; desktop auxiliar opcional solo para iteración rápida. *(Implementación en repo completada; verificación en dispositivo pendiente.)*

### Fase 2 — Base transversal (config/paths/cache/http) y contratos
**Depende de:** Fase 1 *(gate: verificación F1 en Kindle real y ledger pendientes)*
- [x] **2.1** `lib/paths.lua`: resolución de rutas base, creación de directorios y helpers de nombres seguros.
- [x] **2.2** `lib/http.lua`: GET con timeout, límite de bytes, UA, parse JSON opcional y errores tipados.
- [x] **2.3** `lib/cache.lua`: envelope versionado, TTL, lectura tolerante, escritura atómica, recuperación ante corrupción.
- [x] **2.4** Ampliar `config.lua`: validación/saneamiento de claves, defaults completos MVP, helpers para TTL/presupuestos.
- [x] **2.5** Política común de refresh: cache-first, stale fallback, presupuesto por ciclo y protección contra reentrada (`lib/refresh.lua`).
- [x] **2.6** `AGENTS.md` (borrador): invariantes (timeouts/límites obligatorios, no loguear `hnmd_api_key`, rutas canónicas, no dead code).

> **Nota (2026-11-15):** módulos transversales implementados en repo; verificación de casos F2 y cierre formal pendientes de registrar en ledger (desktop auxiliar para simulación + Kindle cuando aplique). No avanzar a F3 sin cumplir gate de F1.

**Criterio de salida:** módulos transversales reutilizables con manejo de error/corrupción definido.  
**Verificación:** simular timeout, HTTP error, JSON inválido y caché corrupta (archivo truncado) sin crash.

### Fase 3 — Renderer, navegación y persistencia de lectura (prerrequisito)
**Depende de:** Fase 2 *(gate F1 en Kindle y verificación/cierre formal F2 siguen pendientes en ledger; implementación F3 avanzada en repo sin cerrar gates previos)*
- [x] **3.1** `lib/render/md_to_html.lua`: conversor MD simple → HTML seguro (escape, h1–h3, p, ul/ol/li, a, strong/em, code/pre, hr) + CSS inline e-ink.
- [x] **3.2** `ui/article_view.lua`: overlay de lectura reutilizable desde MD/HTML generado; cabecera de metadatos y cierre a dashboard.
- [x] **3.3** Persistencia de artículos: guardar `.md` y `.html` con metadatos mínimos (frontmatter o bloque inicial) en rutas canónicas.
- [x] **3.4** `ui/actions.lua`: ruteo de acciones internas (`open_hn:<id>`, `open_digest:<date>`), con **fallback sin deep-links HTML** (lista/botones Lua) si el widget no expone taps navegables.
- [x] **3.5** Contrato de “abrir en lector” (opcional, desactivado por defecto): wrapper aislado a `ReaderUI:showReader` con nota de comportamiento de retorno.
- [x] **3.6** Plantilla base de errores/estados vacíos en lectura (“content unavailable”, “no markdown”, “corrupted file”).

> **Nota (2026-11-15):** base F3 implementada en repo (`lib/render/md_to_html.lua`, `lib/article_store.lua`, `ui/article_view.lua`, `ui/actions.lua`, wiring en `main.lua`/`ui/dashboard.lua`, config `open_in_reader_enabled` default off). Dashboard incluye acción interna de prueba para persistir/abrir artículo (MD→HTML) y retorno por rutas Lua estables. **Verificación en runtime KOReader/Kindle y cierre formal pendientes**; gates F1/F2 previos permanecen abiertos.

**Criterio de salida:** se puede renderizar y abrir un artículo de prueba persistido (MD→HTML) y volver al dashboard por ruta interna estable.  
**Verificación:** abrir/cerrar artículos de prueba, validar escape HTML, enlaces/encabezados básicos y fallback de navegación. *(pendiente ejecución/registro en dispositivo o entorno KOReader auxiliar)*

### Fase 4 — Clima (Open-Meteo + geocoding)
**Depende de:** Fases 2, 3 (para render/UI común) y 1 *(gates F1/F2 verificación y runtime F3 siguen pendientes en ledger; implementación F4 avanzada en repo sin cerrar gates previos)*
- [x] **4.1** Config UI/campos: lat/lon manual y nombre de lugar (mínimo F4 vía `ui/menus.lua`: búsqueda lugar, lat/lon, limpiar, toggle; config ya saneada en `lib/config.lua`).
- [x] **4.2** `lib/wmo.lua`: mapa WMO → texto EN.
- [x] **4.3** `lib/geocoding.lua`: búsqueda por nombre → lat/lon/place (Open-Meteo geocoding API, errores tipados vía `lib/http.lua`).
- [x] **4.4** `lib/weather.lua`: fetch forecast Open-Meteo, normalización `WeatherView`, guardado en `cache/weather.json` vía `lib/cache.lua`/`lib/weather_state.lua` + `lib/refresh.lua`.
- [x] **4.5** Integración en dashboard: actual + min/max; stale/cache timestamp; estado “configure location”.
- [x] **4.6** UX sin red: prompt “turn on WiFi and refresh” (`NetworkMgr:promptWifiOn`/fallback `runWhenOnline` cuando disponible) con callback y fallback a caché; refresh cache-first con presupuesto/reentrada.

> **Nota (2026-11-15):** base F4 implementada en repo (`lib/wmo.lua`, `lib/geocoding.lua`, `lib/weather.lua`, `lib/weather_state.lua`, `ui/menus.lua`, integración en `main.lua`/`ui/dashboard.lua`/`ui/actions.lua` refresh flow). **Verificación runtime KOReader/Kindle y cierre formal pendientes**; gates F1/F2/F3 previos permanecen abiertos.

**Criterio de salida:** clima funciona online, degrada correctamente offline y respeta TTL/cache. *(implementación en repo; pendiente validación en dispositivo/entorno KOReader)*  
**Verificación:** con/sin ubicación, con/sin red, caché vigente y expirada. *(pendiente ejecución/registro)*

### Fase 5 — Hacker News vía `hnmd`
**Depende de:** Fases 2, 3, 4 (integración visual en dashboard)
- [x] **5.1** Extender/confirmar config: `hnmd_enabled`, `hnmd_base_url` (default `https://hnmd.miguehm.com`), `hnmd_api_key`, `hnmd_max_items`, `hnmd_ttl_minutes`.
- [x] **5.2** UI ajustes HN: editar base URL, API key (enmascarada), max items, toggle; documentar edición manual en `settings/kindlehome.lua`.
- [x] **5.3** `lib/hnmd.lua`: GET `{base}/top` con `Authorization: Bearer` si aplica, parse/validación de respuesta (`generated_at,next_refresh_at,refresh_interval,count,items,last_refresh_error?`).
- [x] **5.4** Normalizar `NewsItem` → `HnItemView` y limitar por `hnmd_max_items` (orden `rank`).
- [x] **5.5** Cache `cache/hnmd.json`: snapshot + estado fetch, TTL configurable, stale fallback.
- [x] **5.6** Manejo HTTP/estado:
  - `200`: render + cache ok.
  - `503 warming_up`: mensaje y uso de caché si existe.
  - `401`: banner accionable a Settings, sin reintentos automáticos.
  - red/timeout/parse/otros: mensaje breve + caché si existe.
- [x] **5.7** Dashboard sección HN: lista con rank, título, score/comentarios/autor/dominio; marcar `status!=ok` o markdown vacío.
- [x] **5.8** Lectura de artículo HN: usar `article_view` + `md_to_html` con markdown del servidor; guardar `.md/.html` en `articles/hn/`.
- [x] **5.9** Caso `url == null` (Ask HN): no intentar fetch externo; mostrar solo contenido `hnmd`.
- [ ] **5.10** (Opcional MVP+) abrir URL externa en overlay con descarga limitada/timeout y error claro; si se pospone, documentar como no soportado.

> **Nota (2026-11-15):** base F5 implementada en repo (`lib/hnmd.lua`, `lib/hnmd_state.lua`, ajustes en `lib/config.lua`/`ui/menus.lua`/`ui/actions.lua`/`ui/dashboard.lua`/`main.lua`, docs README). Cache-first/stale vía `lib/cache.lua`/`lib/refresh.lua`, HTTP vía `lib/http.lua` (Bearer opcional, sin retry en 401), navegación por acciones Lua `open_hn:<id>` con fallback, persistencia `.md/.html` en `articles/hn/`. 5.10 (URL externa) queda pospuesto/documentado como no soportado. **Verificación runtime KOReader/Kindle y cierre formal pendientes**; gates F1–F4 previos permanecen abiertos.

**Criterio de salida:** HN lista y abre artículos `markdown` desde `hnmd` con cache y manejo correcto de `401/503`.  
**Verificación:** 200, 401, 503 warming_up, sin red con caché, item `status:error`/sin markdown, Ask HN (`url=null`). *(implementación en repo; pendiente validación en dispositivo/entorno KOReader)*

> **Actualizado (2026-11-16):** el contrato real de `hnmd` ya no entrega cuerpos en `/top`; 5.3/5.7/5.8 quedan sustituidos por el índice + descarga de `/v1/articles/{id}.md` de la **Fase 10**. Los chequeos de estado se leen ahora de `content_status`.

### Fase 6 — Digest y pulido de lectura
**Depende de:** Fases 4, 5 *(gates F1–F5 verificación runtime/ledger siguen pendientes; implementación F6 avanzada en repo sin cerrar gates previos)*
- [x] **6.1** `lib/digest.lua`: modelo de portada diaria (hora, clima, top HN) + render MD/HTML.
- [x] **6.2** Persistir `digest/YYYY-MM-DD.md/.html` y exponer “Open latest digest”.
- [x] **6.3** Unificar estilos HTML/CSS para MuPDF (simple, legible en e-ink) entre dashboard/artículos/digest.
- [x] **6.4** Mejoras de lectura: metadatos consistentes, estados vacíos, navegación de retorno predecible.
- [x] **6.5** (Opcional) acción “Abrir en lector” para archivos generados, detrás de flag/config.

> **Nota (2026-11-15):** base F6 implementada en repo (`lib/digest.lua`, ajustes en `lib/article_store.lua`/`ui/dashboard.lua`/`main.lua`, reutiliza `lib/render/md_to_html.lua`, `ui/article_view.lua`, `lib/paths.lua`). Generación/apertura desde estado cache-first (parciales soportados), persistencia atómica `digest/YYYY-MM-DD.md/.html`, acciones Lua `generate_digest`/`open_digest:<date|latest>` y retorno a dashboard. “Abrir en lector” disponible solo con flag/config existente y `html_path` (aislado, default off). **Verificación runtime KOReader/Kindle y cierre formal pendientes**; gates F1–F5 previos permanecen abiertos.

**Criterio de salida:** digest diario generado/abrible y lectura consistente entre fuentes disponibles. *(implementación en repo; pendiente validación en dispositivo/entorno KOReader)*  
**Verificación:** generar digest con datos parciales (p.ej. solo clima o solo HN), reabrir, revisar render. *(pendiente ejecución/registro)*

### Fase 7 — Ajustes completos, gestos y automatización
**Depende de:** Fases 4–6
- [x] **7.1** Menú de ajustes completo: clima, HN, rutas, TTLs, refresh policy, toggles de secciones.
- [x] **7.2** Dispatcher/documentación para gesto y Profiles (abrir al inicio / al despertar) con comportamiento seguro.
- [x] **7.3** Política de refresh al abrir: cache-first + refresco condicionado por TTL/red/presupuesto; indicador de progreso breve.
- [x] **7.4** Centralizar mensajes de error/estado en UI (sin stack traces, sin secretos).
- [x] **7.5** Endurecer límites: tamaño máximo de payload, número de items por ciclo, timeout global de actualización.

> **Nota (2026-11-15):** base F7 implementada en repo (`ui/menus.lua` completo, `ui/messages.lua`, ajustes en `main.lua`/`ui/dashboard.lua`/`lib/config.lua`/`lib/refresh.lua`/clientes HTTP y docs). Dispatcher seguro/idempotente y refresh cache-first condicionado con reentrada/progreso; límites y mensajes centralizados reforzados. **Verificación runtime KOReader/Kindle y cierre formal pendientes**; gates F1–F6 previos permanecen abiertos.

**Criterio de salida:** flujo diario completo (abrir panel → ver estado → refrescar → leer) usable y predecible. *(implementación en repo; pendiente validación en dispositivo/entorno KOReader)*  
**Verificación:** apertura automática/manual, offline/online, cancelación lógica por presupuesto (si aplica), reentrada de refresh. *(pendiente ejecución/registro)*

### Fase 8 — Endurecimiento, validación en dispositivo y empaquetado
**Depende de:** Fase 7
- [x] **8.1** Matriz de pruebas preparada (checklist desktop auxiliar + Kindle real) y smoke estático registrado en §10; **ejecución en Kindle real pendiente** (sin WiFi, WiFi inestable, 401/503/parse/too_large, lat/lon inválida, caché corrupta, settings incompletos, gates F1–F7).
- [x] **8.2** Revisión de budgets/TTLs/defaults realizada (sin cambios por falta de evidencia de dispositivo); **medición/performance en Kindle pendiente** y ajuste condicionado a evidencia.
- [x] **8.3** Revisión de seguridad/privacidad en repo completada: enmascarado de key en UI, sin logs de secretos/Authorization/payloads (auditoría), contratos de almacenamiento local/atomic writes documentados; **validación runtime en Kindle pendiente**.
- [x] **8.4** Documentación actualizada: `README.md`, `CHANGELOG.md`, troubleshooting, configuración `hnmd_api_key` (UI y archivo), rutas de datos y checklist de release.
- [x] **8.5** Empaquetado preparado en repo: versión `0.1.2` en `_meta.lua`, checklist de release documentado y zip instalable `kindlehome.koplugin-v0.1.2.zip` generado (sin directorios vacíos); **smoke de instalación desde zip en Kindle pendiente**. (v0.1.0 no cargaba y v0.1.1 crasheaba al primer gesto: ver §9/§10.)
- [ ] **8.6** (Opcional, diferido post-MVP) fallback HN alternativo, i18n completa, userpatch/screensaver experimental. **No implementar en MVP**; registrar seguimiento.

> **Nota (2026-11-15):** 8.1–8.5 completadas a nivel repo/preparación (artefactos, docs, checks estáticos). **Cierre formal de F8/MVP bloqueado hasta verificación en Kindle real** (matriz, performance, instalación desde zip) y registro en §10. 8.6 diferido por decisión de alcance.
> **Nota (2026-11-15, revisión 0.1.1):** la verificación en Kindle reveló que el `PASS` estático previo era inválido para el runtime real (Lua 5.3 en `lib/paths.lua` y registro de menús con `require` inexistente). Ambos defectos corregidos; el gate `scripts/check_lua51.sh` pasa a ser obligatorio antes de cualquier release.

**Criterio de salida:** MVP instalable, documentado y validado en dispositivo objetivo con fallos comunes controlados. *(repo preparado; validación Kindle pendiente)*  
**Verificación:** ejecución completa de matriz de pruebas y registro en ledger. *(pendiente en dispositivo)

### Fase 9 — Rediseño de UI para e-ink (PaperWhite 5), pantalla completa y salida clara
**Depende de:** Fase 8 (base estable 0.1.2)

- [x] **9.0** Tokens de UI y configuración: `lib/render/theme.lua` (`ui_font_scale` 0.85–1.6, tamaños nativos, CSS dashboard em-only) y nuevos defaults saneados en `lib/config.lua` (`ui_font_scale=1.0`, `ui_fullscreen=true`, `ui_show_test_article=false`).
- [x] **9.1** CSS relativo (em) en `lib/render/md_to_html.lua` y dashboard: el tamaño real lo gobierna `default_font_size = Screen:scaleBySize(26 * ui_scale)`; se eliminan `font-size:<n>px` (causa raíz de texto ilegible en 300 ppi).
- [x] **9.2** Dashboard HTML (`lib/render/dashboard_html.lua`): reloj/fecha como hero, una sola lista HN (sin duplicado “Actions”), títulos completos, metadatos, tiempos relativos, tarjetas con borde (sin grises que ghostean) y enlaces `kh:*` solo para leer.
- [x] **9.3** Shell nativo (`ui/shell.lua`) + barra de acciones (`ui/widget/action_bar.lua`): `covers_fullscreen`, refresco `full` al abrir/cerrar, TitleBar con icono de salida siempre visible, botones icono+etiqueta (target ≈ 58 dp), Back key y swipe-down en cabecera.
- [x] **9.4** Lector de artículo/digest sobre el mismo shell: cabecera con Back, pie con Reader (si está habilitado)/Close, sin navegación al final del HTML; retorno predecible al dashboard.
- [x] **9.5** Menú **Interface** (tamaño de texto S/M/L/XL, fullscreen, enlace de artículo de prueba) con refresco del dashboard abierto.
- [x] **9.6** Gates/smoke: `scripts/smoke/shell.lua` y `scripts/smoke/action_bar.lua` añadidos a `scripts/smoke_ui.sh`; dashboard/article smoke actualizados a shell + acciones nativas y validación de `covers_fullscreen`, alturas y callbacks.
- [x] **9.7** Docs/versionado: `README.md`, `CHANGELOG.md`, `_meta.lua` v0.2.0 y zip `kindlehome.koplugin-v0.2.0.zip`.
- [x] **9.8** Verificación en Kindle PW5: capturas baseline (retrato/apaisado), legibilidad a distancia, targets, salida por icono/Back/swipe, fullscreen sin ghosting, rotación y refresco; registrar PASS/FAIL en §10. *(PASS usuario 2026-11-16)*

> **Nota (2026-11-15):** F9 implementada en repo con arquitectura híbrida (nativo + HTML). Decisiones: pantalla completa con `covers_fullscreen` y refresco completo al abrir/cerrar; salida redundante (icono, botón Exit, Back, swipe-down en cabecera); UI en inglés; iconos MDLight (sin unicode en HTML, por sustitución de fuentes poco fiable en MuPDF). El CSS usa solo unidades relativas para tipografía. **Validación visual/ergonómica en dispositivo PASS (9.8, 2026-11-16).**

**Criterio de salida:** dashboard legible y operable en PW5 en retrato/apaisado, con salida siempre visible y sin artefactos e-ink. *(verificación 9.8 PASS en PW5, 2026-11-16)*
**Verificación:** matriz F9 en Kindle + `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh`. *(estático PASS; dispositivo PASS)*

### Fase 10 — Artículos Markdown descargados desde `hnmd` (lectura nativa, sin overlay)
**Depende de:** Fases 5, 9 (contrato `hnmd` validado con datos reales el 2026-11-16)

- [x] **10.1** `lib/config.lua`: `hnmd_base_url` default `https://hnmd.miguehm.com/v1` (host desnudo → `/v1`), `index_max_bytes=131072`, `article_max_bytes=524288` con clamps; retirado `open_in_reader_enabled`.
- [x] **10.2** `lib/http.lua`: `Http.get_to_file` (sink a archivo, `too_large` por contador, `incomplete` por `Content-Length`, `.tmp` borrado en fallo, retry solo transitorio) y `http_404`.
- [x] **10.3** `lib/hnmd.lua`: `fetch_index` (valida `schema_version==1`, normaliza `content_status`/`content_url`/`content_length`, ordena por rank) y `download_article` (resuelve `content_url` contra el origen, rechaza cross-origin y base no-https, verifica longitud declarada).
- [x] **10.4** `lib/paths.lua`: `article_md_path` (`<id>-<slug>.md`) y `article_html_path` (`<md>.html`).
- [x] **10.5** `lib/article_store.lua`: `is_local`, `ensure_local` (descarga solo si falta/vacío; promoción atómica `os.rename`) y `render_derived` (regenera si `mtime(html) < mtime(md)`; strip de frontmatter propio).
- [x] **10.6** `ui/dashboard.lua`: tap → `ensure_local` con aviso breve, apertura vía `article_view`/`ReaderUI`; estados `no_content`/`warming_up`/`http_404` con mensaje corto; fallback a overlay con Markdown crudo si el render falla.
- [x] **10.7** `ui/article_view.lua`/`ui/messages.lua`: retirado flag/acción `kh:reader` y añadidos `http_404`, `incomplete`, `no_content`, `warming_up`, `offline_no_local`, `downloading`.
- [x] **10.8** Render: `h4`–`h6`, `blockquote`, imágenes → alt (sin cargas remotas), `<!DOCTYPE html>`/`<title>`; `Cache.SCHEMA_VERSION=2`.
- [x] **10.9** Gates/smokes: `article_download.lua`, `md_render.lua`, `hnmd_url.lua`, `http_stream.lua`; invariantes nuevos (descarga vía `get_to_file`, `ui/` sin HTTP ni borrados, `os.remove/rename` solo sobre `.tmp`); `PLAN`/`AGENTS`/`README`/`CHANGELOG` y `_meta.lua` 0.3.0.
- [x] **10.10** Verificación en Kindle PW5: descarga real de `50517488` (7938 B) y `50516473` (72644 B), apertura en `ReaderUI` con progreso/anotaciones, segundo tap sin re-descarga, 404/offline con copia local intacta, `.tmp` sin residuos; registrar en §10. *(PASS usuario 2026-11-16)*

> **Nota (2026-11-16):** contrato validado contra el backend real (`/v1/top` índice, `HEAD`/`GET /v1/articles/{id}.md`, `schema_version:1`, `content_status`, `content_length`, 401 con `WWW-Authenticate`). `content_url` es **origin-absolute** (`/v1/...`): se resuelve contra `https://host` para no producir `/v1/v1/...`. KOReader v2026.07 registra `md` como `text/plain` (crengine lo muestra crudo), por eso el `.md.html` derivado es el que abre el lector nativo; el `.md` queda como copia canónica. Al salir del lector se vuelve al dashboard (F13.8, validado en dispositivo 2026-11-16).

**Criterio de salida:** cada artículo HN se lee en `ReaderUI` desde un `.md` local duradero, sin overlay como flujo principal y sin re-descargas innecesarias. *(verificación 10.10 PASS en PW5, 2026-11-16)*
**Verificación:** datos reales, `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh`, Kindle PW5.

### Fase 11 — Dashboard con interfaz nativa
**Depende de:** Fases 9; hotfix de repintado 0.3.1 (causa raíz del scroll)

- [x] **11.1** `lib/dashboard_model.lua`: modelo puro `state → hero/status/hint/weather/hn/digest/footer`, con `fmt_temp`/`fmt_relative`/meta HN portados; digest sin enlace.
- [x] **11.2** `ui/dashboard_body.lua`: `ScrollableContainer` + widgets nativos; ancho interior `width - getScrollbarWidth()`, filas HN táctiles (`InputContainer` con `range = Geom`), tarjetas con borde/blanco y separadores; sin HTML/CSS.
- [x] **11.3** `ui/dashboard.lua`: usa modelo+builder, mantiene `handle_link`/`Actions`/`ActionBar`/`TitleBar`; scroll **reset** en cada rebuild.
- [x] **11.4** `ui/shell.lua`: `cropping_widget` cuando el cuerpo expone `getCropRegion`.
- [x] **11.5** Borrado `lib/render/dashboard_html.lua` y `Theme.dashboard_css`; invariantes/smokes reescritos; `_meta.lua` 0.4.0.
- [x] **11.6** Verificación en Kindle PW5: pan/flick con 10 ítems, taps, clima, digest sin enlace, rotación, S–XL, sin ghosting y `crash.log` limpio. *(PASS usuario 2026-11-16)*

**Criterio de salida:** el dashboard se desplaza con pan y flick, las filas abren artículos por la ruta estable y no queda código HTML del dashboard. **Verificación:** gates + smoke + dispositivo *(repo PASS; 11.6 validada en Kindle PW5 el 2026-11-16: panic/flick/taps/rotación OK)*.

### Fase 12 — Fallback de artículos con paginación nativa
**Depende de:** Fases 10, 11; descartada la altura natural por memoria (72 KB → 99 páginas a 1400 px, ~166 MB de bitmap)

- [x] **12.1** `ui/article_html_pager.lua`: `HtmlBoxWidget` a viewport + `VerticalScrollBar`, swipe/tap/pan-release/PgFwd/PgBack, `setDirty(show_parent)`.
- [x] **12.2** `ui/article_view.lua`: usa el pager en el fallback; `ReaderUI` sigue prioritario; `on_link` conserva `kh:back/dashboard/close`.
- [x] **12.3** Config dev-only `ui_force_article_fallback` para ejercitar el pager en dispositivo.
- [x] **12.4** Prohibido `ScrollHtmlWidget` en todo el plugin; invariantes/smokes actualizados; `_meta.lua` 0.4.1.
- [x] **12.5** Verificación en Kindle: artículo normal sigue en `ReaderUI`; con flag dev, swipe/pan/tap/barra cambian de página y Back/Close funcionan; sin errores en `crash.log`. *(PASS usuario 2026-11-16)*

**Criterio de salida:** el fallback de artículos se desplaza con gestos nativos y no queda `ScrollHtmlWidget` en el plugin. **Verificación:** gates + smoke + dispositivo *(repo PASS; 12.5 PASS en PW5, 2026-11-16)*.

### Fase 13 — Cierre MVP: verificación en Kindle y release 1.0.0
**Depende de:** Fases 10–12; decisiones confirmadas: versión final 1.0.0, flag `ui_force_article_fallback` conservado, retorno desde `ReaderUI` incluido.

- [x] **13.1** Artefacto de release: `_meta.lua` 1.0.0, `CHANGELOG.md`, gates y zip `kindlehome.koplugin-v1.0.0.zip` preparados (instalación limpia en device pendiente).
- [x] **13.8** Retorno desde `ReaderUI` al dashboard: el shell permanece bajo el lector; `ArticleView:will_open_in_reader`/`on_fallback` y `main.lua` (`open_digest`) ajustados; smoke cubre apertura, fallo y fallback.
- [x] **13.2** F12.5 en Kindle: artículo normal en `ReaderUI`; con flag dev, swipe/tap/pan/barra y Back/Close en el pager; restaurar flag. *(PASS usuario 2026-11-16)*
- [x] **13.3** F9/11 en Kindle: UI/e-ink, retrato/apaisado, S–XL, salida, ghosting y `crash.log` (11.6 y 9.8 PASS). *(PASS usuario 2026-11-16)*
- [x] **13.4** F10/F2/F5 en Kindle: descargas reales, 404/offline/401/503/timeout, caché corrupta, `too_large`, budget, sin secretos en logs. *(PASS usuario 2026-11-16)*
- [x] **13.5** F4/F6/F7 en Kindle: clima, digest y menús/Dispatcher/Profile/`refresh_on_open`. *(PASS usuario 2026-11-16)*
- [x] **13.6** Rendimiento y seguridad en Kindle (8.2/8.3): memoria, watchdog, límites y auditoría de logs. *(PASS usuario 2026-11-16)*
- [x] **13.7** Registro en §10 y cierre: marcar checkboxes, cerrar decisiones abiertas, verificar zip limpio y repetir gates sobre el artefacto final. *(PASS 2026-11-16)*

**Criterio de salida:** matriz F1–F12 ejecutada con PASS o desviación justificada, `crash.log` limpio e instalación desde zip verificada; docs y versión 1.0.0 coherentes. **Verificación:** repo PASS; dispositivo PASS en Kindle PW5 (2026-11-16, confirmado por el usuario); MVP cerrado.

### Fase 14 — Mitigaciones post-MVP de `REVIEW.md` (release 2.0.0)
**Depende de:** Fase 13 (MVP cerrado). **Orden de ejecución:** 14.1 → 14.2 → 14.4 → 14.3 → 14.5 (14.3 depende de 14.4). **Estado:** **cerrada** (release 2.0.0; repo + Kindle PASS). **Alcance:** los 5 ítems de `REVIEW.md`; decisiones cerradas en §2.

- [x] **14.1** Crashes de menús y clima persistente. (a) `ui/menus.lua:40-77`: construir la fila de botones de forma condicional —`Cancel`, `opts.extra_button` solo si existe, `Save`— sin huecos `nil` en `buttons[1]` (causa del crash: `buttontable.lua:64,82` dereferencia `row[j]`, y `inputdialog.lua:266-268` pasa los botones sin filtrar). Afecta a Weather (`edit_weather_place`/`edit_weather_latlon`/`edit_int` TTL, `menus.lua:79-127,163-175,221-242`) y a Paths and storage → Documents subdir (`menus.lua:177-187,413-417`). (b) `ui/menus.lua:151-158`: capturar el upvalue `dialog` en el botón Clear del API key; `ButtonTable` invoca `callback()` sin argumentos y `UIManager:close(nil)` es no-op (`uimanager.lua:215-219`), por lo que hoy el diálogo queda abierto (no es crash). (c) `lib/config.lua:24-25,154-162,182-190`: allowlist explícita de claves opcionales (`weather_lat`, `weather_lon`) en `set` y carga desde `LuaSettings` en `load`; hoy `DEFAULTS[key] == nil` las rechaza y `Weather.has_location` (`lib/weather.lua:48-58`) siempre da `false`, así que el clima nunca se consulta aunque la UI diga “saved”. (d) Smokes nuevos `scripts/smoke/menus.lua` (stub de `ButtonTable` que reproduzca `#row`/`row[j].width` y ejerza todos los editores y el Clear) y `scripts/smoke/config.lua` (set/get/clear/reload de coordenadas), registrados en `scripts/smoke_ui.sh:21`. (e) Verificación PW5: submenú Weather (search/coords/TTL) y Documents subdir, guardar y reiniciar KOReader, `crash.log` sin tracebacks y coordenadas persistentes.

- [x] **14.2** Eliminación total de digest. Borrar `lib/digest.lua` y sus referencias: `main.lua:14,115-126,160-190`; `ui/dashboard.lua:12,192-196,206,209,219,430-437,482-488`; `lib/dashboard_model.lua:112-120,130`; `ui/dashboard_body.lua:169-183,223`; `lib/config.lua:14,104`; `lib/paths.lua:157-159`; `lib/article_store.lua:48-63`; `ui/menus.lua:308-313,427`. Sin tocar `lib/refresh.lua`, `lib/cache.lua`, `ui/actions.lua`, `ui/messages.lua`, `ui/shell.lua` (sin refs). No borrar los `.md/.html` de digest ya generados en el dispositivo. Actualizar smokes `scripts/smoke/dashboard.lua:48,51,74-76,82,84,295,304` y `scripts/smoke/action_bar.lua:87,98,105-107` (3→2 botones; etiquetas finales Refresh/Exit). Docs: `README.md:52,56,57,61` y entrada nueva en `CHANGELOG.md`; **no reescribir** secciones históricas de `PLAN.md`/`CHANGELOG.md`, solo añadir F14 y su registro. `check_invariants.sh`/`check_lua51.sh` no requieren cambios (sin refs a digest).

- [x] **14.4** Enlaces reales en el documento (dashboard sin cambios). `lib/render/md_to_html.lua:191-207`: `meta_html` debe emitir filas “HN” y “Article URL”/“Source URL” como `<a href>` usando `sanitize_href` (`:41-49`) y `escape_html` para etiquetas; no reutilizar “Source” (`meta.source="hnmd"`, `:200`). El dashboard sigue sin mostrar URLs (`hn_meta_line`, `lib/dashboard_model.lua:34-45`). En la link card construir los anchors directamente en HTML (no depender del regex Markdown `%[(.-)%]%((.-)%)`, que rompe URLs con `)`). Migración: `lib/article_store.lua:161-163` omite regenerar si el `.html` es más nuevo que el `.md`; añadir marca de esquema de render (p. ej. comentario `<!--kh-meta-v2-->`) y forzar regeneración si falta, para que artículos ya descargados muestren los enlaces. El CSS ya subraya `a` (`:24`) y ReaderUI ofrece Copiar/QR/Abrir en navegador. Opcional: en el pager fallback, copiar `http(s)` al portapapeles en vez de loguear `unknown_link` (`ui/article_view.lua:87`).

- [x] **14.3** Link card persistente al fallar la descarga. `lib/paths.lua`: nuevo `Paths:article_link_path(item)` → `<content root>/articles/hn/<id>-<slug>-links.md` (con `.md.html` derivado vía `article_html_path`), distinto del canónico para no alterar `is_local` ni el comportamiento cache-first. `lib/article_store.lua`: extender `save` con `md_path`/`html_path` explícitos (o añadir `save_at`) y escribir con `Paths:atomic_write` + `MdToHtml.document`; **no** usar `paths_for`/`safe_filename` (`:55-67`), que generan otro esquema de nombres. Contenido: título, `hn_url` (si está vacío, derivar `https://news.ycombinator.com/item?id=<id>`), `url` (o “Ask HN — no source URL”), `content_status`/`content_error` de la API (`lib/hnmd.lua:98-107`) e instrucción de copiar/abrir manualmente; sin secretos en logs. `ui/dashboard.lua:274-282` y `:293-301`: sin copia local usable (incluido `stale`), generar y abrir la tarjeta con `ArticleView:show(doc)` (`html_path`, `md`, `on_back`, `on_fallback`); con `.md` local, priorizarlo (cache-first; **no re-descargar**, ver F10 en §10); si falla la escritura, degradar al aviso actual. Las tarjetas **se conservan** tras descargas futuras correctas. Smoke `scripts/smoke/link_card.lua`: URLs/motivo presentes, doc abierto con `html_path`, y regression de “no re-descarga si local existe” y “link card no cuenta como copia canónica”.

- [x] **14.5** Verificación, documentación y release 2.0.0. Gates `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` sobre el artefacto final. Matriz Kindle PW5: menús Weather/Documents subdir sin crash y coordenadas persistentes tras reinicio; digest ausente (botón/tarjeta/submenú); fallo forzado → link card con URLs y tap → Copiar/QR/navegador; lectura normal sin regresión; instalación limpia desde zip y `crash.log` sin `Error when loading` ni tracebacks. `_meta.lua` → `2.0.0`, `CHANGELOG.md`, `README.md`, `REVIEW.md` marcado, zip `kindlehome.koplugin-v2.0.0.zip`, y registros §9/§10/§11 coherentes.

**Criterio de salida:** los 5 ítems de `REVIEW.md` mitigados, sin digest en código/UI/docs vigentes, enlaces dentro del documento, link cards persistentes y clima funcional, con release 2.0.0 verificado en Kindle. **Verificación:** repo PASS (`check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` con 12 smokes); matriz en Kindle PW5 PASS (confirmada por el usuario 2026-11-16); registrada en §10.

### Fase 15 — Mitigaciones de los nuevos ítems de `REVIEW.md` (release 2.1.0)
**Depende de:** Fase 14 (cerrada). **Orden:** 15.1 → 15.2 → 15.3 → 15.4. **Alcance aprobado por el usuario:** ruta absoluta arbitraria + anidada, hacer visible la opción de ruta existente y **sin migración** de archivos (se acepta re-descarga); F15.4 usa el selector nativo y añade Reset. **Estado:** F15.1–F15.3 cerradas (repo + Kindle PASS); F15.4 implementada en repo, pendiente verificación en Kindle PW5.

- [x] **15.1** Fondo opaco del Shell (REVIEW.md:9). Causa raíz confirmada por captura del usuario: los iconos de la barra superior anterior (llave, lupa, menú) se ven en la banda del título. `TitleBar` es un `OverlapGroup` transparente (`/usr/lib/koreader/frontend/ui/widget/titlebar.lua:20,265-267,395-401`), `VerticalGroup` solo pinta sus hijos y `covers_fullscreen=true` (`ui/shell.lua:43`) impide que UIManager repinta la pantalla anterior (`uimanager.lua:1231,1258`), sin limpieza de framebuffer. Acciones: `ui/shell.lua` requiere `ffi/blitbuffer` y `Shell:paintTo` rellena `self.dimen` con `Blitbuffer.COLOR_WHITE` antes de `InputContainer.paintTo`; `TitleBar:new` recibe `show_parent = self` (destino de repintado, misma clase del bug F9); `request_close` usa refresco `full`. Smoke nuevo `scripts/smoke/shell_paint.lua` con `bb` grabador que exige un `paintRect` opaco de 1200×1600; `scripts/smoke/shell.lua` verifica `show_parent`, `setDirty(shell,"full")` y `close(...,"full")`; nuevo invariante en `check_invariants.sh`. Opcional no ejecutado: `show_title=false` en el fallback de artículo (no aparece título duplicado en la captura).
- [x] **15.2** Carpeta custom (REVIEW.md:10). `lib/config.lua`: clave `custom_content_dir = ""` en `DEFAULTS` (allowlist de `set`) + `sanitize_custom_dir` (solo absoluta, rechaza NUL/control, segmentos `..`/`.`, colapsa `//`, recorta `/` final, tope 255, rechaza `/mnt/us/koreader`) y `Config:validate_custom_dir` como fuente única de validación para el menú; `documents_subdir` también rechaza `..`. `lib/paths.lua:documents_root()` prioriza la carpeta custom (devuelta directamente, sin `join`, porque `join` no respeta absolutos) y conserva `storage_mode`/`documents_subdir` como fallback; la caché sigue en `<DataDir>`. `ui/messages.lua`: `path_invalid`/`path_saved`/`path_unwritable`. `ui/menus.lua`: `edit_custom_content_dir` (valida, guarda, `paths:ensure_base_dirs()` bajo `pcall`, mensaje breve y resetea `dashboard.last_test_doc`; el prompt de texto original fue sustituido por el selector nativo en 15.4); entradas de storage/subdir marcadas *(fallback)* y "Show active content paths". `main.lua` sin cambios (`ensure_base_dirs()` al init ya cubre la ruta persistida). **Sin migración:** no se copian ni borran `.md/.html`/link cards; se re-descargan al abrir. Smokes nuevos `scripts/smoke/paths.lua` (precedencia, absoluta/anidada, rechazo relativa/`..`, rutas canónicas, `ensure_base_dirs`, `atomic_write`, sin `.tmp`) y ampliaciones en `config.lua`/`menus.lua`; invariante de sanitización en config y resolución exclusiva en paths.
- [x] **15.3** Verificación, docs y release. Gates sobre el artefacto final: `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` (15 smokes). Docs: `README.md`, `CHANGELOG.md`, `REVIEW.md` marcado, `_meta.lua` 2.1.0 y zip `kindlehome.koplugin-v2.1.0.zip`; secciones históricas de `PLAN.md`/`CHANGELOG.md` intactas. Registro en §9/§10.
- [x] **15.4** Selector nativo de carpeta. Solicitud del usuario: abrir la actividad interactiva de KOReader para elegir la ruta en lugar de escribirla. `ui/menus.lua`: `require("ui/widget/pathchooser")`; helper compartido `apply_custom_content_dir(config, paths, value, on_done)` (validar → `set`/`flush` → `ensure_base_dirs()` bajo `pcall` → `on_done` → mensaje breve) reutilizado por `edit_custom_content_dir` (muestra `PathChooser:new{ title, select_directory=true, select_file=false, show_files=false, path=<custom actual o paths:documents_root()>, onConfirm=apply }`; **no** cerrar el chooser en `onConfirm`, él se cierra solo en `pathchooser.lua:141-145`) y por el nuevo `Menus:reset_custom_content_dir` (guarda `""` → vuelve a `storage_mode`/`documents_subdir`). Entrada "Reset custom content folder" junto al selector; `ui/messages.lua` añade `path_reset`. `prompt_text` se conserva (6 editores más lo usan). Smokes: stub de `ui/widget/pathchooser` en `scripts/smoke/menus.lua` con confirmación simulada, aserciones de modo directorio/ruta inicial/éxito/rechazo/no escritura/reset e hipótesis de mensajes; invariante opcional del require. Sin bump de versión (2.1.0 aún no se había verificado en dispositivo cuando se aprobó este cambio).

**Criterio de salida:** banda del título sin iconos/píxeles de la pantalla anterior; carpeta custom absoluta/anidada elegible desde el selector nativo con Reset; archivos anteriores intactos; gates repo PASS. **Verificación:** F15.1–F15.3 repo PASS + matriz Kindle PW5 PASS (confirmada por el usuario 2026-11-16); F15.4 repo PASS, pendiente matriz Kindle (abrir selector, elegir carpeta por long-press, Reset, persistencia tras reinicio, `crash.log` limpio).

> **Referencia:** la validación objetivo es **Kindle real** (e-ink/KOReader). Pruebas en desktop/PC son auxiliares y no sustituyen la verificación en Kindle.

- **F0–F1 (UI/local):** en Kindle: carga plugin, navegación básica, refresh, sin errores en log (desktop auxiliar opcional).
- **F2 (transversal):** timeout, HTTP 401/503/500 simulado o forzado, JSON inválido, caché corrupta, escritura atómica.
- **F3 (lectura):** render MD básico, escape HTML, persistencia `.md/.html`, apertura/cierre overlay, fallback navegación.
- **F4 (clima):** ubicación válida/inválida, geocoding OK/fail, online/offline, TTL expirado.
- **F5 (hnmd):** 200, 401, 503 `warming_up`, red caída, item sin markdown/error, Ask HN `url=null`.
- **F6–F7 (integración):** digest parcial/completo, refresh al abrir, gestos/profiles, reentrada.
- **F8 (dispositivo):** smoke + regresión en **Kindle real** y tiempos aceptables (obligatorio para cierre MVP).
- **F9 (UI/e-ink):** legibilidad y targets en PW5 (retrato/apaisado), fullscreen/refresco sin ghosting, salida por icono/Back/swipe, tamaño S–XL y rotación sin pérdida de estado.
- **F10 (artículos `.md`):** descarga real de 2 ids, `ReaderUI` con `.md.html`, segundo tap sin red, `404`/offline conserva copia local, `.tmp` limpio, límites `article_max_bytes`.
- **F11 (dashboard nativo):** pan y flick con 10 ítems y scrollbar visible, tap por fila, tarjeta digest sin enlace, rotación y S–XL sin pérdida de layout, sin ghosting; sin errores en `crash.log`. *(validada en PW5 el 2026-11-16)*
- **F12 (fallback de artículos):** lector nativo sin regresión; con `ui_force_article_fallback=true`, swipe/tap/pan y barra cambian de página, Back/Close OK; caso de una sola página sin crash.
- **F13 (cierre MVP):** matriz F1–F12 en Kindle; instalación limpia desde zip; sin `Error when loading` ni tracebacks; retorno desde `ReaderUI` al dashboard; 401/503/offline/caché corrupta/límites; rendimiento y sin secretos en logs.
- **F14 (post-MVP):** menús Weather (search/coords/TTL) y Documents subdir sin crash; coordenadas persistentes tras reinicio; digest ausente en código/UI/docs; descarga fallida → link card con URLs y enlaces `<a href>` en el documento (Copiar/QR/navegador); artículos ya descargados regeneran el `.md.html` con la nueva meta; copia local existente no se re-descarga; zip 2.0.0 y `crash.log` limpio.
- **F16 (rediseño):** cobertura visual en PW5 retrato/apaisado y S–XL; hero 2 columnas sin recortes, 5 filas por página y pager con wrap, volver del artículo conserva página; header (ajustes abre menú, cerrar sale) y nav (placeholders no cambian pestaña activa); clima con viento/humedad/mañana y degradación offline/stale; `crash.log` sin `Error when loading` ni tracebacks; zip 2.2.0.
- **F17 (sin scroll):** PW5 1236×1648 a escala 1.0 (y S): dashboard sin scroll vertical/horizontal, 4 filas visibles, `2 min ago` a la izquierda del refresco, sin footer ni recortes; a escala XL/landscape, scroll vertical nativo sin overflow horizontal y nav fija; paginación 4/4/4 con wrap y retorno desde artículo; `crash.log` limpio; zip 2.3.0.
- **F18 (anclaje + offline):** PW5 1236×1648 (WiFi dentro/fuera, con avisos offline y con pocas historias en la última página): contenido anclado arriba-izquierda con márgenes simétricos, sin centrado vertical, sin avisos duplicados y sin scroll; 4 filas si caben, 3/2/1 si no; XL/landscape degrada filas antes del scroll sin overflow horizontal; `crash.log` limpio; zip 2.3.1.
- **F15 (post-2.0.0):** banda del título sin iconos/píxeles de la pantalla anterior (comparar con alto contraste antes de abrir) en dashboard y fallback; `TitleBar` con `show_parent` y cierre con refresco `full`; menú Custom content folder acepta ruta absoluta/anidada, rechaza relativa/`..`/install dir, muestra la ruta activa y persiste tras reinicio; descarga nueva en la carpeta custom y archivos antiguos intactos (re-descarga al abrir); 404 no borra copia local; caché sigue en `<DataDir>`; zip 2.1.0 y `crash.log` limpio. F15.4: la entrada abre el selector nativo `PathChooser` (en táctil, long-press sobre la carpeta), la ruta elegida se persiste, Reset vuelve al comportamiento por defecto y no se borra contenido.

### Fase 16 — Rediseño «Paperwhite Monochrome» del dashboard (release 2.2.0)
**Depende de:** Fase 15 (2.1.0). **Alcance cerrado con el usuario:** etiquetas en inglés; TODO'S/STORE como *placeholders*; cabecera con ajustes + cerrar (sin avatar); Noto Serif/Noto Sans (Literata/Inter no están en el dispositivo); ampliar Open-Meteo con viento/humedad/mañana. **Estado:** implementada en repo; gates PASS; verificación en Kindle pendiente.

- [x] **16.1** Tokens de diseño en `lib/render/theme.lua` (colores discretos `COLOR_GRAY_6`/`COLOR_GRAY_E`, escala tipográfica 32–10 dp, espaciado 4/8/16/20/24/36, hairline, `Theme.face` con fallback a `cfont`, `Theme.icon_file`). Assets SVG monocromos en `assets/icons/{weather,nav,action}/` (16 archivos, XML validado). Se descarta el módulo `plugin_path`: `main.lua` ya expone `self.path` y lo pasa al dashboard.
- [x] **16.2** Clima ampliado: `lib/weather.lua` pide `wind_speed_10m`, `relative_humidity_2m`, `wind_speed_unit=kmh` y `forecast_days=2`; `normalize` añade `wind_kmh`, `humidity`, `tomorrow_*` e `icon`; `lib/wmo.lua:to_icon` agrupa códigos en 8 glifos; `lib/weather_state.lua` refleja los nuevos campos en la línea de resumen. Payload aditivo: sin bump de `SCHEMA_VERSION`; caché antigua degrada sin crash.
- [x] **16.3** `lib/dashboard_model.lua` reescrito como modelo puro: reloj 12/24 h con meridiém, fecha corta, hora de actualización, batería/WiFi, clima completo, paginación (5 ítems por página, `page`/`pages`, clamp y wrap), edades relativas desde `published_at` (parser RFC3339 tolerante en Lua 5.1), `last_refreshed` y `nav`.
- [x] **16.4** `ui/widget/dashboard_header.lua` (título serif + `appbar.settings` + `close`, hairline inferior) y `ui/widget/bottom_nav.lua` (3 celdas, activa invertida, icons SVG con variante blanca); `ui/shell.lua` acepta `header_factory(width, shell)` y pasa el shell como tercer argumento de `body_factory`, conservando `TitleBar`/`ActionBar` para artículos y el fondo opaco F15.1.
- [x] **16.5** Widgets nativos nuevos: `hero_weather.lua` (2 columnas + divisoria vertical; estado, clima, viento/humedad en líneas separadas y mañana), `battery_glyph.lua` (rectángulo 1px con relleno proporcional), `stories_card.lua` (badge `Y/HN`, refresco, 5 filas con nº/título/meta, `Page N of M` + botón negro ▶), `tap_icon.lua`, `tap_row.lua` y `design_text.lua`.
- [x] **16.6** Body con scroll + nav **fija fuera del scroll** (`BodyWrapper:getCropRegion` delega al `ScrollableContainer`, `dialog`/`show_parent` apuntan al Shell); `Dashboard.hn_page` se conserva al volver del lector y se reinicia en refresh; nueva acción `kh:settings` (`main.lua` → `ui.menu:onShowMenu()` con `pcall` y mensaje breve si falla) y `kh:nav:*` (placeholder «Coming soon»); ajuste `ui_clock_24h` en `lib/config.lua` y menú Interface.
- [x] **16.7** Pruebas: `scripts/smoke/dashboard.lua` reescrito (modelo, 3 páginas, 5 filas + fila dev, header, nav, crop region, taps, retorno/lector), `scripts/smoke/weather.lua` nuevo (URL 2 días, normalización, glifos, degradación), `scripts/smoke/shell.lua` ampliado (header custom), `smoke_ui.sh` con 15 smokes; `check_invariants.sh` añade guards de widgets modulares, assets, esquinas `0px` y ajuste de reloj.
- [x] **16.8** Docs/release 2.2.0: `README.md`, `CHANGELOG.md`, `_meta.lua`, zip y registros §9/§10.
- [x] **16.9/16.10** Hotfixes de dispositivo: header como `InputContainer` real + guard en `Shell`, y `BatteryGlyph` como `Widget` (tenía tabla plana sin `handleEvent` → crash al primer toque). Smoke con walker `handleEvent` en todo el árbol, prueba negativa e invariante nuevo; zip 2.2.0 regenerado; re-verificación en Kindle pendiente.

**Criterio de salida:** diseño equivalente al mockup con widgets nativos (sin `ScrollHtmlWidget`), paginación y nav funcionales, clima ampliado, gates PASS y matriz Kindle PW5 sin errores en `crash.log`. **Verificación:** 15 smokes + render real con módulos KOReader v2026.07.1 (LuaJIT) a tamaño PW5 para detectar desbordes (corregidos el ancho del hero y el centrado de la nav); pendiente ejecutar en dispositivo los casos de la fila F16 del §10.

### Fase 17 — Dashboard de una sola pantalla (release 2.3.0)
**Depende de:** Fase 16. **Motivo:** el dashboard F16 desbordaba en altura y creaba scroll vertical no deseado. **Decisiones cerradas con el usuario (2026-11-16):** 4 filas fijas por página; tiempo de refresco compacto (`2 min ago`) a la izquierda del botón de refresco; scroll nativo solo como fallback extremo (escalas grandes/landscape). **Estado:** implementada en repo; gates PASS; verificación en Kindle pendiente.

- [x] **17.1** `lib/dashboard_model.lua`: `PAGE_SIZE = 4` (12 ítems → 3 páginas de 4/4/4); `hn.refreshed` con `fmt_relative` compacto; retirado `last_refreshed` del modelo (sin consumidores). `Theme.STORY_PAGE_SIZE = 4` por coherencia.
- [x] **17.2** `ui/widget/stories_card.lua`: `build_header` inserta el label compacto entre el filler y el icono de refresco, con ancho máximo calculado y truncado del label antes que del botón.
- [x] **17.3** `ui/dashboard_body.lua`: secciones ensambladas sin gap final; eliminada la sección footer "Last refreshed"; eliminado el ancho de scrollbar en la ruta normal; el contenido se construye a ancho completo y se mide: si cabe, se usa un contenedor plano sin scroll; solo si desborda se reconstruye reservando la barra y se envuelve en `ScrollableContainer` nativo (nav siempre fija; `dialog`/`show_parent` y `getCropRegion` correctos en ambas rutas).
- [x] **17.4** Invariantes y smokes: `check_invariants.sh` exige la decisión medida, el fallback, `body.fits`, 4 filas y ausencia del footer; `scripts/smoke/dashboard.lua` cubre 4 filas (3 páginas), label compacto en el header y ambas rutas de layout (fit 1200×1294 y fallback forzado 1200×394).
- [x] **17.5** Docs/release 2.3.0: `README.md`, `CHANGELOG.md`, `AGENTS.md`, `_meta.lua`, zip y registros §10.

**Criterio de salida:** en PW5 1236×1648 a escala 1.0 no hay scroll ni contenido recortado y las 4 filas son visibles; en escalas grandes/landscape aparece solo el scroll vertical nativo sin overflow horizontal. **Verificación:** gates + smokes en repo (PASS); pendiente matriz Kindle PW5.

### Fase 18 — Anclaje superior-izquierda y cero scroll con avisos (release 2.3.1)
**Depende de:** Fase 17. **Motivo:** las capturas de Kindle PW5 con release 2.3.0 mostraban el contenido centrado verticalmente (gran hueco sobre el hero y bajo las historias) y scroll con avisos offline. **Decisión cerrada con el usuario (2026-11-16):** opción B —mantener 4 filas siempre que quepan y bajar a 3/2/1 solo si la medición lo exige— antes que recurrir al scroll. **Estado:** implementada en repo; gates PASS; verificación en Kindle pendiente.

- [x] **18.1** `ui/dashboard_body.lua`: la ruta fit ya no usa `LeftContainer` con altura de viewport (centra verticalmente). El contenido se coloca en un `HorizontalGroup` alineado arriba con un `HorizontalSpan` de margen izquierdo; un `VerticalSpan` relleno empuja la nav fija al fondo. Margen izquierdo = derecho.
- [x] **18.2** `lib/dashboard_model.lua`: `redundant_notice` suprime `weather.message`/`weather.fallback` y `hn.message` cuando un `refresh_hint` global ya informa del mismo estado offline/timeout/red/caché. `SECTION_GAP` 12→8 y padding de hero/stories 12→10 dp.
- [x] **18.3** `ui/dashboard_body.lua` + `ui/dashboard.lua`: `PAGE_SIZE_CHOICES = {4,3,2,1}`; el body mide cada variante con `callbacks.model_for(page_size)` (que reconstruye el modelo desde el mismo `state`), reutiliza la primera que cabe y expone `body.model`/`body.page_size`. `dashboard.lua` usa el modelo elegido para la paginación y la navegación. El `ScrollableContainer` se reserva solo si ni 1 fila cabe.
- [x] **18.4** Invariantes y smokes: guards de anclaje (margen + filler, sin `LeftContainer` centrador), degradación de filas y dedup; smoke con aserciones de dedup, árbol anclado, caso forzado a 3 filas (texto alto) y fallback nativo con nav fija.
- [x] **18.5** Docs/release 2.3.1: `README.md`, `CHANGELOG.md`, `AGENTS.md`, `_meta.lua`, zip y registros §10.

**Criterio de salida:** en PW5 1236×1648 a escala 1.0/S, con y sin WiFi, el contenido arranca pegado al header con márgenes simétricos, se muestran 4 filas si caben (3/2/1 si no) y **no aparece scroll**; en XL/landscape se degradan filas antes del scroll nativo sin overflow horizontal; `crash.log` limpio y paginación coherente.

### Fase 19 — Mitigaciones de los nuevos ítems de `REVIEW.md` (release 2.4.0, corregida en 2.4.1)
**Depende de:** Fase 18 (2.3.1). **Motivo:** cuatro ítems nuevos en `REVIEW.md`: apertura directa y ajustes dentro del dashboard, feedback de refresco, icono de siguiente mal dibujado y ausencia de botón anterior en Top Stories. **Decisiones cerradas con el usuario (2026-11-18):** una sola entrada en Tools que abre directo, ajustes en un `TouchMenu` nativo de una pestaña dentro del dashboard, wrap simétrico en el paginador y versión **2.4.0**. **Orden:** 19.1 → 19.2 → 19.3 → 19.4 → 19.5 → 19.6 → 19.7. **Estado:** implementada en repo; gates PASS; el primer test en PW5 encontró el menú de ajustes vacío (2.4.0), corregido en 2.4.1; verificación final en Kindle pendiente.

- [x] **19.1** Apertura directa y ajustes dentro del dashboard. Causa: `main.lua:39-41` + `ui/menus.lua:257-263` registraban `menu_items.kindlehome` con `sub_item_table`, y el engranaje (`ui/widget/dashboard_header.lua:51-57` → `ui/dashboard.lua:467-471` → `main.lua:110-120`) abría el menú global con `ui.menu:onShowMenu()`. `ui/menus.lua`: `settings_items(main_instance)` devuelve las secciones del plugin (sin «Open dashboard»); `add_settings` registra solo `callback = main_instance:onKindlehomeShowDashboard()`; `show_settings` construye un `TouchMenu` de una pestaña (`icon="appbar.settings"`) dentro de un `CenterContainer` y fija `close_callback`. `refresh_dashboard` difiere el repintado mientras el menú está abierto (`dashboard_refresh_pending`) para no pintar un Shell nuevo encima del `TouchMenu`, y lo aplica al cerrar. `main.lua`: acción `settings` → `Menus:show_settings(self)` con `pcall` y fallback `settings_unavailable`.
- [x] **19.2** Feedback de actualización. Causa: `main.lua:68-74` mostraba un `InfoMessage` de 1 s sin `forceRePaint` y acto seguido bloqueaba en `Dashboard:refresh`. `lib/dashboard_model.lua` expone `hero.refreshing`; `ui/widget/hero_weather.lua` pinta `Updating…` (o `HH:MM · Updating…`); `ui/dashboard.lua` añade `Dashboard:set_refreshing(bool)` que repinta desde `last_state` sin red y `show()` propaga `state.refreshing`; `main.lua` llama `set_refreshing(true)` + `UIManager:forceRePaint()` antes del fetch cuando el dashboard está visible (si no, `InfoMessage` con timeout 8 y `forceRePaint`) y el error final sigue por `refresh_hint`.
- [x] **19.3** Icono de siguiente. Causa raíz: KOReader `imagewidget.lua:203-227` aplana los iconos sobre blanco cuando `is_icon and not alpha`; `next-inverse.svg` es blanco y desaparecía sobre el `FrameContainer` negro del pager (`ui/widget/stories_card.lua:103-116`). El mismo defecto afectaba al icono de la pestaña activa (`ui/widget/bottom_nav.lua:47-53`). `ui/widget/tap_icon.lua` reenvía `alpha`/`dim` a `IconWidget`; el pager usa `alpha=true` y la nav `alpha = self.active`. Assets `next.svg`/`next-inverse.svg` reescritos como `<path>` sin `transform`, y nuevos `prev.svg`/`prev-inverse.svg` (XML validado).
- [x] **19.4** Botón anterior. `ui/widget/stories_card.lua:build_pager` pasa a mostrar etiqueta + anterior + siguiente, ocultando el pager si `hn.pages <= 1`; `ui/dashboard.lua` cablea `on_prev_page` con `((page - 2) % pages) + 1` (wrap simétrico, el mismo comportamiento que ya tenía next). `set_hn_page` sigue haciendo clamp via modelo.
- [x] **19.5** Invariantes y smokes. `check_invariants.sh` añade guards de entrada directa (sin `sub_item_table` junto a `menu_items.kindlehome`), `TouchMenu`/`settings_items`/`show_settings`, `alpha` en iconos invertidos, presencia de los cuatro assets del pager y cableado de `on_prev_page`/`set_refreshing`/`hero.refreshing`. `scripts/smoke/menus.lua` (stubs de `device`, `CenterContainer` y `TouchMenu`): callback directo, secciones compartidas, menú de una pestaña, deferencia del repintado y reapertura tras cerrar. `scripts/smoke/dashboard.lua`: iconos prev/next con `alpha`, wrap en ambos sentidos, indicador `Updating…` en el hero y pager oculto con una sola página.
- [x] **19.6** Docs y release 2.4.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `REVIEW.md` (implementado; pendiente marcar tras Kindle), zip `kindlehome.koplugin-v2.4.0.zip` y registros §9/§10/§11.
- [x] **19.7** Fix del engranaje (release 2.4.1). Primera prueba en PW5 (2026-11-18): `crash.log` registraba `actions dispatch action=settings` pero no `open_settings_failed`, y solo aparecía un recuadro diminuto. Causa: `TouchMenu:switchMenuTab` asigna `self.item_table = self.tab_item_table[tab_num]` (`touchmenu.lua:780`) y `updateItems` usa `#self.item_table` (`touchmenu.lua:659`); el descriptor con `item_table = Menus:settings_items(...)` no tiene claves numéricas, así que el tab quedó vacío. `ui/menus.lua:show_settings` pasa ahora el array de secciones directamente como única entrada de `tab_item_table` (con `text`/`icon` como campos extra). `check_invariants.sh` prohíbe el `item_table` anidado y `scripts/smoke/menus.lua` verifica `#tab == #settings_items`. Docs y zip 2.4.1 actualizados.

**Criterio de salida:** un toque en Tools abre el dashboard; los ajustes solo se abren desde el engranaje del dashboard y no se pintan debajo del Shell; la actualización se ve antes de la descarga; las dos flechas se ven y ambas ciclan; gates y smokes PASS; matriz PW5 PASS registrada en §10.

### Fase 20 — Ajustes como modal flotante (release 2.5.0)
**Depende de:** Fase 19 (2.4.1). **Motivo:** solicitud del usuario tras la captura de PW5: el menú de ajustes aparecía pegado a los bordes superiores; se quiere una tarjeta flotante centrada. **Decisiones cerradas con el usuario (2026-11-18):** tarjeta al **80% del ancho**, dashboard visible alrededor (sin atenuación), cierre por toque fuera + flecha nativa/Back, sin X ni cabecera adicional. **Orden:** 20.1 → 20.2 → 20.3 → 20.4. **Estado:** implementada en repo; gates PASS; verificación visual en Kindle pendiente.

- [x] **20.1** Widget `ui/widget/modal_panel.lua`: `InputContainer` a pantalla completa con `CenterContainer` y un `FrameContainer` blanco con borde negro; `TapOutside` cierra solo si el toque cae fuera de `panel.dimen` y absorbe el evento para no filtrarlo al dashboard. No se marca `modal = true` para que `InputDialog`/`InfoMessage` sigan apareciendo por encima.
- [x] **20.2** `ui/menus.lua:show_settings`: `TouchMenu` con `width = panel_w - 2*borde` y `height` tope, borde nativo del menú puesto a 0, `menu[1].dimen.w` ajustado al ancho de la tarjeta (el `CenterContainer` interno de `TouchMenu` usa por defecto el ancho de pantalla y desplazaría el menú) y `TapCloseAllMenus` desactivado. `menu.dimen.x/y` se resincronizan tras cada `updateItems` para mantener swipe/pan al abrir submenús. Un único `close_menu()` cierra el modal, limpia `settings_menu` y aplica `dashboard_refresh_pending`.
- [x] **20.3** Invariantes y smokes. `check_invariants.sh` exige `modal_panel`, `FrameContainer`, ancho 0.8 y el guard anti-rectángulo. `scripts/smoke/menus.lua` comprueba geometría (960 px de tarjeta, 956 de menú, offsets 122/500), cierre por flecha, por toque fuera y que un toque dentro no cierra. Nuevo `scripts/smoke/modal_panel.lua` prueba el widget real con módulos KOReader simulados.
- [x] **20.4** Docs y release 2.5.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `PLAN.md` y zip `kindlehome.koplugin-v2.5.0.zip`.

**Criterio de salida:** en PW5 el engranaje abre una tarjeta centrada al 80% con el dashboard visible alrededor; los submenús no se recortan; toque fuera, flecha y Back cierran; `crash.log` sin errores; gates y smokes PASS.

> **Nota (2026-11-18):** el usuario probó 2.5.0 en PW5 y rechazó la tarjeta flotante. Fase 20 queda superada por Fase 21; su verificación visual en dispositivo no se ejecutará.

### Fase 21 — Ajustes con el menú nativo de ReaderMenu (release 2.6.0)
**Depende de:** Fase 20 (2.5.0). **Motivo:** el usuario pidió una forma más nativa de KOReader para el modal de opciones del plugin. **Análisis:** `frontend/apps/reader/modules/readermenu.lua:390-432` envuelve un `TouchMenu` (`width = Screen:getWidth()`) en `CenterContainer{covers_header=true, ignore="height", dimen=Screen:getSize()}`; `touchmenu.lua:953` ya cierra con `onTapCloseAllMenus` al tocar fuera de `self.dimen`, y la flecha/Back pasan por `close_callback`. **Decisión cerrada con el usuario (2026-11-18):** menú nativo a ancho completo y anclado arriba, sin tarjeta, sin borde ni desplazamiento de gestos; bump a 2.6.0. **Orden:** 21.1 → 21.2 → 21.3 → 21.4. **Estado:** implementada en repo; gates PASS; verificación visual en Kindle pendiente.

- [x] **21.1** `ui/menus.lua:show_settings` usa el patrón de ReaderMenu: `CenterContainer` con `covers_header = true`, `ignore = "height"` y `dimen = screen:getSize()`, y `TouchMenu` con `width = screen:getWidth()`, `tab_item_table = { items }` y `show_parent = container`. El único `close_menu()` cierra el contenedor, limpia `settings_menu` y aplica `dashboard_refresh_pending`. Desaparecen ancho 0.8, `FrameContainer`, `sync_dimen`, `updateItems` override, ceros en bordes y `TapCloseAllMenus = nil`.
- [x] **21.2** Se eliminan `ui/widget/modal_panel.lua` y `scripts/smoke/modal_panel.lua`; `scripts/smoke_ui.sh` ejecuta 16 smokes.
- [x] **21.3** Invariantes y smokes. `check_invariants.sh` exige `centercontainer`, `CenterContainer:new`, `covers_header`, `ignore = "height"` y `width = screen:getWidth()`, y prohíbe `modal_panel`, `FrameContainer` y el ancho 0.8. `scripts/smoke/menus.lua` comprueba el contenedor a 1200×1600, el menú a 1200 px, el handler nativo `TapCloseAllMenus`, cierre por toque fuera/flecha/Back y repintado diferido.
- [x] **21.4** Docs y release 2.6.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `PLAN.md` y zip `kindlehome.koplugin-v2.6.0.zip`.

**Criterio de salida:** en PW5 el engranaje abre el menú de ajustes nativo a todo el ancho, sin tarjeta; subcarpetas, paginación, toque fuera, flecha y Back funcionan; `crash.log` sin errores; gates y smokes PASS.

### Fase 22 — Cabecera alineada y paginador estable (release 2.7.0)
**Depende de:** Fase 21 (2.6.0). **Motivo:** el usuario pidió mejorar la apariencia de la barra de título y los iconos de ajustes/salir (más a la derecha y mejor alineados) y evitar que las flechas de cambio de página de Top Stories salten cuando la última página tiene menos historias. **Decisiones cerradas con el usuario (2026-11-18):** iconos normalizados propios con fallback nativo; la tarjeta HN absorbe el alto libre del viewport y ancla el paginador al fondo (no reserva de filas vacías); versión **2.7.0**. **Orden:** 22.1 → 22.2 → 22.3 → 22.4 → 22.5 → 22.6. **Estado:** implementada en repo; gates PASS; verificación visual en Kindle pendiente.

- [x] **22.1** `ui/widget/dashboard_header.lua`: `margin = Theme.margin(config)` se inserta como span inicial y final de la fila, de modo que el título arranca en el margen izquierdo del contenido y los iconos terminan en el margen derecho (`filler = width - 2*margin - title_w - 2*icon_size - icon_gap`). El título usa `TextWidget.max_width` con elipsis para no invadir los iconos en escalas grandes. La fila se envuelve en `CenterContainer` con `dimen = width x height` y el `dimen` del header pasa a `height + sm + hairline`, eliminando el hueco entre la línea y el cuerpo.
- [x] **22.2** Nuevos `assets/icons/header/settings.svg` y `close.svg` con viewBox `0 0 64 64`, mismo trazo y padding óptico, sin `transform`. `DashboardHeader` recibe `plugin_dir` (pass-through en `ui/dashboard.lua:header_factory`) y usa `Theme.icon_file(..., "header", ...)`, con los iconos nativos como fallback. XML validado.
- [x] **22.3** `ui/widget/stories_card.lua`: `build(..., fill_height)` y `apply_fill(card, fill_height)` insertan un `VerticalSpan` justo antes del paginador (o al final si no hay paginador) para alcanzar el alto asignado. El mensaje se movió antes del bloque del paginador y este queda siempre como último elemento del grupo vertical; sin `fill_height` se conserva la altura natural del fallback con scroll.
- [x] **22.4** `ui/dashboard_body.lua`: tras decidir `page_size` con la altura natural (degradación 4→3→2→1 intacta), `StoriesCard.apply_fill` recibe `card:getSize().h + (viewport_h - root_h)`; se invalidan los cachés de layout de `root`/`row` y se actualiza `page.dimen`. El relleno exterior pasa a 0; la nav sigue fija y el scroll sigue siendo solo el fallback extremo.
- [x] **22.5** Invariantes y smokes: `check_invariants.sh` exige `CenterContainer`, `max_width`, dos márgenes simétricos, assets de cabecera, `apply_fill` y su uso desde el cuerpo. `scripts/smoke/dashboard.lua` comprueba que la fila mide el ancho de pantalla, que el borde derecho del cierre cae en `width - margin`, que los assets se usan, que el `filler` exterior es 0 y que una página de 4 historias y otra de 2 comparten altura de tarjeta y offset Y del paginador, con el paginador como último bloque.
- [x] **22.6** Docs y release 2.7.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `DESIGN.md`, `REVIEW.md`, `PLAN.md` y zip `kindlehome.koplugin-v2.7.0.zip`.

**Criterio de salida:** en PW5 el título y las tarjetas comparten margen izquierdo, los iconos de ajustes/salir quedan en el margen derecho, centrados y con el mismo peso óptico; el paginador no cambia de posición entre páginas con el mismo `page_size`; sin scroll en condiciones normales; `crash.log` limpio; gates y smokes PASS.

### Fase 23 — Memoria de página en sesión y filas configurables en Top Stories (release 2.8.0)
**Depende de:** Fase 22 (2.7.0). **Motivo:** dos ítems nuevos de `REVIEW.md`: recordar la página de HN al volver a entrar (reseteándola solo con el botón de refresco) y poder definir cuántos ítems por página muestra Top Stories. **Decisiones cerradas con el usuario (2026-11-21):** memoria **solo de sesión** (sin escribir la página en `settings/kindlehome.lua`); el valor configurado es un **máximo** que degrada para caber; rango **1–10**, default **4**; búsqueda binaria híbrida para acotar las mediciones; versión **2.8.0**. **Orden:** 23.1 → 23.2 → 23.3 → 23.4 → 23.5 → 23.6. **Estado:** implementada en repo; gates PASS; verificación en Kindle PW5 PASS (confirmada por el usuario 2026-11-21).

- [x] **23.1** `lib/config.lua`: nueva clave `hn_items_per_page = 4` en `DEFAULTS` y sanitización `clamp_int(value, 1, 10, default)`. No se añade ninguna clave de página persistida: la memoria es solo de sesión.
- [x] **23.2** `ui/dashboard_body.lua`: `DEFAULT_PAGE_SIZE = 4`, `MAX_PAGE_SIZE = 10` y `measure(page_size)` que reconstruye modelo y página y expone `fits`. Se mide primero el tamaño preferido (`config:get("hn_items_per_page")`); si cabe, se usa con una sola construcción. Si desborda, una búsqueda binaria en `[1, preferred-1]` encuentra la mayor talla que cabe (altura monótona en filas) y conserva el árbol ganador; si ninguna cabe, se mantiene el `ScrollableContainer` con 1 fila y el ancho reducido por la barra. `body.page_size_preferred` y `body.probes` quedan disponibles para diagnóstico y smokes.
- [x] **23.3** `ui/dashboard.lua` + `main.lua`: `Dashboard:refresh(opts)` deja de resetear siempre y solo llama a `reset_hn_page()` con `opts.reset_page`. `show()` sincroniza `self.hn_page` con `current_model.hn.page` para que el clamp del modelo mantenga válida la memoria de sesión. La acción `refresh` del dashboard/dispatcher pasa `reset_page = true`; `onKindlehomeShowDashboard()` (refresco automático de apertura) y los repintados por ajustes no lo pasan, por lo que conservan la página. `handle_link("kh:refresh")` sin acciones también resetea.
- [x] **23.4** `ui/menus.lua`: nueva entrada **Items per page** en Hacker News (`Menus:edit_int` con rango 1–10, default 4). Al guardar, `reset_hn_page()` vuelve a la página 1 y el repintado sigue diferido mientras el menú está abierto.
- [x] **23.5** Invariantes y smokes: `check_invariants.sh` exige `DEFAULT_PAGE_SIZE = 4`, `measure()`, la búsqueda binaria (`while lo <= hi do`), `body.probes`, `hn_items_per_page` en config/menús y `reset_page`/`reset_hn_page` en dashboard/main; retira el guard de `PAGE_SIZE_CHOICES`. `scripts/smoke/config.lua` cubre default y clamp; `scripts/smoke/dashboard.lua` cubre fast path (1 sonda), degradación configurada 10→3 con ≤5 sondas, fallback a 1 fila, tamaño 2 explícito, memoria de página entre `show`, conservación con refresh normal, reset explícito, clamp 99→última página y ausencia de escrituras de config; `scripts/smoke/menus.lua` cubre la entrada, el guardado y el reset.
- [x] **23.6** Docs y release 2.8.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `DESIGN.md`, `REVIEW.md`, `PLAN.md` y zip `kindlehome.koplugin-v2.8.0.zip`.

**Criterio de salida:** en PW5 la página de Top Stories se conserva al cerrar/reabrir el dashboard y al volver de un artículo dentro de la misma sesión; solo el botón de refresco (o la acción de refresco del dispatcher/gesto) vuelve a la página 1; `hn_items_per_page` (1–10, default 4) se refleja en el menú y degrada al mayor número de filas que cabe antes del scroll; cambiar el tamaño de página vuelve a la página 1; reiniciar KOReader empieza en página 1 (alcance aceptado); `crash.log` limpio; gates y smokes PASS. *(El reinicio en página 1 queda superado por F33: la página ahora persiste entre reinicios.)*

### Fase 24 — Artículos Markdown-only: HTML efímero en caché (release 2.9.0)
**Depende de:** Fase 23 (2.8.0). **Motivo:** ítem nuevo de `REVIEW.md`: “Se descarga el html y el md, me gustaría que solo se guarde el md”. **Decisión cerrada con el usuario (2026-11-21):** el HTML derivado no se persiste junto al `.md`; se renderiza en `<DataDir>/cache/kindlehome/articles/` y se elimina al cerrar el lector/pager; el `.md` sigue siendo la única copia canónica en la carpeta de contenido. **Orden:** 24.1 → 24.2 → 24.3 → 24.4. **Estado:** implementada en repo; gates PASS; verificación en Kindle PW5 PASS (confirmada por el usuario 2026-11-21).

- [x] **24.1** `lib/paths.lua`: `ephemeral_articles_dir()` y `article_html_path(md)` derivan una ruta determinista bajo la caché (`<DataDir>/cache/kindlehome/articles/<hash>-<slug>.html`), nunca `<md>.html`. `lib/article_store.lua`: `paths_for`, `save`, `save_link_card` y `render_derived` escriben el HTML en esa ruta; `_remove_legacy_html` elimina el antiguo `<md>.html` adyacente solo si lleva la marca de render.
- [x] **24.2** `lib/article_store.lua`: `remove_ephemeral(html_path)` y migración de arranque (`cleanup_legacy_html`, `cleanup_ephemeral_html`). `main.lua` programa la limpieza una vez iniciado el plugin; nunca toca `.md`.
- [x] **24.3** `ui/article_view.lua` + `ui/dashboard.lua`: el documento arrastra `on_cleanup`; el callback `after_open_callback` de `ReaderUI` engancha `onCloseWidget` para borrar el HTML al salir del lector; el fallback y el cambio de documento también limpian. Los docs de HN, link card y artículo de prueba propagan `on_cleanup` al store.
- [x] **24.4** Invariantes y docs: `check_invariants.sh` exige rutas efímeras, limpieza al cerrar y migración; smokes de paths, descarga, link card y article view verifican caché, ausencia de `.html` junto al `.md`, borrado legacy y limpieza al cerrar lector/fallback. Docs y release 2.9.0.

**Criterio de salida:** en PW5 la carpeta de contenido queda con `.md` (y link cards `.md`), sin `.md.html`; el lector nativo sigue abriéndose y al cerrarse desaparece el HTML de caché; los `.md.html` antiguos se eliminan en el arranque; `404`/red nunca borran la copia local; `crash.log` limpio; gates y smokes PASS.

### Fase 25 — Imágenes Markdown como enlaces de texto alternativo (release 2.10.0)
**Depende de:** Fase 24 (2.9.0). **Motivo:** ítem nuevo de `REVIEW.md`: “Se pueden desplegar imagenes en md? usando link?”. **Decisión cerrada con el usuario (2026-11-21):** **alt text + clickable link**; no se incrustan imágenes ni se descargan automáticamente. **Orden:** 25.1 → 25.2 → 25.3. **Estado:** implementada en repo; gates PASS; verificación en Kindle PW5 PASS (confirmada por el usuario 2026-11-21).

- [x] **25.1** `lib/render/md_to_html.lua`: `![alt](url)` pasa a `<a href="url">alt</a>` mediante el mismo `sanitize_href` que los enlaces normales; las URLs inseguras degradan a solo `alt`. Sin `<img>`, sin peticiones de red implícitas, sin doble escapado del texto alternativo.
- [x] **25.2** Smokes e invariantes: `scripts/smoke/md_render.lua` exige el enlace exacto, parámetros de query escapados y el fallback seguro para `javascript:`; `scripts/smoke/article_download.lua` comprueba el HTML generado por el store; `check_invariants.sh` prohíbe `<img>` y exige pasar la URL por `sanitize_href`.
- [x] **25.3** Docs y release 2.10.0: `_meta.lua`, `CHANGELOG.md`, `README.md`, `REVIEW.md`, `PLAN.md` y zip `kindlehome.koplugin-v2.10.0.zip`.

**Criterio de salida:** en PW5 el texto alternativo de una imagen Markdown se ve y es enlazable en `ReaderUI` y en el pager de fallback; no aparecen imágenes rotas ni fetch de red implícito; una URL peligrosa queda como texto plano; `crash.log` limpio; gates y smokes PASS.

### Fase 33 — Memoria persistente de la página de Top Stories (release 2.16.0)
**Depende de:** Fase 23 (2.8.0) y Fase 32 (2.15.0). **Motivo:** ítem nuevo del usuario: al reabrir el dashboard, recordar en qué página de Top Stories se quedó; solo el botón de refresh debe volver a la primera. **Decisión cerrada con el usuario (2026-11-26):** la memoria deja de ser solo de sesión y se persiste en disco; el estado vive en la caché del plugin, no en `settings/kindlehome.lua`; el refresco automático de apertura (`refresh_on_open`) y los repintados por ajustes no tocan la página. **Orden:** 33.1 → 33.2 → 33.3 → 33.4. **Estado:** implementada en repo; gates PASS; verificación en Kindle PW5 pendiente.

- [x] **33.1** `lib/ui_state.lua` (nuevo): estado de UI versionado en `<DataDir>/cache/kindlehome/ui_state.json` (`schema_version`, `hn_page`), lectura perezosa, escritura atómica con `Paths:atomic_write`, clamp a `>= 1`, cuarentena de archivos corruptos/incompatibles y degradación silenciosa sin ruta de caché (memoria solo de sesión).
- [x] **33.2** `ui/dashboard.lua`: `Dashboard:new` restaura la página persistida; `set_hn_page`, `reset_hn_page` y el clamp de `show()` la persisten. `show()` solo sincroniza cuando `hn.pages > 0`, de modo que un feed vacío u offline no sobrescribe la página recordada con 1.
- [x] **33.3** `main.lua`: el refresco automático de apertura pasa `reset_page = false` explícito; el botón de refresh de la tarjeta y la acción explícita del Dispatcher/gesto mantienen `reset_page = true`.
- [x] **33.4** Invariantes, smokes y docs: `scripts/smoke/ui_state.lua` cubre default, restore, clamp, cuarentena y modo memoria; `scripts/smoke/dashboard.lua` cubre carga inicial, persistencia al paginar, reset explícito, clamp 99→última y feed vacío/offline sin sobrescritura; `check_invariants.sh` exige `lib/ui_state.lua`, su uso en el dashboard y `reset_page = false` en la apertura. `_meta.lua`, `CHANGELOG.md`, `README.md`, `DESIGN.md`, `PLAN.md` y zip 2.16.0.

**Criterio de salida:** en PW5 la página de Top Stories se conserva al cerrar/reabrir el dashboard, al volver de un artículo y al reiniciar KOReader o recargar el plugin; solo el botón de refresco (o la acción explícita del Dispatcher/gesto) vuelve a la página 1; `refresh_on_open` y los repintados por ajustes la conservan; abrir offline o con el feed vacío no la pisa; un `ui_state.json` corrupto empieza en 1 sin crash; cambiar “Items per page” sigue volviendo a 1; `crash.log` limpio; gates y smokes PASS.

> **Nota:** esta fase amplía el alcance de F23, que había fijado la memoria como solo de sesión. La página ya no se guarda en `settings/kindlehome.lua`.

## 8) Riesgos, mitigaciones y decisiones abiertas

### Riesgos (con mitigación)
- **UI bloqueada durante red/parse:** fetch secuencial, timeouts cortos, límites de bytes, presupuesto global, refresh manual explícito.
- **Navegación HTML limitada en widgets KOReader:** acciones internas Lua como fuente de verdad; deep-links HTML solo como mejora si se confirma soporte.
- **Render MuPDF/CSS limitado:** HTML simple, sin dependencias visuales complejas, estilos inline mínimos y probados.
- **Dependencia externa `hnmd`:** cache-first, stale fallback, mensajes específicos por estado, posibilidad futura de fallback alternativo.
- **Persistencia de API key en texto plano:** enmascarar en UI, no loguear, documentar riesgo y rotación.
- **Datos/caché corruptos o versión incompatible:** envelope versionado + recuperación automática (reset controlado).

### Decisiones abiertas (registrar al resolver)
- [x] Ruta por defecto final: **`documents/KindleHome`** (`storage_mode="documents"`), visible en la biblioteca del Kindle; `datadir` queda como alternativa configurable. *(cerrado 2026-11-16)*
- [x] Mecanismo de navegación a artículos: **filas nativas + acciones Lua** (`kh:hn:<id>` → `Actions:dispatch`). Los enlaces HTML se retiraron con el dashboard nativo y `ScrollHtmlWidget` ya no existe en el plugin. *(cerrado 2026-11-16, F11/F12)*
- [x] Política de refresh al abrir en MVP: **`refresh_on_open=false`**; si se activa, pinta cache primero y refresca de forma diferida/cache-first con presupuesto y reentrada. *(cerrado 2026-11-16)*
- [x] “Abrir en lector”: **flujo principal** (`ReaderUI`) desde 0.2.1/0.3.0; el pager nativo es solo fallback y el retorno al dashboard se cierra en F13.8. *(cerrado 2026-11-16)*

## 9) Registro de desviaciones / deuda (plantilla)

> Registrar toda divergencia del plan con fecha, motivo, impacto y estado. No borrar entradas; cerrar como resuelta o diferida.

| Fecha | Fase/Tarea | Desviación | Motivo | Impacto | Estado | Resolución / seguimiento |
|---|---|---|---|---|---|---|
| 2026-11-15 | Global / R1–R5 | Retiro de soporte RSS/Atom; renumeración de fases (antigua F6 RSS eliminada, F7→F6, F8→F7, F9→F8); actualización de contratos/arquitectura/criterios y limpieza de defaults/rutas RSS en repo | Solicitud explícita: solo HN vía `https://hnmd.miguehm.com/top` | Medio (simplifica alcance; elimina código/config RSS planificado) | ✔ resuelta (plan + repo base) | R1–R5 aplicados; registrar verificación adicional en §10 según corresponda |
| 2026-11-15 | F3 (pre-gate F1/F2) | Implementación de base Fase 3 en repo antes de cerrar verificación F1 en Kindle y verificación/cierre formal F2 | Avance solicitado de “siguiente fase pendiente” para disponer de renderer/navegación/persistencia reutilizables | Medio (riesgo de integración no validada en dispositivo/runtime) | ⏸ diferida (verificación) | Completar gates F1/F2 y ejecutar verificación F3 en KOReader (Kindle objetivo + auxiliar opcional), registrar en §10; no considerar fase cerrada hasta evidencia |
| 2026-11-15 | F4 (pre-gate F1/F2/F3) | Implementación de base Fase 4 (clima Open-Meteo/geocoding/cache/UI) en repo antes de cerrar verificación runtime F1–F3 y ledgers | Continuación solicitada de fase pendiente para habilitar integración clima en dashboard | Medio (riesgo de regresión/integración no validada en KOReader/Kindle; dependencias de APIs externas no probadas en dispositivo) | ⏸ diferida (verificación) | Ejecutar y registrar verificación F4 (§6/§7: ubicación válida/inválida, online/offline, TTL, geocoding, stale/prompt WiFi) y cerrar gates F1–F3 en §10; revisar comportamiento de `NetworkMgr:promptWifiOn` en Kindle real |
| 2026-11-15 | F5 (pre-gate F1–F4) | Implementación de base Fase 5 (hnmd client/cache/state, settings/UI, dashboard HN, lectura/persistencia markdown) en repo antes de cerrar verificación runtime F1–F4 y ledgers | Continuación solicitada de fase pendiente para integrar HN vía hnmd | Medio (riesgo de integración no validada en KOReader/Kindle; dependencia externa hnmd/auth/estados no probados en dispositivo) | ⏸ diferida (verificación) | Ejecutar y registrar verificación F5 (§6/§7: 200, 401 sin retry, 503 warming_up, offline con caché, item error/sin markdown, Ask HN url=null, TTL/presupuesto/reentrada) y cerrar gates F1–F4 en §10; mantener 5.10 pospuesto salvo decisión explícita |
| 2026-11-15 | F6 (pre-gate F1–F5) | Implementación de base Fase 6 (digest diario, persistencia/apertura/pulido de lectura) en repo antes de cerrar verificación runtime F1–F5 y ledgers | Continuación solicitada de fase pendiente para integrar digest y pulir lectura | Medio (riesgo de integración/render/navegación no validada en KOReader/Kindle; datos parciales no probados en dispositivo) | ⏸ diferida (verificación) | Ejecutar y registrar verificación F6 (§6/§7: digest clima+HN, solo clima, solo HN, sin datos; persistencia/reapertura/latest; navegación/retorno; regresión HN/Ask HN; render e-ink) y cerrar gates F1–F5 en §10; validar 6.5 flag/ReaderUI en Kindle si se habilita |
| 2026-11-15 | F7 (pre-gate F1–F6) | Implementación de base Fase 7 (ajustes completos, Dispatcher/gesto-profile docs, política refresh/progreso, mensajes UI centralizados, endurecimiento de límites) en repo antes de cerrar verificación runtime F1–F6 y ledgers | Continuación solicitada para completar fase pendiente de integración/automatización | Medio (riesgo de regresión UX/refresh/config no validada en KOReader/Kindle; comportamiento de Dispatcher/prompts WiFi dependiente de runtime) | ⏸ diferida (verificación) | Ejecutar y registrar verificación F7 (§6/§7: settings persist/sanitize, apertura manual/gesto/profile, cache-first TTL/red/presupuesto, reentrada, offline/401/503/too_large/budget, mensajes sin secretos/stack traces) y cerrar gates F1–F6 en §10 |
| 2026-11-15 | F8/8.6 | 8.6 diferido (fallback HN alternativo, i18n completa, screensaver/userpatch) para mantener MVP enfocado | Decisión de alcance (usuario): Kindle disponible pero 8.6 no requerida para MVP | Bajo (funcionalidad post-MVP no entregada) | ⏸ diferida (post-MVP) | Re-evaluar tras cierre MVP F1–F8 en Kindle; registrar como backlog/issue futuro si aplica |
| 2026-11-15 | F8/8.1-8.3 (device) | Verificación runtime en Kindle (matriz F1–F8, performance, seguridad/privacidad en dispositivo) no ejecutada en este entorno | Sin acceso a runtime KOReader/Kindle durante esta sesión; usuario indicó Kindle disponible para fase | Medio/alto para cierre formal (evidencia de dispositivo ausente) | ⏸ diferida (verificación en Kindle) | Ejecutar matriz §7/§6 en Kindle real (FW/KOReader versionados), registrar PASS/FAIL/evidencia en §10, aplicar fixes si hay fallos y repetir |
| 2026-11-15 | F8/8.1 (carga en Kindle) | **Defecto bloqueante detectado en dispositivo:** `lib/paths.lua:55` usaba XOR bit a bit (`h ~ s:byte(i)`, sintaxis Lua 5.3+) → KOReader (Lua 5.1/LuaJIT) rechaza `main.lua` al cargar (`WARN Error when loading … paths.lua:55: unexpected symbol near '~'`); el plugin no aparecía en menús ni en Plugin management. El `luac -p` del sistema (5.5) validaba en falso | Verificación real en Kindle PaperWhite 5 (KOReader v2026.03) destapó el fallo; el gate estático previo usaba un `luac` incompatible con el runtime objetivo | Alto (plugin inoperante; invalida el "PASS estático" previo de F8 como garantía para dispositivo) | ✔ resuelta (repo 0.1.1) | `short_hash` reemplazado por hash aritmético sin operadores bit a bit (formato `%04x%04x` por mitades de 16 bits, seguro en Lua 5.1); nuevo gate obligatorio `scripts/check_lua51.sh` (`luac5.1`/`lua5.1`/`luajit`) documentado en `AGENTS.md`; evidencia en §10 |
| 2026-11-15 | F7/7.x (menús) | **Defecto funcional:** `ui/menus.lua` hacía `require("ui/elements/menu_items")` (módulo inexistente en KOReader) y registraba el menú fuera del mecanismo oficial; `main.lua:39` lo silenciaba con `pcall`, así que el submenú de ajustes nunca se registraba | Detección durante el diagnóstico de carga; el patrón correcto es `addToMainMenu(menu_items)` invocado por `ReaderMenu`/`FileManagerMenu` | Medio (dashboard alcanzable por Dispatcher, pero ajustes inaccesibles) | ✔ resuelta (repo 0.1.1) | `Menus:add_settings(menu_items, main_instance)` registra una única entrada `kindlehome` (`sorting_hint="tools"`) con "Open dashboard" + secciones; eliminado el `pcall`, el código muerto de `main.lua` y `name` deprecado de `_meta.lua`; zip regenerado sin directorios vacíos `lib/rss/` |
| 2026-11-15 | F8/8.1 (crash en dispositivo) | **Defecto bloqueante:** `ScrollHtmlWidget` creado sin `dialog` en `ui/dashboard.lua` y `ui/article_view.lua` → al primer swipe/tap KOReader aborta (`attempt to index field 'dialog' (a nil value)` en `scrollhtmlwidget.lua:182`). Además `actions`/`title` no son campos del widget (las acciones nunca se renderizaban) y el cuerpo HTML se pasaba como documento completo (anidado). | Verificación real en Kindle PaperWhite 5 + KOReader v2026.07: 3 tracebacks tras `[KindleHome] event=shown` | Alto (app inutilizable; pérdida de sesión de lectura) | ✔ resuelta (repo 0.1.2) | `widget.dialog = widget` antes de `UIManager:show`; acciones como enlaces `kh:*` vía `html_link_tapped_callback`; `MdToHtml.document_body` (fragmento + `css`); `Actions:dispatch` usa forma `prefijo:arg`; nuevo gate `scripts/check_invariants.sh` |
| 2026-11-15 | F7/F8 (red y rutas) | `refresh_on_open` default `true` ejecutaba geocoding+clima+HN síncronos antes del primer pintado (hasta ~30 s de UI bloqueada); `http_max_bytes` 512 KiB con 15 MB libres; contenido escrito en `/mnt/us/koreader/KindleHome` (`getFullDataDir()` = dir de instalación en Kindle) | Riesgo de watchdog/OOM en dispositivo con poca RAM; contenido invisible en la biblioteca del Kindle | Medio | ✔ resuelta (repo 0.1.2) | `refresh_on_open=false` en MVP (refresco diferido con `UIManager:scheduleIn` si se activa); `http_timeout_s` 10→6 s; `http_max_bytes` 512→256 KiB; `documents_root()` resuelve `<home_dir>/documents/<subdir>` (`/mnt/us/documents/KindleHome`) |
| 2026-11-16 | F10 (pre-gate F1–F9) | Migración de “markdown embebido en `/top`” a índice + descarga de `/v1/articles/{id}.md`, `.md` canónico + `.md.html` derivado, retirada de `open_in_reader_enabled` y del overlay como flujo principal | Contrato real de `hnmd` validado con datos de producción: `/top` ya no entrega cuerpos; el lector nativo solo renderiza HTML y `md` se abre como texto plano en credocument | Medio (cambio incompatible de `/top` y del flujo de lectura; caché v1 invalidada) | ✔ resuelta (repo 0.3.0) | `hnmd.fetch_index`/`download_article`, `Http.get_to_file` (streaming), `article_store.ensure_local`/`render_derived`, `SCHEMA_VERSION=2`, smokes e invariantes nuevos. Breaking change documentado en `CHANGELOG.md`; verificación 10.10 PASS en Kindle PW5 (2026-11-16) |
| 2026-11-16 | F9 (scroll en dispositivo) | **Defecto funcional:** `ScrollHtmlWidget` recibía `dialog` apuntando al cuerpo anidado (`dashboard.lua:530`, `article_view.lua:160`); `UIManager:setDirty` solo marca widgets en `_window_stack`, así que el swipe/tap encolaba el refresh (flash e-ink) pero no repintaba la página siguiente. La paginación era correcta (4 páginas a 1400 px), por lo que no era un fallo de MuPDF | Diagnóstico por SSH en Kindle PW5 / KOReader v2026.07: `modes` 1236×1648, `virtual_size` 1248×3296 (doble búfer); `logger` sin tracebacks; taps despachaban `open_hn:*`; artículos en `ReaderUI`; RAM 102 MB libres / 154 MB disponibles | Alto (dashboard inutilizable: no se puede leer la lista HN) | ✔ resuelta (repo 0.3.1, validado en dispositivo) | `Shell:init` asigna `body.dialog`, `body.show_parent` y `body.htmlbox_widget.dialog` al `Shell`; eliminadas las auto-asignaciones en dashboard/article; invariante y smokes reescritos (destino de repintado = widget superior). Re-test en Kindle PW5 PASS (navegación restablecida). Siguiente: refactor de cuerpo nativo |
| 2026-11-16 | F11 (UI nativa) | Sustitución del cuerpo HTML del dashboard por widgets nativos + `ScrollableContainer`; se conserva el shell nativo (TitleBar/ActionBar) y se elimina `dashboard_html.lua`/`dashboard_css` | Solicitud explícita tras el bug de scroll: el body HTML paginado dependía de `page_count`/gestos poco fiables en e-ink; el hotfix 0.3.1 demostró que el repintado era el fallo, pero la UI nativa elimina esa clase de problema y añade pan/scrollbar | Medio (reescritura de la capa de vista; paridad visual/ergonómica validada en dispositivo) | ✔ resuelta (repo 0.4.0; 11.6 PASS en PW5 2026-11-16) | Modelo puro + builder nativo; smokes reescritos; instanciación con módulos reales v2026.07.1 PASS (contenido 1200×2380 en viewport 1236×1400). F12 (article_view) y F13 (gates finales) quedan como fases siguientes |
| 2026-11-16 | F12 (fallback de artículos) | El plan inicial (ScrollableContainer + HtmlBoxWidget a altura natural) se descarta por memoria: un artículo real de 72 KB produce 99 páginas a 1400 px (~138 600 px, ~166 MB de bitmap) y `getSinglePageHeight()` no devuelve la altura de contenido en HTML | Medición con MuPDF v2026.07.1 sobre HTML generado por `MdToHtml`; el fallback es raro porque `ReaderUI` es la vía principal | Medio (cambio de diseño respecto al plan, pero evita OOM y mantiene el objetivo de scroll nativo) | ✔ resuelta (repo 0.4.1; 12.5 PASS en PW5 2026-11-16) | Pager paginado propio (`ui/article_html_pager.lua`) con pan/swipe/tap/teclas; retirado `ScrollHtmlWidget`; flag `ui_force_article_fallback` para validación en device |
| 2026-11-16 | F13.8 (deuda ReaderUI) | Deuda documentada: al salir del lector nativo se volvía al explorador de archivos, no al dashboard | Decisión del usuario en F13: incluir la corrección antes de cerrar el MVP | Medio (UX de retorno; riesgo de solapar shells si se gestiona mal) | ✔ resuelta (repo 1.0.0; PASS en PW5 2026-11-16) | `Dashboard` mantiene su shell bajo `ReaderUI`; `ArticleView:will_open_in_reader` y `doc.on_fallback` gestionan el cierre solo en fallback; `openInReader` devuelve `false` y ya no bloquea el fallback; smoke cubre los tres caminos |
| 2026-11-16 | F14 (post-MVP) | Reapertura del contrato tras el cierre formal del MVP: Fase 14 para los 5 ítems de `REVIEW.md` con release **2.0.0** (eliminación de digest = breaking change). Además se detecta que el “crash de weather” convive con un defecto funcional: `weather_lat`/`weather_lon` nunca se guardan ni cargan (`config.lua:24-25,154-162,182-190`) | Solicitud explícita del usuario (`REVIEW.md`) + análisis de causa raíz con codebase-memory y código de KOReader | Medio (trabajo adicional post-MVP; cambio de versión mayor; retoques en renderer compartido y persistencia de artículos, con migración de `.md.html`) | ✔ resuelta (repo 2.0.0) | F14.1–F14.5 ejecutados: menús/coords, digest eliminado, enlaces en documento con migración de `.md.html`, link cards persistentes, docs y zip 2.0.0. Gates repo PASS y matriz en Kindle PW5 PASS (confirmada por el usuario); §10 |
| 2026-11-16 | F15 (post-2.0.0) | Reapertura del contrato por 2 nuevos ítems de `REVIEW.md`: iconos de la pantalla anterior visibles en la banda del título y falta de ruta de descarga arbitraria. El "Documents subdir" existente solo acepta un segmento bajo el root de documentos (sanitizado sin `/`), por lo que no cubre rutas absolutas/anidadas | Captura del usuario + análisis de `ui/shell.lua`, `titlebar.lua`/`uimanager.lua` de KOReader y `lib/paths.lua`/`config.lua`/`menus.lua`; decisión explícita del usuario: absoluta+anidada, opción visible y **sin migración** | Medio (capa de pintado compartida por dashboard y fallback; nueva clave de config y cambio de root que re-descarga artículos) | ✔ resuelta (F15.1–F15.3, repo + Kindle PASS 2026-11-16) | Fondo opaco en `Shell:paintTo`, `show_parent` en TitleBar, `custom_content_dir` con sanitizer absoluto y resolución en `paths.lua`, menú y mensajes, smokes `shell_paint`/`paths` e invariantes. Matriz PW5 PASS confirmada por el usuario; §10 |
| 2026-11-16 | F15.4 (selector nativo) | El ajuste de carpeta custom se configuraba escribiendo la ruta en un `InputDialog`; el usuario pidió usar la actividad interactiva de KOReader para elegir directorios | Solicitud explícita; `PathChooser` (`ui/widget/pathchooser.lua`) es el selector nativo de directorios en KOReader v2026.07.1 y ya incluye creación de carpetas; decisiones: sin entrada manual, Reset en menú, sin cambio de versión | Bajo/medio (cambio acotado a `ui/menus.lua`, mensajes y smokes; el flujo de validación/persistencia existente se reutiliza) | ✔ resuelta (repo 2.1.0); ⏸ verificación en Kindle | `PathChooser` en modo solo-directorio + helper compartido + entrada Reset + `path_reset`; stub y smokes nuevos. Pendiente: matriz PW5 (selector, long-press, Reset) en §10 |
| 2026-11-16 | F16 (tipografía) | DESIGN.md pide Literata + Inter; se usan `NotoSerif-Regular/Bold.ttf` y `NotoSans-Regular/Bold.ttf` de KOReader | No están en el dispositivo; empaquetarlos exigiría instalarlos en `koreader/fonts` y rompería el autocontenido del plugin | Medio (fidelidad tipográfica aproximada, jerarquía serif/sans conservada) | ✔ resuelta (decisión del usuario) | `Theme.face` con fallback a `cfont`; registrado en README/CHANGELOG |
| 2026-11-16 | F16 (color) | Hairline `#E5E5E5` → `Blitbuffer.COLOR_GRAY_E` (`#EEEEEE`) | Paleta discreta de 8 bits; evita alfa/dithering y refrescos desiguales | Bajo (diferencia de 9/255 imperceptible en e-ink) | ✔ resuelta | `Theme.color.hairline`; secundario `#666666` exacto con `COLOR_GRAY_6` |
| 2026-11-16 | F16.9 (dispositivo, defecto) | `Tools → Kindle Home` no abría: `ERROR ... ui/shell.lua:73: attempt to call method 'getSize' (a nil value)` | `DashboardHeader:new` devolvía una tabla plana (`[1]`, `dimen`) sin `getSize`/`paintTo`; los smokes solo comprobaban callbacks y nunca pintaban el árbol | Alto (dashboard inutilizable en dispositivo) | ✔ resuelta (repo 2.2.0) | Header convertido en `InputContainer:extend` con `init()` que asigna `self[1]` y `self.dimen`; guard en `Shell` con fallback a `TitleBar`; smoke exige `getSize`/`paintTo` y caso de fallback; render real del Shell sin errores. Pendiente re-verificación en Kindle |
| 2026-11-16 | F16.10 (dispositivo, defecto) | KOReader se cerraba al primer toque tras abrir el dashboard: `widgetcontainer.lua:83: attempt to call method 'handleEvent' (a nil value)`, con repetición de `propagateEvent`/`handleEvent` | `BatteryGlyph` era una tabla plana (`getSize`/`paintTo`) sin `handleEvent`; `WidgetContainer:propagateEvent` recorre todos los hijos del hero y falla en la batería con cualquier gesto | Alto (app inutilizable al interactuar) | ✔ resuelta (repo 2.2.0) | `BatteryGlyph` ahora `Widget:extend` con `init`; smoke con walker `handleEvent` en todo el árbol (prueba negativa reproduce el fallo) e invariante nuevo; pendiente re-verificación en Kindle |
| 2026-11-16 | F16 (nav) | TODO'S/STORE son placeholders visuales con aviso «Coming soon» | Fuera de alcance del rediseño (no existen modelos/pantallas) | Bajo (pestañas no funcionales por diseño) | ✔ resuelta (decisión del usuario) | `kh:nav:todos|store` → `InfoMessage`, pestaña activa no cambia |
| 2026-11-16 | F16 (pager) | Cambio de página reconstruye el shell (un refresco de pantalla) en lugar de mutar sola la tarjeta | Los widgets nativos no tienen visibilidad conmutables; reconstruir reutiliza `last_state` (sin refetch) | Medio (flash por página, aceptable en e-ink) | ✔ resuelta (repo) | `Dashboard:set_hn_page` → `show({state=...})`; verificar en Kindle |
| 2026-11-18 | F19.1 (menú) | `REVIEW.md` + `main.lua`/`ui/menus.lua`/KOReader v2026.07.1 en `/usr/lib/koreader` | Tools abría un submenú en lugar del dashboard; el engranaje abría `ui.menu:onShowMenu()` (menú global), no los ajustes del plugin | Análisis PASS | Decisión del usuario: una entrada directa y ajustes en `TouchMenu` de una pestaña dentro del dashboard; el repintado por cambios de ajuste se difiere hasta cerrar el menú para no taparlo con un Shell nuevo | ✔ resuelta en repo 2.4.0; pendiente matriz PW5 |
| 2026-11-18 | F19.2 (feedback) | Linux dev + `main.lua`/`ui/dashboard.lua` | `InfoMessage` con `timeout=1` sin `forceRePaint` precedía un `Dashboard:refresh` síncrono: el aviso no llegaba a pintarse; el hero solo mostraba `Updated`/`Cached` | Análisis PASS | Decisión: estado `refreshing` en el modelo/hero + repintado cache-first antes del fetch; sin duplicar avisos de error (`refresh_hint`) | ✔ resuelta en repo; pendiente comprobar en dispositivo con WiFi on/off |
| 2026-11-18 | F19.3 (iconos) | KOReader v2026.07.1 `imagewidget.lua:203-227` + NanoSVG | `next-inverse.svg`/`dashboard-inverse.svg` son blancos y `IconWidget` los aplana sobre blanco por defecto → invisibles sobre botón/pestaña negra | Análisis PASS | Renderizado SVG validado con `libkoreader-nnsvg` (64×64); corrección: `alpha=true` en iconos invertidos y assets `<path>` sin `transform` | ✔ resuelta en repo; pendiente comprobar contraste en PW5 |
| 2026-11-18 | F19.4 (pager) | `ui/widget/stories_card.lua`/`ui/dashboard.lua` | `build_pager` solo creaba el botón siguiente y el dashboard solo cableaba `on_next_page` | Análisis PASS | Decisión del usuario: wrap simétrico; pager oculto con una sola página | ✔ resuelta en repo; pendiente matriz PW5 |
| 2026-11-18 | F19.7 (engranaje) | Kindle PW5 + `crash.log` (v2026.07) y KOReader v2026.07.1 en `/usr/lib/koreader` | El gear no mostraba los ajustes: solo un recuadro diminuto. `crash.log` confirmaba `actions dispatch action=settings` sin errores; la causa era la forma del `tab_item_table` de 2.4.0 | Análisis PASS | Decisión: pasar el array de secciones directamente como pestaña (API real de `TouchMenu`), sin `item_table` anidado; añadir guard y aserción en el smoke | ✔ resuelta en repo 2.4.1; pendiente comprobar en PW5 |
| 2026-11-18 | F20.1/20.2 (modal) | Captura PW5 con 2.4.1 + solicitud del usuario | Los ajustes ocupaban todo el ancho y quedaban pegados al borde superior | Decisión con el usuario: tarjeta al 80%, dashboard visible, cierre fuera/flecha/Back, sin X | Nuevo `ModalPanel` y `FrameContainer`; corrección del centrado interno de `TouchMenu` y del cierre outside | ✔ implementado en repo 2.5.0; pendiente aprobación visual en PW5 |
| 2026-11-18 | F20.3/20.4 (gates/docs) | Linux dev (repo), `lua5.1` | El smoke de menús usaba un `TouchMenu` stub sin `ges_events`/`getSize` y el stub de `device` no exponía `getHeight` | Ajustar stubs y añadir smoke específico del modal; ampliar invariantes | 17 smokes PASS, incluido `modal_panel`; guard de ancho 0.8 y borde | ✔ resuelta en repo 2.5.0; superada por F21 (el usuario rechazó la tarjeta) |
| 2026-11-18 | F21.1 (menú nativo) | Captura PW5 de 2.5.0 + `readermenu.lua:390-432` y `touchmenu.lua:953` en `/usr/lib/koreader` | El usuario rechazó la tarjeta flotante al 80% y pidió el patrón nativo de KOReader para modales de opciones de plugins | Análisis PASS | Decisión con el usuario: `TouchMenu` a ancho completo en `CenterContainer{covers_header=true, ignore="height"}`; cierre nativo por `TapCloseAllMenus`/flecha/Back; bump a 2.6.0 | ✔ resuelta en repo 2.6.0; pendiente aprobación visual en PW5 |
| 2026-11-18 | F21.2/21.3 (gates) | Linux dev (repo), `lua5.1` | El guard de invariantes y los smokes comprobaban la tarjeta (ancho 0.8, `modal_panel`, `onTapOutside`) | Invertir el guard y reescribir las aserciones del smoke: contenedor nativo, ancho 1200, handler `TapCloseAllMenus` y rutas de cierre | 16 smokes PASS; se eliminan `modal_panel.lua` y su smoke | ✔ resuelta en repo; pendiente matriz PW5 |
| 2026-11-18 | F22 (cabecera/pager) | Captura PW5 + `ui/widget/dashboard_header.lua`/`stories_card.lua` | La fila de la cabecera no insertaba el margen izquierdo (título en x=0, iconos a `width-2*margin`) y no se centraba en la banda; los iconos nativos tenían viewBox/trazo distintos. La altura de Top Stories seguía al contenido, así que el paginador subía en la última página corta | Análisis PASS; decisión del usuario: assets normalizados y relleno hasta el fondo de la tarjeta | ✔ implementado en repo 2.7.0; pendiente matriz PW5 |
| 2026-11-26 | F32 (UX, release 2.15.0) | Tres comentarios de revisión: `cre.render.reload` era un documento con badge (no dos flechas en ciclo), la tarjeta de TODO'S dejaba un hueco bajo la lista y el due date exigía escribir la fecha completa | Solicitud explícita del usuario; se reutiliza el patrón ya validado en Top Stories (`apply_fill`) y un modal híbrido (presets + `DateTimeWidget` nativo) en vez de sustituir el campo | Bajo/medio (solo capa de vista; se conserva el campo `YYYY-MM-DD` y su validación canónica; el picker degrada a presets si el módulo falta) | ✔ resuelta en repo; ⏸ matriz PW5 | Asset `action/refresh.svg` en ambas cards, `TodosCard.apply_fill` aplicado **después** de medir (nunca durante las probes) y fila Hoy/Mañana/+1 semana + Pick…/Clear; guards y smokes ampliados |
| YYYY-MM-DD | F0/0.x | (ej.) Se cambió ruta de cache | (motivo) | (bajo/medio/alto) | ⏸ diferida / ✔ resuelta | (acción tomada o pendiente) |

## 10) Ledger de verificación (plantilla)

> Registrar cada ejecución relevante de verificación (por fase, regresión o pre-release).

| Fecha | Fase | Entorno | Qué se verificó | Resultado | Evidencia / notas | Flakes / pendientes |
|---|---|---|---|---|---|---|
| 2026-11-15 | Cambio de alcance (sin RSS) | Linux dev (repo) | Búsqueda `rss/RSS/FeedItemView/open_rss/articles/rss` en repo; revisión de `config.lua`, `paths.lua`, `README.md`, `PLAN.md` tras R1–R5 | PASS | `grep` sin coincidencias en `kindlehome.koplugin/README.md/AGENTS.md`; claves/rutas RSS removidas. Sin runtime KOReader en este entorno. | Gates previos siguen pendientes: verificación F1 en Kindle real y cierre/ledger F2 (§6 F1/F2) |
| 2026-11-15 | F3 (impl. base) | Linux dev (repo) | Sintaxis Lua (`luac -p`) de módulos nuevos/modificados F3 (`lib/render/md_to_html.lua`, `lib/article_store.lua`, `ui/actions.lua`, `ui/article_view.lua`, `ui/dashboard.lua`, `main.lua`, `lib/config.lua`); revisión de wiring y contratos (escape/sanitización básica links, atomic write, rutas internas, open_in_reader flag off) | PASS (sintaxis/wiring estático) | Sin runtime KOReader en entorno; no valida `UIManager/ScrollHtmlWidget/ReaderUI` en dispositivo. | Pendiente: verificación funcional F3 + gates F1/F2 en KOReader (Kindle objetivo) y registro de resultados |
| 2026-11-15 | F4 (impl. base) | Linux dev (repo) | Sintaxis Lua (`luac -p`) de módulos F4/nuevos o modificados (`lib/wmo.lua`, `lib/geocoding.lua`, `lib/weather.lua`, `lib/weather_state.lua`, `ui/menus.lua`, `ui/dashboard.lua`, `main.lua`) y revisión estática de contratos (cache-first/stale vía `refresh/cache`, uso de `lib/http`, presupuesto/reentrada, mensajes UI breves, sin secretos en logs) | PASS (sintaxis/wiring estático) | Sin runtime KOReader ni red real/Kindle en entorno; no valida Open-Meteo/geocoding en dispositivo, prompts WiFi, ni render/timings en e-ink. | Pendiente: verificación funcional F4 (ubicación válida/inválida, online/offline, TTL, caché vigente/expirada, geocoding OK/fail) y gates F1–F3 en KOReader (Kindle objetivo) |
| 2026-11-15 | F5 (impl. base) | Linux dev (repo) | Sintaxis Lua (`luac -p`) de módulos F5 nuevos/modificados (`lib/hnmd.lua`, `lib/hnmd_state.lua`, `ui/menus.lua`, `ui/dashboard.lua`, `main.lua`, `ui/actions.lua`) y revisión estática de contratos (HTTP vía `lib/http.lua` con Bearer opcional/retry transitorio sin 401, cache-first/stale/envelope, rutas/actions Lua, persistencia atómica artículos HN, API key enmascarada en UI y no registrada en logs, manejo Ask HN/url null sin fetch externo, 5.10 pospuesto) | PASS (sintaxis/wiring estático) | Sin runtime KOReader/Kindle ni endpoint hnmd real verificado en dispositivo; no valida 200/401/503 warming_up en vivo, UI e-ink, prompts/refresh behavior, ni lectura/persistencia en filesystem objetivo. | Pendiente: verificación funcional F5 y gates F1–F4 en KOReader (Kindle objetivo), registrar evidencia y actualizar estado de cierre |
| 2026-11-15 | F6 (impl. base) | Linux dev (repo) | Sintaxis Lua (`luac -p`) de módulos F6 nuevos/modificados (`lib/digest.lua`, `lib/article_store.lua`, `ui/dashboard.lua`, `main.lua`) y revisión estática de contratos (digest desde estado cache-first con parciales, persistencia atómica `digest/YYYY-MM-DD.md/.html`, acciones Lua `generate_digest`/`open_digest:<date|latest>`, retorno a dashboard, reutiliza `MdToHtml`/`article_view`, sin fetch adicional bloqueante dedicado, 6.5 detrás de flag existente) | PASS (sintaxis/wiring estático) | Sin runtime KOReader/Kindle en entorno; no valida render e-ink/MuPDF, navegación/retorno real, parciales con datos reales, ni reapertura tras regeneración en dispositivo. | Pendiente: verificación funcional F6 y gates F1–F5 en KOReader (Kindle objetivo), registrar evidencia y actualizar estado de cierre |
| 2026-11-15 | F7 (impl. base) | Linux dev (repo) | Sintaxis Lua (`luac -p`) de módulos F7 nuevos/modificados (`ui/messages.lua`, `ui/menus.lua`, `ui/dashboard.lua`, `main.lua`, `lib/config.lua`, `lib/weather_state.lua`, `lib/hnmd_state.lua`, `ui/article_view.lua`, `lib/hnmd.lua`, `lib/weather.lua`, `lib/geocoding.lua`) y revisión estática de contratos (menú completo + toggles/TTLs/presupuesto, Dispatcher `kindlehome_show_dashboard` idempotente documentado, refresh cache-first condicionado TTL/red/presupuesto con reentrada/indicador breve, mensajes centralizados, límites http/bytes/budget/items aplicados, sin secretos en logs/UI) | PASS (sintaxis/wiring estático) | Sin runtime KOReader/Kindle en entorno; no valida gestos/Profiles/prompts WiFi reales, comportamiento de refresh en dispositivo, ni UX e-ink. | Pendiente: verificación funcional F7 y gates F1–F6 en KOReader (Kindle objetivo), registrar evidencia y actualizar estado de cierre |
| 2026-11-15 | F8 (repo prep 8.1–8.5) | Linux dev (repo) | `luac -p` PASS en todos los `kindlehome.koplugin/**/*.lua` (22 archivos); auditoría estática: sin logging de `hnmd_api_key`/Authorization/payloads sensibles (logger estructurado por módulo/evento), API key enmascarada en UI/menús; revisión de contratos (HTTP vía `lib/http.lua`, retries sin 401, cache-first/stale, atomic writes/quarantine, rutas canónicas, mensajes centralizados). Bump `_meta.lua` a `0.1.0`, creación de `README.md` actualizado y `CHANGELOG.md`, generación de `kindlehome.koplugin-v0.1.0.zip` (contenido verificado: solo `kindlehome.koplugin/`). | PASS (preparación repo/estática) | No sustituye verificación Kindle. Defaults/budgets/TTLs sin cambios por falta de medición en dispositivo. 8.6 diferido. | Pendiente: ejecutar matriz F1–F8 en Kindle real (incl. 401/503/timeout/parse/too_large/offline inestable, geocoding/TTL, caché corrupta, digest/lectura/persistencia, Dispatcher/gesto/Profile, refresh_on_open/reentrada, performance, instalación desde zip), registrar evidencia FW/KOReader/logs y cerrar gates |
| 2026-11-15 | F8/8.1 (carga en Kindle) | Kindle PaperWhite 5 — KOReader v2026.03 (LuaJIT) | Carga inicial del plugin instalado en `/mnt/us/koreader/plugins/kindlehome.koplugin/` (copia verificada byte a byte; estructura plana `main.lua`/`_meta.lua`/`lib`/`ui`) y lectura de `crash.log` | **FAIL** (v0.1.0) | `11/15/26-16:36:23 WARN Error when loading plugins/kindlehome.koplugin/main.lua error loading module 'lib/paths' … paths.lua:55: unexpected symbol near '~'`; `/mnt/us/koreader/cache/kindlehome` inexistente; sin entrada en Tools ni en Plugin management → User plugins (evidencia de que `init()` no corrió) | Corregido en repo (0.1.1); pendiente reinstalar y repetir carga |
| 2026-11-15 | F8/8.5 (gate Lua 5.1) | Linux dev (repo) | `luac5.1 -p` sobre los 22 `.lua` del plugin (reproduce el fallo del dispositivo en `lib/paths.lua:55`), ejecución de `scripts/check_lua51.sh` tras el fix y prueba negativa con archivo sintético (`a ~ b`) para validar exit≠0 | PASS (tras fix) | Antes: `luac5.1: lib/paths.lua:55: unexpected symbol near '~'`. Después: `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`. Prueba negativa: `FAIL: …/bitwise_bad.lua` + `'<eof>' expected near '~'`, exit=1. Nota: el `luajit` 2.1 de este host acepta `~` (build no representativo) y el `luac` del sistema es 5.5; ninguno sirve como gate | Confirmación en Kindle de carga sin `WARN` (pendiente). Hash verificado determinista entre Lua 5.1 y 5.5 con multiplicador `65599` (con `16777619` el producto supera 2^53 y divergía en dobles) |
| 2026-11-15 | F8/8.1 (interacción dashboard) | Kindle PaperWhite 5 — KOReader v2026.07, LuaJIT 2.1.1783773675 | Abrir dashboard (menú Tools y estado cacheado), swipe/tap, abrir artículo; revisión de `crash.log` | **FAIL** (v0.1.1) | `crash.log` líneas 6001/6153/6284: `./luajit: frontend/ui/widget/scrollhtmlwidget.lua:182: attempt to index field 'dialog' (a nil value)` justo tras `[KindleHome] module=dashboard event=shown`; memoria 474 MB total / 15 MB libres / swap 127/127; HN 200 con 10 items tras guardar API key; `weather=configure_location` | Corregido en repo 0.1.2; **pendiente re-test en dispositivo** (swipe/tap 4 direcciones, barra, artículo, digest) |
| 2026-11-15 | F9 (UI/e-ink) | Linux dev (repo) | Rediseño completo: tokens `theme.lua`, CSS em-only, dashboard HTML sin duplicados, shell fullscreen con TitleBar/ActionBar, lector en shell, menú Interface; gates `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` (dashboard, article_view, shell, action_bar) | PASS (repo/estático) | `smoke_ui.sh`: dashboard body 929 B/css 1083 B, article 110 B, shell 1200×1420, action bar 3 botones; `covers_fullscreen`, alturas y callbacks verificados en stubs | Pendiente 9.8 en Kindle PW5: capturas retrato/apaisado, legibilidad, targets, salida, ghosting, rotación; ajustar `ui_font_scale`/alturas con evidencia |
| 2026-11-15 | F9.1 (causa raíz) | Kindle PW5 — KOReader v2026.07 | Diagnóstico de texto ilegible: `font-size` absolutos en px (`dashboard.lua:237-244`, `md_to_html.lua:5-16`, `article_view.lua:127-128`) anulaban el `default_font_size` escalado por DPI (`Screen:scaleBySize(20)`); PW5 1236×1648 a 300 ppp ⇒ ~2.06 px/dp | ✔ resuelta (repo 0.2.0) | CSS migrado a unidades relativas (em) y base 26 dp escalada; tamaños nativos vía `Theme.native_size`; `ui_font_scale` aplica a HTML y barra | Confirmar en dispositivo que el cuerpo queda ≥ ~44 px y que S/M/L/XL cambia el render |
| 2026-11-15 | Gates estáticos (repo) | Linux dev | `luac5.1 -p` (22 archivos) + `scripts/check_invariants.sh` (ScrollHtmlWidget con `dialog`; sin `ui/elements/menu_items`) y prueba negativa del invariante | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; 
| 2026-11-15 | Smoke offline UI (repo) | Linux dev (`lua5.1` + módulos KOReader simulados) | `scripts/smoke_ui.sh`: construye dashboard y artículo, valida `css`/fragmento (sin `<html>`), `dialog`, callback de enlaces (`kh:refresh`, `kh:hn:<id>`, `kh:digest`, `kh:close`, `kh:back`, `kh:dashboard`) y ausencia de `kh:reader` cuando está desactivado | PASS | `OK dashboard smoke: body=1268B css=461B dispatching=4`; `OK article_view smoke: body=321B`; `OK: UI smoke tests (lua5.1)` | Render real en e-ink aún depende del re-test en dispositivo |
| 2026-11-16 | Contrato `hnmd` (backend real) | Linux dev + endpoint de producción | `GET /v1/top` (índice, `schema_version=1`), `HEAD`/`GET /v1/articles/50517488.md` y `50516473.md`, 401 sin token (`WWW-Authenticate: Bearer`) | PASS | Índice sin cuerpos con `content_status`/`content_url`/`content_length`; artículos 7938 B y 72644 B (`text/markdown`, `Content-Disposition`); `content_url` resultó origin-absolute (`/v1/...`) → resolución contra origen | `404` real y `503+Retry-After` no ejercitados (manejo genérico); sin clave API en esta máquina |
| 2026-11-16 | F10 (impl. base) | Linux dev (repo) | `check_lua51.sh`, `check_invariants.sh` (nuevos guards: `hnmd` usa `get_to_file`, `ui/` sin HTTP ni `os.remove/rename`, `article_store` solo toca `.tmp`), `smoke_ui.sh` (8 smokes: dashboard, article_view, shell, action_bar, md_render, article_download, hnmd_url, http_stream) | PASS (estático/offline) | `smoke_ui.sh`: article download (sin re-descarga, `404` conserva copia, `.tmp` limpio), md render (`h4`–`h6`/blockquote/imágenes sin `img`/escape), hnmd URL (`/v1`, relativo, cross-origin rechazado). Sin runtime KOReader/PW5 | Pendiente 10.10 en Kindle: datos reales, `ReaderUI`, progreso/anotaciones, límites y residuos `.tmp` |
| 2026-11-16 | Hotfix scroll 0.3.1 (diagnóstico) | Kindle PW5 — KOReader v2026.07 (SSH, solo lectura) | `git-rev` v2026.07; `modes` U:1236x1648p-0; `virtual_size` 1248x3296 (doble búfer, no usar); md5 de `scrollhtmlwidget.lua`/`htmlboxwidget.lua`/`mupdf.lua` idénticos a .07.1; layout del dashboard 1236x1400 → `pages=4`/`usedH≈4139` en device y en repo; `crash.log` sin `[KindleHome]` errors; `settings/kindlehome.lua` con `ui_fullscreen=true`; `gestures.lua` sin swipes globales de pantalla completa | FAIL funcional pre-fix / diagnóstico PASS | Pruebas manuales: sin scrollbar aparente, 1 titular visible y cortado, tap/swipe/flick no avanzan, sí parpadea; barra de acciones visible; artículos abiertos en `ReaderUI` (`opened_in_reader`) | Re-test 0.3.1 en Kindle PW5 PASS (2026-11-16): flick/tap avanzan de página |
| 2026-11-16 | Hotfix scroll 0.3.1 (repo) | Linux dev | `check_lua51.sh`, `check_invariants.sh` (nuevo guard: `Shell` debe cablear `body.dialog`/`body.show_parent`; prohibida auto-asignación de `dialog`), `smoke_ui.sh` (dashboard/article/shell verifican `dialog == shell` y `show_parent == shell`) | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (top-level repaint target, menu registration, streamed downloads)`; 8 smokes PASS | Evidencia en Kindle 2026-11-16: navegación dashboard PASS (flick/tap); rotación y fallback pendientes |
| 2026-11-16 | F11 (repo) | Linux dev + KOReader v2026.07.1 (LuaJIT, módulos reales) | `check_lua51.sh`, `check_invariants.sh` (dashboard sin HTML, cuerpo con `ScrollableContainer`, sin `dashboard_html.lua`), `smoke_ui.sh` (modelo 10 filas, viewport 1200×1400, hijo único 1170, 11 taps, `cropping_widget`); instanciación real del cuerpo con 10 HN + clima + digest | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (native dashboard scroll, …)`; `OK dashboard smoke: model rows=10 native viewport=1200x1400 taps=11`; real: `body 1236x1400, content 1200x2380` | 11.6 validada en Kindle PW5 el 2026-11-16 (usuario: pan/flick, taps, rotación OK) |
| 2026-11-16 | F12 (repo) | Linux dev + KOReader v2026.07.1 (LuaJIT, módulos reales) | `check_lua51.sh`, `check_invariants.sh` (sin `ScrollHtmlWidget`, pager con `HtmlBoxWidget`+`VerticalScrollBar`), `smoke_ui.sh` con 9 smokes (incluye `article_pager.lua`); instanciación real del pager con 200 párrafos | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (native scroll bodies, …)`; `OK article pager smoke: pages=3 pan/swipe/tap/keys + single page`; real: `pager pages=41`, `swipe page=true`, `ratio page=true` | Falta 12.5 en Kindle (flag dev, gestos, sin regresión ReaderUI) |
| 2026-11-16 | F13 (repo) | Linux dev | `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` (9 smokes) tras retorno desde `ReaderUI`; `_meta.lua` 1.0.0, `CHANGELOG.md`, `README.md` y zip preparados | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK desktop smoke ... reader return OK`; `OK dashboard smoke ...`; `OK article pager smoke ...` | Falta matriz en Kindle (13.2–13.7) e instalación limpia desde zip |
| 2026-11-16 | F13 (dispositivo, cierre MVP) | Kindle PaperWhite 5 — KOReader v2026.07 / 1236×1648, desde zip `kindlehome.koplugin-v1.0.0.zip` | Matriz completa: instalación limpia y carga sin `Error when loading`; pager de artículos con `ui_force_article_fallback` (swipe/tap/pan/barra, Back/Close); retorno desde `ReaderUI` al dashboard; UI/e-ink (retrato/apaisado, S–XL, salida, ghosting); descargas reales y 404/offline/401/503/timeout; caché corrupta, `too_large`, budget; clima, digest, menús/Dispatcher/`refresh_on_open`; rendimiento, sin secretos en logs | **PASS** (confirmado por el usuario) | Usuario: “funciona correctamente todo”. Gates estáticos y 9 smokes PASS sobre el artefacto 1.0.0. Criterios §11 y checklist 8.1–8.5 cerrados | Ninguno bloqueante; 8.6 y 5.10 quedan diferidos post-MVP |
| 2026-11-16 | F14 (análisis de plan) | Linux dev (repo) + codebase-memory MCP | Revisión de `REVIEW.md` y verificación de los supuestos del plan contra código/plugin: causa raíz de `prompt_text` (`ui/menus.lua:57` + `buttontable.lua:64,82`), allowlist de coords en `config.lua`, inventario de digest, `render_derived` con mtime (`article_store.lua:161-163`), paths de `save` vs canónico, y comportamiento cache-first de `ensure_local` (sin `force`) | PASS (análisis) | Análisis estático y lectura de `/usr/lib/koreader`; decisiones cerradas en §2; base de F14 en §6/§9 | Ejecución registrada en la fila siguiente; queda matriz Kindle |
| 2026-11-16 | F14 (repo, release 2.0.0) | Linux dev (repo) | `check_lua51.sh`, `check_invariants.sh`, `smoke_ui.sh` sobre 2.0.0: 12 smokes (dashboard sin digest, action bar de 2 botones, renderer con enlaces y marca de migración, config de coordenadas, menús sin huecos `nil`, link card + migración de `.md.html`, y descarga cache-first sin re-descarga) | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (native scroll bodies, top-level repaint target, menu registration, streamed downloads)`; `OK: UI smoke tests (lua5.1)` | Matriz Kindle PW5 PASS (confirmada por el usuario 2026-11-16); evidencia en la fila siguiente |
| 2026-11-16 | F14 (dispositivo, cierre 2.0.0) | Kindle PaperWhite 5 — KOReader v2026.07, desde zip `kindlehome.koplugin-v2.0.0.zip` | Matriz F14: menús Weather/Documents subdir sin crash y coordenadas persistentes tras reinicio; digest ausente en UI; fallo forzado → link card con URLs; tap de enlaces → Copiar/QR/navegador; lectura normal sin regresión; instalación limpia y `crash.log` sin `Error when loading` ni tracebacks | **PASS** (confirmado por el usuario) | Usuario: “verificado en kindle”. Los 5 ítems de `REVIEW.md` quedan cerrados; artefacto 2.0.0 instalado desde zip | Ninguno bloqueante; 8.6 y 5.10 siguen diferidos |
| 2026-11-16 | F15 (análisis) | Linux dev (repo) + KOReader v2026.07.1 en `/usr/lib/koreader` + captura del usuario | Confirmación de causa raíz del header: `TitleBar` = `OverlapGroup` sin background, `VerticalGroup` pinta solo hijos, `ScrollableContainer` blits solo el cuerpo, `covers_fullscreen` evita repintar debajo y `beforePaint` no limpia framebuffer; inventario de consumidores de `documents_root()` y de la configuración de rutas | PASS (análisis) | Captura: iconos de la barra anterior (llave/lupa/menú) y doble línea en la banda del título. Decisiones cerradas: absoluta+anidada, sin migración | Implementación registrada en §6 F15; verificación abajo |
| 2026-11-16 | F15 (repo, release 2.1.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards: fondo opaco del Shell, `show_parent` del TitleBar, ruta sanitizada en config y resuelta en paths, sin root hardcodeado en `ui/`) y `smoke_ui.sh` con 15 smokes: nuevos `shell_paint.lua` (paintRect opaco 1200×1600) y `paths.lua` (custom/absoluta/anidada, fallback legacy/dir, rutas canónicas, `atomic_write` sin `.tmp`), más `config.lua`/`menus.lua` ampliados y `shell.lua` con `show_parent`/refresco `full` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (native scroll bodies, opaque shell, top-level repaint target, menu registration, streamed downloads, safe content root)`; `OK: UI smoke tests (lua5.1)` con 15 smokes | Pendiente: matriz en Kindle PW5; ver fila siguiente |
| 2026-11-16 | F15 (dispositivo, cierre de F15.1–F15.3) | Kindle PaperWhite 5 — KOReader v2026.07, desde zip `kindlehome.koplugin-v2.1.0.zip` | Matriz F15: captura del header sin iconos de la pantalla previa en dashboard y fallback; Custom content folder con ruta absoluta/anidada, rechazo de inválidas, persistencia tras reinicio, descarga en la nueva ruta, archivos antiguos intactos, caché en `<DataDir>`, 404 sin borrado, `crash.log` sin `Error when loading` ni tracebacks | **PASS** (confirmado por el usuario) | Usuario: “el punto anterior ya está probado y funciona”. F15.1–F15.3 cerradas en dispositivo | Ninguno bloqueante; F15.4 (selector nativo) queda registrada abajo |
| 2026-11-16 | F15.4 (análisis) | Linux dev (repo) + KOReader v2026.07.1 en `/usr/lib/koreader` | Inventario de selectores nativos: `ui/widget/pathchooser.lua:13-22,94-153` (modo solo directorio, `onConfirm(path)` canónico sin slash, se cierra solo, sin `onCancel`, New folder vía long-press en home), `ui/downloadmgr.lua:39-57`, `apps/filemanager/filemanagerutil.lua:374-440`; revisión de usos en plugins reales (coverimage/bookshortcuts/texteditor/cloudstorage) | PASS (análisis) | Decidido: `PathChooser` directo + entrada Reset separada + sin entrada manual + sin bump de versión | Implementación en §6 F15.4; verificación abajo |
| 2026-11-16 | F15.4 (repo) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevo guard: `ui/menus.lua` debe usar `ui/widget/pathchooser` y ofrecer Reset) y `smoke_ui.sh`: stub de `ui/widget/pathchooser` con 4 pickers; modo solo directorio, ruta inicial (activa/custom), confirmar/rechazar, no escritura, reset y callback del menú (resetea `last_test_doc` y refresca el dashboard); mensajes `path_invalid`/`path_saved`/`path_unwritable`/`path_reset` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (…, safe content root)`; `OK menus smoke: 6 dialogs, 4 folder pickers, no nil button holes`; 15 smokes PASS | Pendiente: matriz en Kindle PW5 (fila siguiente) |
| 2026-11-16 | F15.4 (dispositivo) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.1.0.zip` regenerado | Abrir **Custom content folder** abre el selector nativo; navegar y elegir carpeta por long-press (o tap en no táctil) guarda y persiste tras reinicio; **Reset** vuelve a la ruta por defecto; mensajes breves; sin borrado de archivos; `crash.log` sin `Error when loading` ni tracebacks | PENDIENTE | Artefacto pendiente de regenerar | Ejecutar matriz en PW5 antes de declarar cerrada F15.4 |
| 2026-11-16 | F16 (análisis y repo) | Linux dev (repo), Lua 5.1 + módulos reales KOReader v2026.07.1 (LuaJIT) | Implementación completa de la fase; `check_lua51.sh`, `check_invariants.sh` (nuevos guards) y `smoke_ui.sh` con 15 smokes: modelo 12 ítems → 3 páginas de 5/5/2, reloj 12/24 h, clima ampliado, header/nav/pager, `getCropRegion`, retorno desde `ReaderUI` y fallback; `weather.lua` con URL `forecast_days=2`, normalización y `Wmo.to_icon`; render de la tarjeta con widgets reales a 1236×1648 escalado PW5 | PASS (repo/render) | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1`; `OK: plugin invariants (..., sharp dashboard widgets)`; `OK: UI smoke tests (lua5.1)`; `OK dashboard smoke: pages=3 rows=6 nav=3 viewport=1200x1294`; corregidos desborde del hero (huecos entre columnas) y centrado de la nav activa | Matriz en Kindle PW5 pendiente; iconos SVG validados como XML (render real de SVG no ejecutado en este entorno) |
| 2026-11-16 | F16 (dispositivo, 1er intento) | Kindle PaperWhite 5 — KOReader v2026.07, zip 2.2.0 inicial | Abrir dashboard desde Tools → **FAIL**: `shell.lua:73: attempt to call method 'getSize' (a nil value)`; `crash.log` sin tracebacks previos de carga | FAIL (bloqueante) | `11/16/26-17:16:39 ERROR An error occurred while executing handler kindlehome:onKindlehomeShowDashboard`; el `state_built` sí se completaba | Corregido en repo (F16.9); zip 2.2.0 regenerado; repetir matriz |
| 2026-11-16 | F16 (dispositivo, 2º intento) | Kindle PaperWhite 5 — KOReader v2026.07, zip 2.2.0 corregido (header) | Abría, pero cualquier toque cerraba KOReader: `widgetcontainer.lua:83: attempt to call method 'handleEvent'`; `crash.log` con traza completa | FAIL (bloqueante) | `11/16/26-17:25:49 ERROR ... handler kindlehome:onKindlehomeShowDashboard`, `./luajit: ...widgetcontainer.lua:83` | Corregido en repo (F16.10); zip regenerado; repetir matriz |
| 2026-11-16 | F16 (dispositivo, re-verificación) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.2.0.zip` corregido | Matriz §6 F16: hero sin recortes, 5 filas/página, pager/refresh/retorno, header (ajustes/cerrar), nav placeholder, clima completo y offline/stale, rotación/S–XL, `crash.log` sin errores | PENDIENTE | Artefacto generado; sin evidencia de dispositivo aún | Ejecutar matriz antes de declarar cerrada F16 |
| 2026-11-16 | F17 (análisis) | Linux dev (repo) + captura `dashboard.png` + KOReader v2026.07.1 en `/usr/lib/koreader` | Dashboard F16 con scroll vertical no deseado: `ScrollableContainer` activo, footer "Last refreshed" recortado y gap posterior a la última sección. Cálculo con métricas reales de fuente: contenido ~1670 px vs viewport ~1426 px en PW5 a escala 1.0. Decisiones cerradas con el usuario: 4 filas, label compacto en header, scroll solo como fallback | PASS (análisis) | Ahorro estimado: 1 fila ≈ 170 px + footer/gap ≈ 95 px + gap final ≈ 25 px → contenido ≈ 1405 px | Implementación en §6 F17; verificación abajo |
| 2026-11-16 | F17 (repo, release 2.3.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards: medición antes de decidir scroll, fallback nativo, `body.fits`, 4 filas, sin footer en el body) y `smoke_ui.sh`: dashboard smoke con 3 páginas de 4, label compacto en el header, ruta fit 1200×1294 sin `ScrollableContainer` y ruta fallback forzada 1200×394 con scrollbar y nav fija | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK dashboard smoke: pages=3 rows=5 nav=3 fit=1200x1294 fallback=1200x394 taps=5`; 15 smokes PASS | Falta matriz en Kindle PW5; el render con módulos reales no se pudo completar en este entorno por dependencias de inicialización de KOReader (se conserva el cálculo del registro de análisis) |
| 2026-11-16 | F18 (análisis) | Capturas de Kindle PW5 con release 2.3.0 | El contenido aparece centrado verticalmente (hueco sobre el hero y bajo las historias) y sigue apareciendo la barra de scroll en estados offline. Causas: `LeftContainer` con altura de viewport en la ruta fit (centra el hijo) y tres avisos de conectividad simultáneos (`refresh_hint` + `weather.message` + `hn.message`) que empujan el contenido sobre el viewport | PASS (análisis) | Decisión cerrada con el usuario: opción B — 4 filas preferentes, degradar a 3/2/1 antes de scroll | Implementación en §6 F18 |
| 2026-11-16 | F18 (repo, release 2.3.1) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards: anclaje arriba-izquierda, sin `LeftContainer` centrador, degradación 4→3→2→1, dedup), `smoke_ui.sh`: árbol anclado con filler y margen, dedup de avisos, caso forzado a 3 filas con texto alto y fallback nativo con nav fija | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK dashboard smoke: pages=3 rows=5 nav=3 fit=1200x790 fallback=1200x394 taps=5`; 15 smokes PASS | Falta matriz en Kindle PW5 (con WiFi dentro/fuera, última página corta, escala S/XL y landscape) |
| 2026-11-18 | F19 (análisis) | Linux dev (repo) + KOReader v2026.07.1 en `/usr/lib/koreader` | Causas de los 4 ítems de `REVIEW.md`: submenú en Tools, `ui.menu:onShowMenu()` en el engranaje, `InfoMessage` sin repintado antes del fetch, `IconWidget` aplana iconos blancos sobre blanco y `build_pager` sin botón anterior | PASS (análisis) | Render de los 4 SVG del pager con NanoSVG 64×64; decisiones del usuario (entrada directa, TouchMenu, wrap, 2.4.0) cerradas en §6 F19 | Implementación abajo |
| 2026-11-18 | F19 (repo, release 2.4.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards de entrada directa, `TouchMenu`, alpha en invertidos, assets prev/next y cableado de feedback/pager) y `smoke_ui.sh` con 16 smokes: menús (callback directo, 2 `TouchMenu`, repintado diferido), dashboard (prev/next con wrap, `alpha`, `Updating…`, pager oculto con 1 página), más los smokes previos | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., in-dashboard settings, visible pager icons)`; `OK menus smoke: 6 dialogs, 4 folder pickers, 2 settings menus, no nil button holes`; `OK dashboard smoke: pages=3 rows=5 nav=3 fit=1200x790 fallback=1200x394 taps=5`; `OK: UI smoke tests (lua5.1)` | Falta matriz en Kindle PW5: ver fila siguiente |
| 2026-11-18 | F19 (dispositivo) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.4.0.zip` | Tools abre directo desde FileManager y Reader; engranaje abre solo los ajustes del plugin (una pestaña), toggles persisten y repintan al cerrar; `Updating…` visible con WiFi on/off antes de bloquear; flechas anterior/siguiente con wrap, ocultas con 1 página; icono de pestaña activa visible; `crash.log` sin `Error when loading` ni tracebacks | PENDIENTE | Artefacto generado; sin evidencia de dispositivo aún | Ejecutar matriz antes de declarar cerrada F19 y marcar `REVIEW.md` |
| 2026-11-18 | F19.7 (dispositivo, 2.4.0) | Kindle PaperWhite 5, KOReader v2026.07, zip 2.4.0 | Pulsar el engranaje del dashboard varias veces | FAIL (parcial) | `actions dispatch action=settings` ×5, sin `open_settings_failed` ni traceback; en pantalla solo un recuadro muy pequeño | Causa encontrada por comparación con `touchmenu.lua:659,780`: pestaña vacía; fix en 2.4.1 |
| 2026-11-18 | F19.7 (repo, 2.4.1) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (guard anti-`item_table` anidado) y `smoke_ui.sh` con el smoke de menús comprobando `#tab == #settings_items` y forma plana del tab | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., in-dashboard settings, visible pager icons)`; `OK menus smoke: 6 dialogs, 4 folder pickers, 2 settings menus, no nil button holes`; 16 smokes PASS | Falta nueva prueba en PW5 con el zip 2.4.1 |
| 2026-11-18 | F20 (repo, release 2.5.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (guard de tarjeta flotante) y `smoke_ui.sh` con 17 smokes: geometría 960/956 px, offsets 122/500, cierre por flecha/Back/toque fuera y toque dentro sin cierre | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK menus smoke: 6 dialogs, 4 folder pickers, 3 settings menus, no nil button holes`; `OK modal panel smoke: outside tap closes, inside tap is swallowed` | Falta verificación visual en PW5 |
| 2026-11-18 | F20 (dispositivo) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.5.0.zip` | Engranaje del dashboard; abrir cada subsección; toque fuera; flecha; Back; cambiar un ajuste | RECHAZADO | El usuario aportó captura y pidió el patrón nativo de KOReader | Tarjeta superada por F21; no se continúa su verificación visual |
| 2026-11-18 | F21 (repo, release 2.6.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (guard de contenedor nativo, sin tarjeta) y `smoke_ui.sh` con 16 smokes: contenedor 1200×1600 con `covers_header`/`ignore="height"`, menú a 1200 px, `TapCloseAllMenus` nativo, cierre por toque fuera/flecha/Back y repintado diferido | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK menus smoke: 6 dialogs, 4 folder pickers, 3 settings menus, no nil button holes`; `OK: UI smoke tests (lua5.1)` | Falta verificación visual en PW5 |
| 2026-11-18 | F21 (dispositivo) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.6.0.zip` | Engranaje del dashboard; menú de ajustes a todo el ancho sin tarjeta; abrir cada subsección; paginación; toque fuera; flecha; Back; cambiar un ajuste; `crash.log` sin errores | PENDIENTE | Sin evidencia de dispositivo aún | Comprobar que no hay recorte lateral al navegar y que el repintado del dashboard sigue diferido hasta cerrar |
| 2026-11-18 | F22 (análisis) | Captura PW5 + `dashboard_header.lua`/`stories_card.lua`/KOReader v2026.07.1 en `/usr/lib/koreader` | La fila de la cabecera no insertaba el span de margen izquierdo (la suma de anchos era `width-2*margin`, sin span inicial) y el `VerticalGroup` apilaba desde arriba, dejando el contenido sin centrar en la banda de 52 dp; los iconos nativos tenían viewBox 48 vs `2 2 20 20` y trazo 1.8 vs 1.5. Top Stories se dimensionaba por contenido y el filler del cuerpo iba después de la tarjeta, así que el paginador subía en la última página corta | PASS (análisis) | Decisiones del usuario (assets normalizados, relleno hasta el fondo, 2.7.0) cerradas en §6 F22 | Implementación abajo |
| 2026-11-18 | F22 (repo, release 2.7.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards de márgenes simétricos, centrado, assets de cabecera, `apply_fill` y su uso) y `smoke_ui.sh` con 16 smokes: geometría de cabecera (fila = ancho de pantalla, cierre en `width-margin`, banda centrada), filler exterior 0, tarjetas de 4 y 2 historias con la misma altura y el mismo offset Y del paginador, paginador como último bloque, degradación 4→3→2→1 y fallback con scroll intactos | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., aligned header and bottom-anchored stories pager)`; `OK dashboard smoke: pages=3 rows=5 nav=3 fit=1200x1294 fallback=1200x394 taps=5`; SVG de cabecera validados como XML | Falta matriz en Kindle PW5 |
| 2026-11-18 | F22 (dispositivo) | Kindle PaperWhite 5 — KOReader v2026.07, zip `kindlehome.koplugin-v2.7.0.zip` | Cabecera: título alineado con las tarjetas, ajustes/cerrar en el margen derecho, mismos peso/tamaño óptico, centrados verticalmente, sin hueco bajo la línea; Top Stories: flechas inmóviles al pasar a una página con 1–3 historias, degradación de filas y rotación/escala S–XL sin scroll salvo el fallback extremo; `crash.log` sin `Error when loading` | PENDIENTE | Artefacto generado; sin evidencia de dispositivo aún | Ejecutar matriz antes de declarar cerrada F22 y marcar los ítems en `REVIEW.md` |
| 2026-11-21 | F23 (repo, release 2.8.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (guards de filas configurables, `measure`/búsqueda binaria, `body.probes`, `hn_items_per_page`, `reset_page`/`reset_hn_page`) y `smoke_ui.sh` con 16 smokes: default 4 y fast path con 1 sonda, preferido 10 degradado a 3 con ≤5 sondas, fallback a 1 fila, tamaño 2 explícito, memoria de página entre `show`, refresh normal conserva y `reset_page` vuelve a 1, clamp 99→3, sin escrituras de config, y entrada de menú que guarda y resetea | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., configurable Top Stories rows and session page)`; `OK dashboard smoke: pages=3 rows=5 nav=3 fit=1200x1294 fallback=1200x394 taps=5`; `OK config smoke: optional coordinates, path safety and custom content folder`; `OK menus smoke: 7 dialogs, 4 folder pickers, 3 settings menus, no nil button holes` | Matriz Kindle PW5 PASS (2026-11-21, confirmada por el usuario) |
| 2026-11-21 | F24 (repo, release 2.9.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (rutas HTML efímeras, limpieza al cerrar y migración legacy) y `smoke_ui.sh` con 16 smokes: `article_html_path` bajo caché y determinista, descarga sin `.html` adyacente, migración de legacy con marca, link card con HTML efímero, hook de cierre de `ReaderUI` que borra el archivo y limpieza en fallback | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., ephemeral article HTML)`; `OK article_view smoke: pager body=110B reader cleanup OK`; `OK article download smoke: downloads=3`; `OK link card smoke: card=347B migrated=1478B`; `OK paths smoke: custom folder, legacy fallback, canonical paths and atomic write` | Matriz Kindle PW5 PASS (2026-11-21, confirmada por el usuario) |
| 2026-11-21 | F25 (repo, release 2.10.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (sin `<img>` y `sanitize_href` para URLs de imagen) y `smoke_ui.sh` con 16 smokes: `![alt](url)` → `<a href="url">alt</a>`, query escapada, `javascript:` degradado a texto, y HTML derivado por el store con el enlace | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., safe image links)`; `OK md render smoke: html=508B doc=1875B`; `OK article download smoke: downloads=3` | Matriz Kindle PW5 PASS (2026-11-21, confirmada por el usuario) |
| 2026-11-22 | F26 (análisis) | Contrato `openapi.yaml` v1.1.0 del backend + repo del plugin | Revisión de `/todos`, `/todos.md`, `/todos/tags`, `/todos/top` y CRUD `/todos/tasks`; decisión confirmada con el usuario: lectura+escritura, reutilizar `/todos/top` y vista propia desde la pestaña. Hallazgo: `/todos/top` no expone IDs de tarea, así que el CRUD usa además `/todos` JSON; `Http` solo soportaba GET y `article_store:ensure_local` ya tenía `opts.force` | PASS (análisis) | Plan F26.1–F26.7 aprobado; alcance cerrado | Matriz en Kindle PW5 pendiente |
| 2026-11-22 | F26 (repo, release 2.11.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards de clientes/escrituras/nav TODO'S y prohibición de `Http` en `ui/`) y `smoke_ui.sh` con 20 smokes: nuevos `todos.lua` (vista, nav, prompts, toggle/rename/delete, `force=true`), `todos_client.lua` (`/todos/top`, `/todos`, CRUD, bearer, validación), `todos_http.lua` (POST/PATCH/DELETE, 401/403, reintentos, caps, sin secretos) y `todos_state.lua` (cache hit, invalidación, stale, disabled); `dashboard.lua` actualizado para despachar `nav` y `md_render.lua`/`config.lua` ampliados | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., todos writes and nav)`; `OK todos UI smoke: model=3 tasks nav=3 writes=5`; 20 smokes PASS |Defecto latente corregido en `lib/refresh.lua:41` (`cached and is_expired(...) or true` marcaba toda caché fresca como expirada). Falta matriz en PW5 con escrituras reales |
| 2026-11-22 | F27 (análisis) | `REVIEW.md` del plugin + contrato `openapi.yaml` v1.1.0 del backend | Dos comentarios: quitar "task list" a favor de filtro por tags y añadir `details` a la tarea; revisión de ambos repos. Decisiones cerradas con el usuario: quitar solo la tarjeta Markdown TASK LISTS, campo `details` persistido en backend, chips de un tag + Todas + Sin etiqueta con filtro local, y glifo `↗` por chip para abrir el Markdown del tag | PASS (análisis) | El backend ya filtra por `tag`/`status` y sirve `/todos/tags/{tag}.md`; `details` no existía y exige cambios en Go + OpenAPI | Matriz en Kindle PW5 pendiente |
| 2026-11-22 | F27 (repo, release 2.12.0 / backend OpenAPI 1.2.0) | Linux dev (repo), `lua5.1` + `go test ./...` | Backend: `Details` en `Task`, POST/PATCH, `writeTask` con líneas indentadas y `escapeDetails`, esquemas/ejemplos OpenAPI 1.2.0 y tests nuevos (validación, render, backward compatibility del store, round-trip API). Plugin: retirada de TASK LISTS y `/todos/top`, `TagChips` con filtro local y `↗`, `details` en cliente/modelo/tarjeta con glifos `i`/`✎`, y render de líneas indentadas dentro del `<li>`. `check_invariants.sh` actualizado (sin guard de `fetch_todos_index`, nuevo guard de `kh:todos:tagdoc:`) | PASS | `go test ./...` PASS; `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., todos writes and nav)`; `OK todos UI smoke: model=3 tasks nav=3 writes=6`; 20 smokes PASS; YAML validado (OpenAPI 1.2.0, `details` presente) | Store schema se mantiene en v1 (campo aditivo `omitempty`). Falta matriz en PW5: chips, `↗` a Markdown, `details`, 401/403 y escalas |
| 2026-11-22 | F28 (análisis) | `REVIEW.md` + código del plugin + fuentes Noto/KOReader en `/usr/lib/koreader` | El usuario reporta que no puede crear/editar details y que no aparece el botón de refresco. Causas: los controles de details solo se dibujaban si `task.has_details` (`todos_card.lua`), el formulario de alta no enviaba details, los glifos `✎`/`↗` no existen en Noto Sans/Serif y el único icono de refresco vivía en `StoriesCard`, eliminada en F27. Confirmado que KOReader trae `ui/widget/multiinputdialog` (2 campos, `allow_newline`, `getFields()`) y `ui/widget/textviewer` | PASS (análisis) | Solución decidida: iconos nativos (`cre.render.reload`, `notice-info`, `edit`, `book.opened`), refresh en la cabecera de TASKS y un único modal para texto+details | Backend sin cambios; matriz en PW5 pendiente |
| 2026-11-22 | F28 (repo, release 2.12.1) | Linux dev (repo), `lua5.1` | `ui/widget/todos_card.lua`: refresh + iconos nativos en todas las filas; `tag_chips.lua`: `book.opened`; `ui/todos.lua`: `prompt_task` con `MultiInputDialog` (campo details multilinea), alta/edición con details en un solo POST/PATCH y `TextViewer` para ver el texto completo. `check_invariants.sh` con nuevos guards de refresh y modal; smoke `todos.lua` con stubs de `multiinputdialog`/`textviewer` y aserciones de iconos, refresh y 2 campos | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., todos writes, nav, refresh and details)`; `OK todos UI smoke: model=3 tasks nav=3 writes=6`; 20 smokes PASS | Store schema y contrato backend intactos. Falta matriz en PW5: teclado multilinea, iconos y refresh |
| 2026-11-22 | F29 (análisis) | `REVIEW.md` + plugin + backend `go-hackernews-md` | Cinco ítems nuevos: ojo en vez de `(i)`, `+` más grande, quitar libro de chips, filtros Pendientes/Terminadas y pérdida de tags al borrar details. Causa raíz confirmada: `ui/todos.lua` enviaba siempre `{text, details}` en cada edición y `UpdateTask` reemplazaba `Tags` con los hashtags de `text`, así que borrar la nota vaciaba los tags. Decisiones cerradas con el usuario: modal de 3 campos con diff, `Tags` libre (vacío válido, sin mínimo ni acción especial), default **Pendientes**, long press en el chip para el Markdown | PASS (análisis) | Backend ya soporta `status` y contadores por tag; el cambio de backend es solo protección de tags en `PATCH`; el ojo exige SVG propio porque KOReader no trae icono de ojo | Matriz en PW5 pendiente |
| 2026-11-22 | F29 (repo, release 2.13.0 / backend OpenAPI 1.3.0) | Linux dev (repo), `lua5.1` + `go test ./...` | Backend: `mergeTextTags` en `internal/api/todo.go` conserva/fusiona tags en `PATCH`, tests de semántica, OpenAPI 1.3.0 y README. Plugin: `parse_tags`/`merge_payload` en `lib/todos.lua`, `json_options.empty_table_as_array` en `lib/http.lua`, `TodosState.apply`, modal de 3 campos con guardado por diff, merge local tras escribir, filtros de estado (default Pendientes) combinables con tags, chip `Sin filtro`, eye SVG propio, icono `plus`, long press del chip y sin `book.opened`. Guards y smokes ampliados | PASS | `go test ./...` y `go vet ./...` PASS; `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (..., eye icon and long-press tag Markdown opener)`; `OK todos UI smoke: model=3 tasks nav=3 rows=19 writes=7`; 20 smokes PASS | Store schema v1 intacto. Falta matriz en PW5: modal de 3 campos/teclado, long press, iconos, filtros y escalas S–XL/apaisado |
| 2026-11-22 | F30 (repo, release 2.13.1) | Linux dev (repo), `lua5.1` | Sustituir el icono nativo `plus` de KOReader (contorno appbar, trazo 2/48 que se lee como cruz hueca) por `assets/icons/action/plus.svg` sólido vía `Theme.icon_file(..., "action", "plus")`, manteniendo 30 dp. Guard de invariantes y smoke actualizados | PASS | `OK: plugin invariants (..., eye/plus icon assets ...)`; `OK todos UI smoke` con aserción de ancho ≥ 28; `check_lua51.sh` y `smoke_ui.sh` PASS | Falta verificación visual en PW5 |

| 2026-11-23 | F31 (análisis) | Plugin + backend `go-hackernews-md` | El usuario pide dos puntos en las chips (`Pendientes: 5`) y fecha deadline en todos. Decisiones cerradas: `due_date` opcional `YYYY-MM-DD` (UTC), filtros **en la API primero** (`status=due_soon` con `due_days` default 3 y `status=overdue`), contadores `due_soon`/`overdue` en `counts` y `tags`, orden con fecha primero, display `Vence: DD-MM-YYYY`, y OpenAPI 1.4.0 | PASS (análisis) | El store sigue en schema v1: `due_date` es aditivo (`omitempty`). El plugin ya traía todas las tareas con `status=all`, pero el contrato manda y el cliente consume los contadores del servidor | Matriz en PW5 pendiente |
| 2026-11-23 | F31 (repo, release 2.14.0 / backend OpenAPI 1.4.0) | Linux dev (repo), `lua5.1` + `go test ./...` | Backend: `DueDate` en `Task`, `NormalizeDueDate`, Clone y load, `Filter.Normalized` con `due_soon`/`overdue`/`DueDays`, `FilterTasksAt`, `SortTasks` con fecha primero, `ComputeCountsWith`/`ComputeTagCountsWith`, `(vence …)` en Markdown, `due_days` con validación 400 y `due_date` en POST/PATCH (incluye limpieza con `""`/`null`), OpenAPI 1.4.0 y tests nuevos. Plugin: `todos_due_soon_days` (3, 1–30) en config/menú, `due_days` en `fetch_index`/`todos_state`, validación y formato en `lib/todos.lua`, cuarto campo en el modal, diff de edición, 5 chips con conteos del servidor, `meta` con `Vence: DD-MM-YYYY`, merge y orden local con fechas, mensaje de error y smokes ampliados | PASS | `go test ./...` y `go vet ./...` PASS; `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK: UI smoke tests (lua5.1)` con 20 smokes; YAML validado (OpenAPI 1.4.0, `due_date`, `due_days`) | Store schema v1 intacto. Falta matriz en PW5: teclado de 4 campos, chips adicionales en escalas S–XL/apaisado y orden con fechas |

| 2026-11-26 | F32 (repo, release 2.15.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (nuevos guards: asset de refresh en ambas cards, fill de TODO'S, presets y picker) y `smoke_ui.sh` (20 smokes; `todos.lua` verifica icono de ciclo, fill con pager anclado, presets UTC, picker canónico y Clear; `dashboard.lua` verifica el icono de ciclo) | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (...)`; `OK todos UI smoke: model=3 tasks nav=3 rows=23 writes=7`; `OK: UI smoke tests (lua5.1)` | Sin runtime KOReader en este entorno; pendiente matriz PW5: icono en escalas S–XL, tarjeta con/sin pager, teclado del modal de 4 campos y picker nativo |
| 2026-11-26 | F33 (repo, release 2.16.0) | Linux dev (repo), `lua5.1` | `check_lua51.sh`, `check_invariants.sh` (guards de `lib/ui_state.lua`, escritura atómica, uso en dashboard y `reset_page = false` en la apertura) y `smoke_ui.sh` (21 smokes; `ui_state.lua` cubre default/restore/clamp/cuarentena/memoria y `dashboard.lua` cubre carga inicial, persistencia, reset explícito, clamp y feed vacío/offline sin sobrescritura) | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)`; `OK: plugin invariants (... persistent page ...)`; `OK dashboard smoke: pages=3 rows=4 nav=3 fit=1200x1294 fallback=1200x394 taps=4`; `OK ui state smoke: default, restore, clamp, quarantine, memory-only`; `OK: UI smoke tests (lua5.1)` | Sin runtime KOReader en este entorno; pendiente matriz PW5: reabrir dashboard, reiniciar KOReader, refresh_on_open, offline con y sin caché, archivo corrupto y cambio de Items per page |
| YYYY-MM-DD | F0 | KOReader desktop Linux / Kindle FW ... | Carga plugin, abrir/cerrar dashboard | PASS/FAIL | log, screenshot, pasos | (si aplica) |

## 11) Criterios de aceptación del MVP (definición de terminado)

- El plugin está enfocado y validado para **Kindle (KOReader, e-ink)**; no se considera objetivo de soporte PC/desktop.
- Dashboard abre desde menú/gesto en Kindle y muestra hora/fecha + estado básico + secciones disponibles.
- Clima y HN (`hnmd`) funcionan con **cache-first**, estados de error manejados y sin crashes offline.
- HN soporta `hnmd_api_key` por UI y por `settings/kindlehome.lua`, con manejo correcto de `200/401/503 warming_up` contra `https://hnmd.miguehm.com/top` (o `hnmd_base_url` configurada).
- Artículos HN se descargan como `.md` canónico (streaming, sin RAM) con `.md.html` derivado y se leen en el lector nativo (`ReaderUI`); si falla la descarga se abre una link card persistente con las URLs, y la meta del documento contiene enlaces `<a href>` para HN y la fuente.
- Configuración y rutas están documentadas; no se registran secretos en logs; caché corrupta se recupera automáticamente.
- Existe verificación registrada por fases críticas y **smoke/regresión en Kindle real** (obligatorio).

> **Cierre (2026-11-16):** todos los criterios anteriores PASS en Kindle PW5 / KOReader v2026.07 con el artefacto 1.0.0; MVP formalmente terminado. Pendientes solo mejoras post-MVP: 8.6 (fallback HN alternativo, i18n, screensaver) y 5.10 (apertura de URLs externas).
> **Fase 14 (2026-11-16, cerrada):** mitigados los 5 ítems de `REVIEW.md` con release **2.0.0**: eliminación de digest (breaking), fix de menús y persistencia del clima, link cards persistentes y enlaces `<a href>` solo en el documento. Gates repo PASS y matriz en Kindle PW5 PASS (confirmada por el usuario); ver §6, §9 y §10.
> **Fase 15 (2026-11-16, F15.1–F15.3 cerradas; F15.4 repo PASS / dispositivo pendiente):** mitigados los 2 nuevos ítems de `REVIEW.md` con release **2.1.0**: fondo blanco opaco del Shell (sin iconos de la pantalla anterior en la banda del título) y carpeta de contenido custom absoluta/anidada con validación y persistencia. Matriz Kindle PW5 PASS confirmada por el usuario para F15.1–F15.3; F15.4 añade el selector nativo `PathChooser` y Reset (repo PASS, matriz en dispositivo pendiente).
> **Fase 19 (2026-11-18, repo PASS / dispositivo pendiente):** mitigados los 4 nuevos ítems de `REVIEW.md` con release **2.4.0**: Tools abre directo, los ajustes viven en un `TouchMenu` dentro del dashboard, el hero muestra `Updating…` antes del refresco, los iconos invertidos conservan alpha y Top Stories tiene anterior/siguiente con wrap simétrico. Gates y 16 smokes PASS; queda la matriz en Kindle PW5 y marcar los ítems en `REVIEW.md` tras la confirmación del usuario.
> **Fase 19.7 (2026-11-18, repo PASS / dispositivo pendiente):** el primer test en PW5 mostró que el gear de 2.4.0 solo dibujaba un recuadro diminuto; `crash.log` demostró que la acción sí se despachaba y no había excepción. `TouchMenu` espera que cada entrada de `tab_item_table` sea la lista de ítems, no un descriptor con `item_table`, así que el tab estaba vacío. Release **2.4.1** corrige la forma del tab, añade un guard de invariante y una aserción en el smoke. Pendiente: repetir la comprobación del engranaje en PW5.
> **Fase 20 (2026-11-18, superada):** release **2.5.0** convirtió los ajustes en una tarjeta flotante centrada al 80% del ancho, con cierre por toque fuera, flecha nativa o Back. 17 smokes y gates PASS, pero el usuario rechazó el diseño en PW5 y pidió el patrón nativo; la tarjeta se retira en 2.6.0.
> **Fase 21 (2026-11-18, repo PASS / dispositivo pendiente):** release **2.6.0** restaura los ajustes con el `TouchMenu` nativo a pantalla completa de ReaderMenu (`CenterContainer` con `covers_header`/`ignore="height"`), sin tarjeta, borde propio ni reoffset de gestos; `ModalPanel` y su smoke se eliminan. Cierre nativo por toque fuera, flecha o Back, con repintado del dashboard diferido. 16 smokes y gates PASS; pendiente la comprobación visual en PW5.
> **Fase 22 (2026-11-18, repo PASS / dispositivo pendiente):** release **2.7.0** alinea la cabecera al mismo grid que las tarjetas (título en el margen izquierdo, ajustes/cerrar en el derecho, centrados verticalmente y con assets normalizados) y ancla el paginador de Top Stories al fondo de una tarjeta que absorbe el alto libre del viewport, de modo que las flechas no se desplazan en páginas cortas. 16 smokes y gates PASS; pendiente la comprobación visual en PW5.
> **Fase 23 (2026-11-21, repo + dispositivo PASS):** release **2.8.0** añade `hn_items_per_page` (1–10, default 4; máximo preferido que degrada al mayor número de filas que cabe) y memoria de página **solo de sesión** para Top Stories. `refresh()` deja de resetear siempre: solo el botón de refresco o la acción explícita del dispatcher/gesto vuelven a la página 1; el refresco automático de apertura y los repintados por ajustes conservan la página. La medición usa fast path (1 construcción si el tamaño preferido cabe) y búsqueda binaria acotada si desborda. 16 smokes y gates PASS; matriz en PW5 PASS (2026-11-21, confirmada por el usuario).
> **Fase 24 (2026-11-21, repo + dispositivo PASS):** release **2.9.0** deja solo `.md` en la carpeta de contenido: el HTML que necesita `ReaderUI` se genera en `<DataDir>/cache/kindlehome/articles/` y se borra al cerrar el lector o el fallback, y los `.md.html` antiguos se migran en el arranque. La copia canónica nunca se borra por `404`/red. 16 smokes y gates PASS; matriz en PW5 PASS (2026-11-21, confirmada por el usuario).
> **Fase 25 (2026-11-21, repo + dispositivo PASS):** release **2.10.0** convierte `![alt](url)` en un enlace con el texto alternativo visible, usando el mismo saneamiento de `href` que los enlaces normales. No se emite `<img>` ni se descarga la imagen; las URLs inseguras quedan como texto plano. 16 smokes y gates PASS; matriz en PW5 PASS (2026-11-21, confirmada por el usuario).
> **Fase 26 (2026-11-22, repo PASS / dispositivo pendiente):** release **2.11.0** activa la pestaña TODO'S como vista propia. Lectura de listas Markdown desde `/todos/top?tags=true` (con `force=true` en cada refresco, porque el Markdown es mutable) y de tareas desde `/todos?status=all`; alta, toggle, renombrado y borrado con `POST`/`PATCH`/`DELETE` via `lib/todos.lua` y los nuevos helpers de `lib/http.lua`, reutilizando `hnmd_api_key`. El Markdown mutable no se cachea como los artículos; los índices JSON usan caché con TTL corto y se invalidan tras escribir. Se corrige además un defecto latente en `lib/refresh.lua` que marcaba como expirada toda caché fresca. 20 smokes y gates PASS; pendiente la matriz en Kindle PW5 (escrituras con API key, 403/401, retorno desde `ReaderUI`, offline/stale y rotación/escalas).
> **Fase 27 (2026-11-22, repo PASS / dispositivo pendiente):** release **2.12.0** (backend OpenAPI **1.2.0**) aplica `REVIEW.md`: se retira la tarjeta de documentos Markdown TASK LISTS y el índice `/todos/top` del plugin, y la misma lista JSON nativa pasa a tener chips **Todas / #tag / Sin etiqueta** con filtro local sobre la caché; el glifo **`↗`** de cada chip abre `/v1/todos/tags/<tag>.md` en el lector nativo con re-descarga obligatoria. Se añade `details` al backend (modelo, POST/PATCH, Markdown indentado, OpenAPI y tests; `schema_version` del store se mantiene en 1) y al plugin (normalización, vista previa y glifos `i`/`✎`). `go test ./...`, 20 smokes y gates PASS; pendiente la matriz en Kindle PW5 (chips, apertura Markdown por tag, details, 401/403 y escalas S–XL/apaisado).
> **Fase 28 (2026-11-22, repo PASS / dispositivo pendiente):** release **2.12.1** corrige dos defectos detectados tras F27: el botón de refresco reaparece en la cabecera de TASKS (`cre.render.reload` → `kh:refresh`) y los details se pueden crear y editar desde un único `MultiInputDialog` de dos campos (texto + nota multilinea) enviados en el mismo POST/PATCH. Los glifos unicode no disponibles en Noto (`✎`, `↗`, `i`) se sustituyen por iconos SVG nativos (`edit`, `book.opened`, `notice-info`), presentes en todas las filas. Backend y contrato sin cambios; 20 smokes y gates PASS. Pendiente verificar en PW5 el teclado multilinea, los iconos y el refresco.
> **Fase 30 (2026-11-22, repo PASS / dispositivo pendiente):** release **2.13.1**. El icono nativo `plus` de KOReader es un contorno appbar (trazo 2/48 que a 30 dp se lee como cruz hueca); se sustituye por un `+` de trazo fino propio en `assets/icons/action/plus.svg` (stroke 3,5/64 ≈ 1,6 dp a 30 dp, como el engranaje y la X), cargado con `Theme.icon_file(..., "action", "plus")` y manteniendo el tamaño de 30 dp. Guards y smokes ajustados; pendiente verificación visual en PW5.
> **Fase 29 (2026-11-22, repo PASS / dispositivo pendiente):** release **2.13.0** (backend OpenAPI **1.3.0**) mitiga los cinco ítems nuevos de `REVIEW.md`. El modal de alta/edición tiene ahora **Task / Tags / Details**, guarda solo los campos modificados y reenvía `tags` explícitos cuando cambia el texto; el backend ya no reemplaza tags al hacer `PATCH` de `text` (los conserva o fusiona con hashtags nuevos, y solo `tags: []` los limpia). Tras cada escritura se fusiona la respuesta del servidor en el payload en memoria y se persiste con TTL 0, así que la UI es inmediata y no depende de una nueva petición. El ojo propio (`assets/icons/action/eye.svg`) sustituye a `notice-info`, el `+` usa el icono nativo `plus` más grande, las chips de tag pierden el libro (long press abre el Markdown con el estado activo) y se añaden chips **Pendientes / Terminadas / Todas** con filtro local, activo por defecto **Pendientes**. `go test ./...`, `go vet ./...`, 20 smokes y gates PASS; pendiente la matriz en PW5 (teclado de 3 campos, long press, iconos, filtros y escalas).
> **Fase 32 (2026-11-26, repo PASS / dispositivo pendiente):** release **2.15.0** atiende tres comentarios de UX: el refresco de TASKS y Top Stories usa un SVG propio de **dos flechas en ciclo** (`assets/icons/action/refresh.svg`) en lugar del documento con badge de KOReader; la tarjeta de TODO'S **ocupa todo el alto libre** del viewport con el mismo patrón `apply_fill` del dashboard (paginador anclado al fondo, scroll sólo como último recurso, sin rellenar durante la medición); y el modal de tareas ofrece **Hoy / Mañana / +1 semana + Pick… / Clear** para la fecha de vencimiento, con el campo `YYYY-MM-DD` conservado para entrada exacta y el picker nativo `DateTimeWidget` como capacidad degradable. 20 smokes y gates PASS; pendiente la matriz en PW5 (icono en escalas S–XL, tarjeta con/sin pager, teclado del modal y picker).
> **Fase 33 (2026-11-26, repo PASS / dispositivo pendiente):** release **2.16.0** persiste la página de Top Stories en `<DataDir>/cache/kindlehome/ui_state.json` (envelope versionado, escritura atómica) y la restaura al reabrir el dashboard, reiniciar KOReader o recargar el plugin. Solo el botón de refresco de la tarjeta (o la acción explícita del Dispatcher/gesto) vuelve a la página 1; `refresh_on_open` y los repintados por ajustes la conservan, y un feed vacío u offline no la sobrescribe con 1. Un estado corrupto o incompatible se pone en cuarentena y arranca en 1. 21 smokes y gates PASS; pendiente la matriz en PW5.

## 12) Open-source readiness verification ledger

| Date | Scope | Environment | Check | Result | Evidence | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-11-21 | Baseline before documentation changes | Linux dev, `luac5.1`, `lua5.1` | `./scripts/check_lua51.sh`, `./scripts/check_invariants.sh`, `./scripts/smoke_ui.sh` | PASS | All three OK; 16 smokes | Captured on branch `docs/oss-readiness` before edits |
| 2026-11-21 | After SPDX headers | Linux dev, `luac5.1`, `lua5.1` | Same three gates | PASS | Same output | 53 source files got SPDX headers |
| 2026-11-21 | After removing development hooks and sanitizing comments | Linux dev, `luac5.1`, `lua5.1` | Same three gates plus marker scan | PASS | All gates OK; no `test-phase3`, phase codes or device chatter in plugin sources | Smoke expectations updated for the removed test-article row |
| 2026-11-21 | After public docs, CI and doc restructuring | Linux dev, `luac5.1`, `lua5.1` | Same three gates (with `LUA=lua5.1`), relative-link check, CI YAML parse | PASS | All gates OK; no broken relative links; workflow parses | `docs/internals/PLAN.md` and `REVIEW.md` kept as archived historical records |

## 13) Fase 34 — alineación con hnmd 1.5.0 (release 2.17.0)

Estado: **repo PASS (2026-11-26)**; matriz en Kindle PW5 pendiente.

### Decisiones
- `PATCH`/`DELETE` envían `If-Match: "<revision>"`. Ante `412` se invalida la caché, se recarga la lista y se pide repetir la acción; **no hay reintento automático** para no sobrescribir un cambio ajeno. Sin revisión conocida se falla localmente (`missing_revision`).
- `POST` genera un `id` de cliente (16 hex) y acepta `200`/`201`. Se mantiene `retries = 0`: el `id` protege el reintento manual y evita duplicar contra servidores ≤1.4.
- `/todos` usa `limit=500` y sigue `next_offset` hasta 3 páginas, deduplicando por `id`. Si quedan páginas (`partial`) se conservan los `counts` globales del servidor; `truncated` se muestra sólo como recorte de 128 KiB.
- ETag/304 se implementa **sólo en `/top`** (mayor ahorro, ~128 KiB): el envelope de caché guarda `etag` y `Refresh.load_source` actualiza `fetched_at` conservando el payload. Los artículos no cambian.
- No se negocia gzip: todas las peticiones envían `Accept-Encoding: identity`. El path de LuaSocket no infla y valida `Content-Length` contra bytes recibidos.
- `todos_timezone` (IANA, vacío = servidor) se pasa como `tz` en `/todos` y en el Markdown por tag. Con `tz` configurado la clasificación local de vencimientos usa el día local del dispositivo; sin él, UTC como el default del servidor. Validación sintáctica (sin capturas repetidas: Lua 5.1 no las soporta en patrones anclados).
- `/v1/status` se expone como diagnóstico en Ajustes → Hacker News. Bearer y sin secretos en logs.

### Desviaciones registradas
- `Cache-Control: private, no-cache` del servidor se interpreta con la política existente del plugin (TTL + revalidación por ETag al expirar), no como revalidación en cada apertura: evita una petición sync en e-ink al abrir el dashboard.
- Servidores ≤1.4 siguen sirviendo lectura: ignoran `If-Match`, `If-None-Match`, `offset` y `tz`. El cliente degra sin romperse.

### Verificación (2026-11-26, Linux dev, `luac5.1` / `lua5.1`)
| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Incluye nuevos guards de `If-Match`, `identity`, 304, paginación y `tz`/`status` |
| `./scripts/smoke_ui.sh` | PASS | **25 smokes**, incluidos `http_conditional.lua`, `todos_conflict.lua`, `todos_pagination.lua` y `hnmd_conditional.lua` |

Pendiente en PW5: toggle/editar/borrar con revisión vigente, `412` simulado, >100 tareas, `/top` 304, key inválida en `/status`, `tz` configurado y escalas de fuente.

## 14) Fase 35 — contadores del servidor y reloj en TODO'S (release 2.18.0)

Estado: **repo PASS (2026-11-26)**; matriz en Kindle PW5 pendiente.

### Motivo y causa raíz
Tras crear una tarea aparecían números falsos en **Vencidas** que desaparecían al pulsar refresh. `Todos.merge_payload` recalculaba `counts.due_soon`/`overdue` desde `payload.items` usando `os.date` del dispositivo (`use_local` cuando `todos_timezone` está configurado), mientras el servidor clasifica con `tz`. Con el reloj del Kindle en UTC y `todos_timezone=America/Mexico_City`, una tarea que vence "hoy" para el servidor se contabilizaba como vencida en local. Reproducido con `TZ=UTC`: `overdue=0` → `merge_payload("create", ...)` → `overdue=1`.

### Decisiones
- Los `counts`/`tags` globales son del servidor. El merge local solo aplica deltas deterministas (`open`/`done`/`total` y por tag); **`due_soon`/`overdue` nunca se recalculan en local**.
- Tras **cualquier** escritura exitosa se programa un refresh real (`UIManager:scheduleIn(0.2, ...)`), coalescido, con `ctx.auto=true` (sin reset de página, sin prompt WiFi, sin modal), omitido si hay un refresh en curso o si no hay red. El payload fusionado se persiste con TTL 0 para que el refresh siempre consulte al servidor y sirva de fallback offline.
- Los presets de fecha y el filtro local usan el mismo criterio que el merge: día local del dispositivo si `todos_timezone` está configurado, UTC en caso contrario. Se documenta en ajustes que el reloj del Kindle debe estar en esa zona.
- La cabecera de la tarjeta TASKS muestra una línea pequeña `fecha · hora` (`label_sm`, muted), con `· Updating…` durante el refresco; sin temporizador, se reconstruye al repintar.

### Desviaciones registradas
- El refresh automático añade un GET por escritura. Se mitigó difiriéndolo fuera del callback del diálogo, coalesciendo escrituras rápidas y omitiéndolo offline; el merge local ya dio respuesta inmediata.
- Lua 5.1 no resuelve zonas IANA: no es posible convertir la fecha del dispositivo a `todos_timezone` sin la zona del sistema. La solución elimina la dependencia de los contadores y alinea presets/filtros con el día local; la exactitud sigue suponiendo que el reloj del Kindle está en la zona configurada.

### Verificación (2026-11-26, Linux dev, `luac5.1` / `lua5.1`)
| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Nuevos guards de `merge_payload` sin recálculo de vencimientos, `schedule_refresh_after_write`, `ctx.auto` y `clock_line` |
| `./scripts/smoke_ui.sh` | PASS | **25 smokes**; `todos_client.lua` cubre deltas, preservación de contadores due y create idempotente; `todos.lua` cubre el refresh automático y la línea de reloj |

Pendiente en PW5: crear con/sin vencimiento y comprobar que `Vencidas` no se dispara, toggle/editar/borrar con el refresh automático, offline tras escribir, 12/24 h, `tz` configurado y escalas S–XL/apaisado.

## 15) Fase 36 — actualizaciones de pantalla mínimas (release 2.19.0)

Estado: **repo PASS (2026-11-26)**; matriz en Kindle PW5 pendiente.

### Motivo y causa raíz
Cualquier cambio de estado (`refresh`, cambio de página, filtro, ajuste, indicador `Updating…`) pasaba por `Dashboard:show()` / `TodosView:show()`, que hacía `_teardown()` + `Shell:new` + `shell:show()` → `UIManager:setDirty(shell, "full")`. Un refresco manual costaba **2 flashes completos** (indicador + resultado) y uno automático tras escribir **3**; un 304 con el mismo payload también repintaba. En e-ink eso se traduce en parpadeos evitables y UI bloqueada durante el rebuild.

### Decisiones
- `Shell:update_body()` reutiliza el Shell abierto: sustituye sólo el body dentro del `VerticalGroup`, llama a `resetLayout()` y encola **una** `UIManager:setDirty(self, "ui", region)` con el `getCropRegion()` del body desplazado por `header_height`. Nunca cierra/reabre ni hace `setDirty` a widgets anidados.
- Firma determinista (`lib/ui_signature.lua`, serializador Lua 5.1 sin dependencias) del estado + bandera de vista. Si la firma es igual a la ya pintada, **no se hace nada**: cero `setDirty`. Así un refresco servido por caché vigente y un `set_refreshing(false)` redundante no cuestan ni un repintado. Un 304 sí actualiza `fetched_at` y con él la etiqueta relativa (`Updated`, `5 min ago`), así que en ese caso se pinta una sola vez.
- El modelo se reconstruye desde `self.last_state` en cada actualización in-place (`_build_model`), y el `body_factory` lee `self.model` en vez de un modelo capturado, para que el indicador y los filtros lleguen realmente al body. Tras el swap se sincroniza la página clampada y se refresca la firma.
- `show({force_full=true})` (rotación / `on_layout_change`) conserva la ruta antigua con `Shell:new` + refresco `full`. Apertura y cierre siguen siendo `full`.
- Cada 8 actualizaciones `ui` se promueve una a `full` (contador por Shell, reiniciado en `show()`/cierre) para evitar ghosting acumulado en e-ink. Las actualizaciones sin cambios no incrementan el contador.
- Sólo el refresco **explícito** pinta `Updating…`; los automáticos (tras escribir o al abrir con `refresh_on_open`) pasan `indicator=false` y pintan directamente el resultado. El refresco manual sigue usando `forceRePaint` para que el indicador se vea antes del fetch bloqueante.

### Desviaciones registradas
- Fase 16 documentaba "cambio de página → reconstruir el shell, flash aceptable". Queda **superada**: el cambio de página ahora es un repintado regional sin flash; la firma incluye la página, así que paginar siempre produce exactamente una actualización.
- La firma se calcula sobre el estado renderizado, no sobre el payload crudo: se repinta cuando cambia algo visible (por ejemplo la etiqueta relativa tras un 304), aunque los datos de fondo sean los mismos.
- El contador de promoción es por instancia de Shell y no se persiste: tras reiniciar KOReader empieza en cero, igual que la propia pantalla.

### Verificación (2026-11-26, Linux dev, `luac5.1` / `lua5.1`)
| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Nuevos guards de `update_body`, `setDirty(self, "ui", region)`, firma/`force_full` en ambas vistas y `show_indicator` en `main.lua` |
| `./scripts/smoke_ui.sh` | PASS | **26 smokes**; nuevo `refresh_paint.lua` (7 `ui` regionales + 1 `full`, región `0/100/1200/1500`, open/close `full`); dashboard y TODO'S comprueban que un repintado idéntico cuesta cero y que paginar/filtrar reparte una actualización `ui` sin reabrir el Shell |

Pendiente en PW5: contar flashes en refresco manual (2, ambos regionales), automático tras escritura (1), page/filtros (1) y 304 (0); comprobar que el `full` periódico limpia el ghosting y que el indicador `Updating…` sigue siendo visible antes del fetch; rotación con `force_full`; `crash.log` sin `Error when loading`.
## 16) Fases 37–44 — rediseño de UI (release 2.20.0)

Estado: **repo PASS (2026-11-27)**; matriz en Kindle PW5 pendiente. Guía de estilos de implementación en `STYLES.md` (complementa `DESIGN.md`).

### Contexto

KindleHome (v2.19.0) ya es funcional, pero la UI tiene problemas visibles y de rendimiento:

- **Coste de refresco alto.** Cada tap marca *todo* el Shell como sucio (`setDirty(self.show_parent, "ui")` sin región en `tap_row.lua:25`, `tap_icon.lua:39`, `bottom_nav.lua:89`, `action_bar.lua:91`, `tag_chips.lua:37`, `todos_card.lua:39`). Cada cambio reconstruye el body entero (hero + historias + nav). El modelo y la firma se calculan dos veces (`dashboard.lua:516-525`). Los bodies reemplazados nunca se liberan (`shell.lua:200`). Cambiar de pestaña cierra el Shell y abre otro con flash `full` (`main.lua:181-193`).
- **No hay feedback al tocar**, aunque DESIGN.md exige una "inversión binaria instantánea".
- **Paginación inestable.** El número de filas se mide con los títulos de la página actual (`dashboard_body.lua:102-180`), así que filas por página y total de páginas cambian al paginar.
- **El reloj se congela.** No hay temporizador y al paginar se reutiliza `last_state` (`dashboard.lua:449`).
- **Bugs visuales.** `Theme.space.md` no existe (`dashboard_header.lua:41`), así que entre ajustes y cerrar quedan ≈1 px. El área táctil del pager (20dp) es menor que el botón negro que dibuja (30dp, `stories_card.lua:120-134`).
- **Objetivos táctiles de 18–28dp.** El checkbox es texto `[x]`, el pager de TODO'S son glifos `<`/`>` y no se usan las alturas de línea de DESIGN.md.
- **Idioma mezclado.** Chips y estados vacíos de TODO'S están en español; menús y dashboard en inglés.
- **Estados poco claros.** "HN unavailable" aparece en el arranque en frío. La hora de actualización se muestra en 3 sitios. Los errores son texto gris pegado al final de la tarjeta.

**Resultado buscado:** una UI más clara, consistente y "editorial" según DESIGN.md, que además sea **más barata** de pintar en el PW5: menos reconstrucciones, regiones de refresco pequeñas y feedback inmediato con waveform rápida en la región tocada.

**Decisiones del usuario:**
- La pestaña STORE se queda como está.
- Toda la UI pasa a **inglés**.
- El feedback al tocar usa **`"fast"` solo en la región tocada**, seguido de `"ui"` en la región que cambia.

### Principios de rendimiento (aplican a todas las fases)

1. **Una reconstrucción por interacción, como máximo.** La búsqueda binaria de filas se hace solo cuando cambia la *clave de layout*: tamaño de pantalla, rotación, escala de fuente, filas preferidas, secciones visibles. No se repite en cada página.
2. **Refresco por sección.** Cada sección (hero, historias, tarjeta de tareas, nav) expone su `dimen`. Se marca sucia solo la sección que cambió. Se mantiene la promoción a `full` cada `UI_UPDATES_BEFORE_FULL = 8`.
3. **Firmas baratas.** La firma se calcula una vez por `show`, sobre los campos *renderizados* del modelo de cada sección, y no sobre los payloads completos.
4. **Liberar lo reemplazado.** Se llama a `:free()` en los bodies o secciones viejos.
5. **Sin trabajo en idle.** El temporizador del reloj solo corre si la vista está arriba. Se para en suspend, close y cuando se abre un diálogo o el reader.
6. **Instrumentación solo en debug.** Se añade `logger.timing(tag, ms)` en `lib/logger.lua`, estructurado y sin secretos, para medir build/paint en el dispositivo.

---

### Fase 37 — Fundaciones: tokens, bugs y objetivos táctiles

**Archivos:** `lib/render/theme.lua`, `ui/widget/*.lua`, `ui/dashboard_body.lua`

- Completar `Theme.space` con `md = 12` y alinear todo a la rejilla de 4px. Esto corrige el gap del header.
- Centralizar en `Theme.size` los valores que hoy están hardcodeados:
  - `header_h = 52`, `nav_h = 52`
  - `icon = 24`, `icon_sm = 20`
  - `card_pad = 12`, `rank_col = 32`
  - `hit_min = 48`
  - `SECTION_GAP`

  Hay que eliminar los literales 10/3/5/14/22/30 de `hero_weather`, `stories_card`, `todos_card`, `action_bar` y `battery_glyph`.
- Usar un solo `DEFAULT_PAGE_SIZE`, definido en `theme.lua` y consumido desde `dashboard_model.lua`, `dashboard_body.lua` y `main.lua`. Se conserva el literal `DEFAULT_PAGE_SIZE = 4` en `dashboard_body.lua`, que exige `check_invariants.sh`.
- Hairline `#E5E5E5`: usar `Blitbuffer.gray` con el valor exacto en lugar de `GRAY_E`.
- Alturas de línea: pasar `line_height` de DESIGN.md a los `TextBoxWidget` mediante el helper `design_text.lua` (titulares 1.3, cuerpo 1.45).
- `ActionBar` debe usar `Theme.face` en lugar de `Font:getFace("cfont", 12)` (`action_bar.lua:48`).
- **Objetivos táctiles.** `tap_icon.lua` gana un parámetro `hit_size` (por defecto `Theme.size.hit_min`). El icono se dibuja a su tamaño visual, pero el `dimen` táctil es de 48dp, centrado. Así se corrige el pager (todo el cuadro negro de 30dp pasa a ser táctil) y los iconos de 18–22dp.

### Fase 38 — Motor de render barato (sin cambio visual)

**Archivos:** `ui/shell.lua`, `ui/dashboard.lua`, `ui/dashboard_body.lua`, `ui/todos.lua`, `ui/todos_body.lua`, `lib/ui_signature.lua`

- `Dashboard:show` construye el modelo **una sola vez** y se lo pasa a `body_factory`, en lugar de `model_for` dos veces. Lo mismo para la firma (`dashboard.lua:516/523`).
- `UiSignature` firma por sección: `hero`, `stories`, `nav` y `todos_card`, usando solo los campos del modelo que se pintan (strings ya formateados). `refreshed_at` entra solo como el texto que se muestra ("3 min ago"), así que un refresh con contenido idéntico no repinta.
- **Clave de layout y filas estables.** `dashboard_body` cachea `rows_per_page` por clave de layout. La medición usa el **peor caso**: los títulos más largos del payload completo, no solo los de la página actual. Así filas y páginas son constantes al paginar y se respeta la regla "same physical area across page turns" de DESIGN.md. Se mantiene el flujo exigido por los invariantes: medir antes de hacer scroll, `if not chosen then`, `ScrollableContainer` como último recurso y `body.fits = scroll == nil`.
- **Sustitución por sección.** `Shell:update_body(region)` acepta una lista de regiones. `dashboard_body` reemplaza solo el subárbol cuya firma cambió. Por ejemplo, al paginar se reconstruye solo `StoriesCard`, y hero y nav se reutilizan. Cada región se marca con `UIManager:setDirty(self, "ui", region)`. Se conserva el literal que exige el script.
- `:free()` en los subárboles reemplazados (`shell.lua:200`).
- **Cambio de pestaña sin flash.** `main.lua` reutiliza el Shell y cambia el header y el body (`_adopt_body`). Se repinta con un único `"ui"` de pantalla completa en lugar de cerrar con `full` y abrir con `full`. El estado de cada vista se conserva en memoria, sin recargar caches del disco, porque `build_state` se cachea y solo se invalida si cambian `fetched_at` o la config.
- Actualizar `smoke/refresh_paint.lua` y `smoke/todos.lua`:
  - paginar produce 1 `ui` cuya región es igual a la de `StoriesCard`;
  - una firma idéntica produce 0 updates;
  - el cambio de pestaña produce 1 `ui` y 0 `full`.

### Fase 39 — Feedback de toque e interacción

**Archivos:** `ui/widget/tap_row.lua`, `tap_icon.lua`, `bottom_nav.lua`, `action_bar.lua`, `tag_chips.lua`, `todos_card.lua`, más un helper nuevo `ui/widget/press_feedback.lua`

- `PressFeedback.run(widget, callback)` sigue el patrón *highlight-then-act* de KOReader (`Button` con `invert`):
  1. Invierte el `dimen` del control (`invert = true`) y hace `setDirty(show_parent, "fast", widget.dimen)`.
  2. Llama a `UIManager:forceRePaint()`.
  3. Ejecuta el callback mediante `UIManager:nextTick`.
  4. Si el control sigue en pantalla, quita la inversión con `"ui"` en su región.

  Este helper sustituye los 6 `setDirty(self.show_parent, "ui")` sin región.
- Las filas de historias y tareas se invierten completas al tocarlas. En los iconos se invierte solo el cuadro de 48dp.
- **Gestos:** swipe east/west sobre la tarjeta de historias o de tareas para paginar. Se reutiliza el umbral del pager de artículos (`article_html_pager.lua:62`). El swipe south en el header sigue cerrando.
- Smoke: un tap genera exactamente 1 `fast` con región igual al `dimen` del control, y después la actualización de la sección.

### Fase 40 — Rediseño visual del Dashboard

**Archivos:** `ui/widget/hero_weather.lua`, `stories_card.lua`, `dashboard_header.lua`, `battery_glyph.lua`, `lib/dashboard_model.lua`

- **Header.** Título y estado del sistema en una sola banda de 52dp: título a la izquierda; wifi, batería y ajustes/cerrar a la derecha (iconos con gap `md`). Así el hero ya no necesita su propia línea de estado.
- **Hero rebalanceado.**
  - Columna izquierda: reloj `display` + AM/PM y la fecha completa debajo.
  - Columna derecha, compacta en 3 líneas:
    - icono 32 + temperatura y condición;
    - `H 21° · L 12°  ·  Wind 12 km/h`;
    - `Tomorrow ☀ 18°/11°`.
  - Se eliminan las etiquetas "Wind:/Humidity:" con aspecto de debug y el doble espacio (`hero_weather.lua:131`).
  - Las dos columnas quedan con alturas similares, lo que libera espacio vertical para historias.
- **Una sola línea de frescura.** Se muestra "Updated 3 min ago" en el header de Top Stories. Se quita de las otras ubicaciones y de la caja hint cuando sea redundante, lo que simplifica `redundant_notice`.
- **Filas de historias.**
  - Título en `headline_sm` (18) con 2 líneas como máximo y elipsis.
  - Meta compacta `domain · 342 pts · 3h` en `label_md` gris.
  - Rango en una columna fija de 32dp.
  - Marcador `■` si el artículo ya está descargado en local. `article_store` ya sabe si existe el `.md`.
  - Divisores hairline.
- **Pager unificado.** "Page 1 of 3" con botones prev/next de 48dp táctiles, anclados abajo y compartidos con TODO'S.
- **Reloj vivo.**
  - `scheduleIn` alineado al siguiente minuto, activo solo mientras el dashboard es la ventana superior.
  - Actualiza únicamente el widget del reloj: se reemplaza el `TextWidget` y se hace `setDirty(shell, "ui", clock.dimen)`, sin reconstruir el body.
  - Se cancela en `onCloseWidget`, `onSuspend`, al abrir un diálogo, menú o reader, y se reprograma en `onResume`.
  - La fecha y "N min ago" salen del mismo `os.time()` del tick.

### Fase 41 — Rediseño visual de TODO'S

**Archivos:** `ui/widget/todos_card.lua`, `tag_chips.lua`, `ui/todos_body.lua`, `ui/todos.lua`, un widget nuevo `ui/widget/checkbox.lua`

- **Checkbox real** según DESIGN.md: un cuadrado de 16dp con borde de 1px y relleno de 10dp si está marcado, dibujado con `paintRect` (barato). Su área táctil es de 48dp.
- **Fila de tarea.** Checkbox, luego título y meta (`#tag · Due 27 Nov`), y a la derecha los iconos eye, edit y delete, cada uno con 48dp táctiles. El `x` de texto se sustituye por un SVG de borrar.
  - Tocar el cuerpo de la fila abre el editor.
  - El icono edit se mantiene, porque los smoke y REVIEW.md lo piden.
- **Chips** según la especificación:
  - sin seleccionar: texto `#666` y borde hairline;
  - seleccionado: relleno negro y borde negro.

  Las etiquetas pasan a inglés: Open, Done, All, Due soon, Overdue, No filter, Untagged. Se conserva el formato `chip.label .. ": "`.
- **Descubribilidad.** La acción de documento por etiqueta (hoy solo con long-press) también aparece en un menú: un tap en el chip ya activo abre un `ButtonDialog` con "Filter" y "Read as document". El long-press se mantiene.
- Pager con los mismos botones SVG que historias, en lugar de `<`/`>`.

### Fase 42 — Estados, mensajes e idioma (inglés)

**Archivos:** `ui/messages.lua`, `lib/dashboard_model.lua`, `ui/todos.lua`, `main.lua`, `ui/menus.lua`

- Pasar **todas** las cadenas visibles a inglés en `ui/messages.lua`: chips, estados vacíos, "Vence", textos de documento por etiqueta (`todos.lua:568-572`) y toasts.
- **Arranque en frío.** "Not loaded yet — tap ↻" en lugar de "HN unavailable." (`dashboard_model.lua:254`).
- **Componente `notice_box`** con un solo estilo: borde negro de 1px, icono y texto `body_sm`, más una acción opcional "Retry". Sirve para error, offline y stale. Sustituye a los mensajes grises pegados al final de las tarjetas.
- **Indicador de carga.** Un badge invertido "Updating…" en el header de la tarjeta que se refresca. Se pinta como región pequeña, sin rebuild del body. La regla de `main.lua` se mantiene: `show_indicator` / `indicator = false` para el auto-refresh.
- Toasts: mantener `InfoMessage` con timeout, con textos breves y accionables.

### Fase 43 — Lectura de artículos

**Archivos:** `lib/render/md_to_html.lua`, `ui/article_html_pager.lua`, `ui/article_view.lua`

- **Cabecera limpia.** Un solo `<h1>` y una línea de byline `domain · date · N pts`. Se elimina el bloque "Title/Source/ID/Status" (`md_to_html.lua:224-268`). Se sube el marcador de meta a `kh-meta-v3` para regenerar el HTML derivado.
- **CSS.** `line-height: 1.45`; márgenes de párrafo y encabezados en em; `pre` con `white-space: pre-wrap`; listas anidadas por indentación (mejora del parser, `md_to_html.lua:114-222`).
- **Fallback pager.**
  - Zonas de toque: tercio izquierdo para atrás, dos tercios derechos para adelante. Los enlaces tienen prioridad: primero se comprueba la caja del link.
  - Los enlaces http copian la URL al portapapeles con un toast (F14.4).
  - Se persiste la página por id de artículo en el cache JSON mediante `lib/cache.lua`.

### Fase 44 — Ajustes más claros

**Archivo:** `ui/menus.lua` (se mantienen TouchMenu, CenterContainer, PathChooser y reset que exigen los invariantes)

- Nuevo submenú "Account & server" con la API key (enmascarada), el estado del servidor y la nota de permisos. Hoy la API key está escondida bajo Hacker News y también controla TODO'S.
- Fusionar "enabled" y "show section" en un único radio *Off / Fetch only / Show*.
- TTL, filas preferidas y tamaño de texto pasan a radio items con valores predefinidos (más "Custom…" con el `prompt_text` actual), en lugar de texto libre.
- "Server status": mostrar `InfoMessage` "Checking…" + `forceRePaint` antes de la llamada bloqueante.
- El modo de almacenamiento pasa a radio con la descripción visible, en lugar de un ciclo silencioso.
- Las notas informativas pasan a `help_text` de los items, en lugar de ser items sueltos.

---

### Orden y dependencias

37 → 38 → 39 → (40 ∥ 41) → 42 → 43 ∥ 44.

- La 38 va antes que lo visual para que el rediseño ya se pinte por secciones.
- Cada fase es un release menor (2.20.0 …) con commits convencionales y su entrada en `CHANGELOG.md`.
- Cada fase se registra en `docs/internals/PLAN.md` como §16 y siguientes, con ledger de verificación y deuda.
- Hay que actualizar `DESIGN.md` donde el diseño cambie: hero, header con estado, checkbox, press feedback.

### Invariantes a respetar o actualizar explícitamente

- **Sin cambios:** sin `ScrollHtmlWidget`; sin `radius =`; HTTP solo vía `lib/http.lua`; sin `os.remove`/`os.rename` en `ui/`; Lua 5.1 (sin `//`, `goto`, bitwise ni `table.unpack`).
- **Cambios que exigen ajustar `scripts/check_invariants.sh` en el mismo commit**, justificándolo en el registro de desviaciones:
  - nuevos widgets (`press_feedback`, `checkbox`, `notice_box`);
  - cambio de pestaña sin `full`;
  - cadenas en inglés.
- Smoke: cada widget nuevo de KOReader que se use (p. ej. `ButtonDialog` en chips) necesita su stub en los `scripts/smoke/*.lua` que lo carguen. Las aserciones que dependen de etiquetas en español ("Pendientes", "Vence") pasan a las cadenas en inglés.

### Verificación

1. **Gates en cada fase:** `./scripts/check_lua51.sh`, `./scripts/check_invariants.sh` y `./scripts/smoke_ui.sh` (con `lua5.1`/`luajit`, nunca con el `luac` del sistema).
2. **Nuevas aserciones de smoke** (presupuesto de refresco):
   - un tap produce 1 `fast` con región igual al control;
   - paginar produce 1 `ui` con región igual a la tarjeta y 0 rebuilds de hero/nav;
   - un tick del reloj produce 1 `ui` con región igual al reloj y 0 rebuilds del body;
   - el cambio de pestaña produce 0 `full` (salvo la promoción cada 8);
   - las filas por página son constantes en todas las páginas;
   - todos los `TapIcon` tienen un `dimen` táctil ≥ 48dp escalados;
   - no queda ninguna cadena en español (grep sobre `ui/`).
3. **Escritorio (KOReader emulator):** capturas antes/después del dashboard, TODO'S y artículo, comparadas con `dashboard.png`.
4. **Kindle PW5** (matriz pendiente de F34–F36, ahora ampliada):
   - escalas de fuente S–XL y landscape;
   - 100+ tareas;
   - `logger.timing` de build y paint (objetivo: paginar < 300 ms, tick de reloj < 50 ms);
   - ghosting tras 20 taps (la promoción a `full` cada 8 debe limpiarlo);
   - `crash.log` sin `WARN Error when loading`;
   - suspend/resume con el reloj activo, sin wakeups extra.

### Desviaciones registradas (2026-11-27)
- Las fases 37, 38, 39, 40, 41 y 42 se entregaron en un solo commit (`feat(ui): sectioned repaints…`): tocan los mismos widgets y los estados intermedios no pasaban los smoke tests. Las fases 43 y 44 van en commits propios.
- Hairline: se mantiene `#EEEEEE`. `#E5E5E5` no es uno de los 16 niveles discretos del panel (0x00, 0x11 … 0xFF) y se dibujaría con dithering, que DESIGN.md prohíbe.
- Wifi y batería siguen en el hero, no en el header. El header se construye una vez por Shell; moverlos obligaría a repintarlo.
- El tick del reloj repinta la tarjeta hero completa (no solo el `TextWidget` del reloj). Es una región pequeña y evita mantener un subárbol aparte; el smoke comprueba la región del hero.
- La frescura pasa de "Updated 3 min ago" a "Updated 10:40" (absoluta). La relativa cambiaba cada minuto y habría repintado la tarjeta de historias en cada tick.
- Ajustes: un solo interruptor por fuente en lugar de *Off / Fetch only / Show*. Una sección oculta nunca se descarga, así que "Fetch only" no tenía efecto.
- La página del pager de respaldo se recuerda solo durante la sesión (en memoria): el lector nativo ya guarda su propio progreso y así se evita una escritura a disco por página.
- Chips: unos 32dp de alto en lugar de 48dp (filas que envuelven); toda la caja es táctil, con separación `space.sm`.
- `DEFAULT_PAGE_SIZE = 4` sigue duplicado en `dashboard_body.lua` y `PAGE_SIZE = 4` en `dashboard_model.lua`: los literales los exige `check_invariants.sh` y el modelo se carga en los smoke antes que los stubs de KOReader (no puede requerir `theme.lua`).
- Una reconstrucción completa hace 2 builds de la tarjeta (sonda del peor caso + página real) en vez de 1, pero el hero y la nav se construyen una sola vez y el resultado queda cacheado por clave de layout: las reconstrucciones siguientes hacen 0 sondas y paginar hace 1 build de la tarjeta.
- `check_invariants.sh`: la comprobación de `alpha = true` pasa de `stories_card.lua` a `pager.lua`; la de `getCropRegion` pasa a `body_wrapper.lua` (con `BodyWrapper` en `dashboard_body.lua`).
- Bugs previos corregidos de paso: el idiom `x and nil or y` siempre devolvía `y` (iconos de respaldo siempre activos y tareas terminadas sin etiqueta contadas como por vencer/vencidas).

### Verificación (2026-11-27, Linux dev, `luac5.1` / `lua5.1`)
| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guards actualizados para `pager.lua` y `body_wrapper.lua` |
| `./scripts/smoke_ui.sh` | PASS | 25 smokes. Nuevos: paginar = 1 región (la tarjeta) sin reconstruir el hero; tick del reloj = 1 región (el hero); cache de filas = 0 sondas; filtro de TODO'S = 2 regiones (chips + tarjeta); toque = 1 `fast` + 1 `ui` del control; sin restauración si la sección ya se repintó; cambio de pestaña = 1 `ui` sin `full`; slots táctiles ≥ 48dp; byline limpio; listas anidadas; zonas de toque y enlaces del pager; copia de enlaces |

Pendiente en PW5: escalas S–XL y apaisado; 100+ tareas; `logger` con tiempos de build/paint (objetivo: paginar < 300 ms); ghosting tras 20 toques con la inversión `fast`; tick del reloj bajo diálogos y tras suspend/resume; cambio de pestaña sin flash; `crash.log` sin `Error when loading`.

### Incidencia en PW5 (2026-11-27) — release 2.20.1
- **Síntoma:** el dashboard no abría. `crash.log`: `ERROR … onKindlehomeShowDashboard: ./ffi/blitbuffer.lua:601: attempt to index local 'color' (a nil value)`.
- **Causa raíz:** `TapIcon` hacía `if self.background ~= nil`. En LuaJIT los colores de Blitbuffer son cdata FFI y comparar cdata con `nil` invoca su `__eq`, que llama a `nil:getColorRGB32()`. Los smoke usaban colores numéricos en Lua 5.1 y no podían reproducirlo.
- **Corrección:** comprobar el color por veracidad (`if self.background then`).
- **Prevención:** `scripts/smoke/blitbuffer_stub.lua` crea colores cdata con el mismo contrato `__eq` bajo LuaJIT; `smoke_ui.sh` repite los smoke del dashboard y de TODO'S con `luajit` (verificado: fallan con el bug reintroducido, pasan con la corrección). `check_invariants.sh` rechaza `color/background/fgcolor ~= nil` y `== nil`.
- **Revisión de APIs contra KOReader v2026.07.1 real** (`/usr/lib/koreader/frontend`): existen `height_overflow_show_ellipsis`/`height_adjust` (TextBoxWidget), `truncate_with_ellipsis` (TextWidget), `UIManager:getTopmostVisibleWidget/unschedule/forceRePaint`, `Input.setClipboardText`, `radio`/`help_text` en TouchMenu. `HtmlBoxWidget:getLinkByPosition` espera coordenadas relativas y el widget ya sigue los enlaces antes que el pager, así que se eliminó la comprobación propia de enlaces.

## 17) Fases 45–49 — pestaña SHOPPING (release 2.21.0, hnmd 1.9.0)

Estado: **repo PASS (2026-11-28)**; matriz en Kindle PW5 pendiente.

### Contexto y decisiones

La pestaña 3 era un placeholder (`store`, «Coming soon»). El usuario pide sustituirla por **SHOPPING** con listas de compras. El contrato de hnmd subió a **1.9.0** durante el diseño y retiró `/shopping.md`, `/shopping/tags/{tag}.md` y `/shopping/top`: el módulo es **JSON-only** y la agrupación por pasillo pasa a ser responsabilidad del cliente.

Decisiones cerradas con el usuario:
- **Paridad de escritura con TODO'S**: alta idempotente, edición, borrado, marcar/desmarcar comprado, checkout masivo, alta masiva y vaciado de comprados.
- **Editor de 5 campos** (Item, `Qty unit`, `Price total`, Tags, Due date) + diálogo **Note…** para `details`, para que el teclado no tape el formulario.
- **Sin documentos Markdown**: además de no aportar valor frente a la lista nativa, 1.9.0 elimina las rutas. La vista es la única representación.

Decisiones técnicas:
- Se pinta desde `GET /shopping?status=all&limit=500&offset=N&due_days&tz` con paginación acotada (3×500) y dedupe por `id`; `counts`, `totals` y `tags` son globales del servidor.
- **Agrupación en la tarjeta**: pendientes por tag primario con cabeceras `#tag`, `Untagged` al final y `Purchased` (orden `purchased_at` desc, filas atenuadas). Un grupo que continúa en la página siguiente repite cabecera.
- **Filas medidas sobre todos los ítems** (no solo los filtrados) para que cambiar de filtro no relaje el layout, igual que F36; `worst_case` mide `page_size` ítems en `page_size` grupos.
- `untagged` no viene en `/shopping`; se deriva de la ventana cacheada (exacto en la práctica: el store limita a 1000 ítems y se piden hasta 3×500). Se evita una segunda petición; `/shopping/tags` queda documentado como fuente autoritativa si hiciera falta.
- Merge local determinista tras escribir: `counts` (open/purchased/total), contadores por tag y **totals** (precios), porque no dependen del reloj; `due_soon`/`overdue` se dejan del servidor y el refresco diferido los sustituye. Mismo patrón que F31/F35.
- `price_minor = ""` se envía como **JSON null** para borrar el precio (`0` es un precio válido); `unit`/`due_date` se borran con `""`. `POST` con `id` de cliente (`lib/id.lua`) y `PATCH`/`DELETE` con `If-Match: "revision"`; las masivas no lo llevan.
- `shopping_timezone` y `shopping_due_soon_days` son propios (no reutilizan los de TODO'S) para que los contadores del servidor y la clasificación local coincidan.
- **Moneda:** hnmd 1.9.0 fija `MXN` y elimina `SHOPPING_CURRENCY`; los `price_minor` existentes se reinterpretan como centavos mexicanos sin conversión. El cliente pinta `$24.00` por fila y `~$56.00 MXN` en totales, toma la moneda siempre de la respuesta (`totals.currency`), exige un ISO de 3 letras en el índice y **nunca** envía `currency` en create/update/bulk (`additionalProperties: false`). `price_minor` se valida como entero en cliente y tests.
- **Migración de caché monetaria:** el payload guarda `currency_mode = "server"`; `ShoppingState.load` elimina (`Cache:remove`) cualquier caché sin ese marcador o cuya moneda no cuadre con `totals.currency`, y refresca. Sin red, la vista queda no disponible antes que mostrar importes con símbolo equivocado.

### Fases

- [x] **45 — Cliente y estado.** `lib/id.lua` (extraído de `lib/todos.lua`), `lib/shopping.lua` (índice, CRUD, bulk, checkout por lotes de 200, clear, normalización, merge, parseo de cantidad/precio), `lib/shopping_state.lua` (`shopping.json`, ETag/304, TTL, stale, disabled), config (`shopping_enabled`, `_ttl_minutes`, `_due_soon_days`, `_timezone`), mensajes. Smokes `shopping_client.lua` y `shopping_state.lua`.
- [x] **46 — Modelo y tarjeta.** `DashboardModel.build_shopping` (grupos, chips de estado y pasillo, `totals_line`, pager, worst case), `ui/widget/shopping_card.lua` (badge `BUY`, refresco/`+`/`⋯`, cabeceras de pasillo, filas con checkbox/nota/editar/borrar, `apply_fill`), `ui/shopping_body.lua`.
- [x] **47 — Vista y navegación.** `ui/shopping.lua`, `main.lua` (`getShopping`, `onKindlehomeShowShopping`, acción Dispatcher, `nav`/`refresh`/`close`, alias `kh:nav:store`), `bottom_nav.lua`, iconos `nav/shopping*.svg` (renombrados desde `store`) y `action/more.svg`. `lib/status.lua` compartido por las tres vistas.
- [x] **48 — Escrituras.** Alta, edición por diff, borrado con confirmación, toggle con `If-Match`, `⋯` → checkout/alta masiva/vaciado (con `ConfirmBox`), errores centralizados, conflicto → invalidar + refrescar, refresco diferido tras escribir.
- [x] **49 — Gates, docs y release.** Guards nuevos en `check_invariants.sh` (incluye guard negativo de rutas retiradas y del placeholder `store`), smokes registrados en `smoke_ui.sh` (también en `luajit`), README/CHANGELOG/DESIGN/AGENTS/PLAN, `_meta.lua` 2.21.0 y zip.

### Desviaciones registradas (2026-11-28)

- La decisión de F16 («la pestaña STORE se queda como está») queda **superada** por la petición del usuario; no se reescribe el histórico de §16.
- **Sin `shopping_include_tags`**: en compras los pasillos son la agrupación principal; ocultarlos dejaría una lista plana sin utilidad. TODO'S conserva su toggle.
- El Markdown de compras planificado en el primer borrador del plan (v1) se descarta: el contrato 1.9.0 publicó su retirada antes de implementar. El cliente no llama a `/shopping/top` en ningún caso.
- `follow next_offset` no revalida cada página con ETag (solo la primera, como TODO'S); el `ETag` del índice corresponde al cuerpo final tras paginar y truncar, así que pedirlo por página no aporta.
- El alta masiva se expone como «Add several items…» (una línea por ítem) en el menú `⋯`, en lugar de un modal distinto, para no añadir un formulario paralelo.
- `Shopping.format_due`/`format_day` viven en `lib/dashboard_model.lua` (`format_due` ya existía allí): el modelo no puede requerir el cliente HTTP sin arrastrar `rapidjson`/`socket` a los smokes.
- Los buffers de compra no escriben nada en la carpeta de contenido: solo `cache/kindlehome/shopping.json`.

### Verificación (2026-11-28, Linux dev, `luac5.1` / `lua5.1` / `luajit`)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guards nuevos: wiring SHOPPING, pestaña sin `store`, iconos, guard negativo de rutas Markdown retiradas, vista sin cadena de documentos |
| `./scripts/smoke_ui.sh` | PASS | 28 smokes. Nuevos: `shopping_client.lua` (URL, 304, paginación/dedupe/cap, CRUD, validación sin red, bulk 100/200, moneda MXN, ausencia de `currency` en escrituras, `price_minor` entero, merge), `shopping_state.lua` (cache, ETag/304, descarte de caché con moneda heredada, stale, disabled) y `shopping.lua` (modelo con grupos `#frescos`/`#limpieza`/`Untagged`/`Purchased`, totales `$ … MXN`, chips, editor de 5 campos + nota, escrituras, `⋯`, cambio de pestaña sin `full`); `shopping.lua` también bajo `luajit` |

Pendiente en PW5: escalas S–XL y apaisado con grupos; 100+ ítems y páginas con cabecera repetida; teclado del editor de 5 campos y del diálogo de nota; checkout >200 y vaciado; `412` real entre dos dispositivos; `crash.log` sin `Error when loading`.

## 18) Fase 50 — páginas empaquetadas por altura en TODO'S y SHOPPING

### Motivo y causa raíz

Reporte (capturas PW5, `2.21.0`): las listas de TODO'S y SHOPPING dejan un hueco bajo la última fila, reduciendo los ítems por página. Con `#kindlehome` (9 tareas) el pager decía `Page 2 of 3` con 4 filas: cabía una quinta. En shopping, 11 ítems abiertos daban `Page 1 of 3` con 4 ítems y 3 cabeceras.

La causa era una cadena de decisiones, no un problema de estilos:

1. `DEFAULT_ROWS = 6` actuaba como **techo**: `MAX_ROWS = 10` solo se usaba para clampear `preferred` (que ya valía 6), así que era una constante muerta.
2. La búsqueda de ajuste era **solo descendente**: se medía `preferred` y, solo si no cabía, se probaba `1..preferred-1`. Nunca se probaba crecer.
3. El probe medía el **peor caso del filtro**: la fila más alta (con `details`) y, en shopping, hasta una cabecera por fila. Una sola fila alta fijaba el conteo de todas las páginas, aunque la página real tuviera filas cortas.
4. `apply_fill` absorbía el sobrante con un `VerticalSpan` en blanco antes del pager: el hueco visible.

Alturas reales por fila (escala 1.0, `theme.lua`): 48 dp (slot táctil, título de 1 línea), 65 dp (título de 2 líneas) y 105 dp (con `details`).

### Decisiones

- Nuevo `lib/render/list_fit.lua`, sin dependencias (lo requieren los cuerpos y el modelo): `PREFERRED_ROWS = 6`, `HARD_CAP = 24`, `DASHBOARD_CAP = 10`, `ceiling()` (cota geométrica con el slot de 48 dp), `paginate()` (empaquetado por cursor) y `page_at()`.
- **Empaquetado por altura real**: cada página empieza en un cursor y el cuerpo mide la tarjeta con las filas que esa página va a pintar (título, `details` y cabeceras de pasillo reales), creciendo hasta que la siguiente fila ya no cabe. El sobrante queda siempre por debajo de una fila.
- La primera comprobación es «¿cabe toda la lista en una página?»: una lista corta se muestra entera y sin pager, en vez de partirse por el alto del pager.
- `preferred` es un punto de partida, nunca un techo. `ceiling = min(HARD_CAP, budget / min_row_h, visible_count)`.
- Las páginas se encadenan por cursor (`breaks = { {offset, count}, … }`) y el pager usa `M = #breaks`. Se cachean por layout key (viewport, escala, filtros, datos y `rows_digest`), así que girar página, el tick del reloj o un refresco sin cambios de geometría no re-miden.
- `rows_digest`: hash barato de `#title`, `#detail_preview`, `has_details` y `group_key` de las filas filtradas. Invalida el layout si se edita un título sin cambiar `longest`.
- `apply_fill` vuelve a ser **un único relleno antes del divisor/pager**: no se inserta nada entre filas. La altura total de la tarjeta no cambia, así que `replace_section` sigue funcionando en los giros de página.
- `lib/dashboard_model.lua` acepta `task_offset`/`todos_pages` y `item_offset`/`shopping_pages`; el cuerpo es dueño del cursor. Se elimina el probe `worst_case` de TODO/SHOPPING y el `group_budget`/`__probe__` sintético.
- Las filas formateadas se cachean por tabla de estado (claves débiles) para que los múltiples probes de un layout no reformateen todo el store; el cache muere con el `last_state` que reemplaza la vista en cada refresco.
- El dashboard conserva su comportamiento documentado (preferred 4 como techo, degrada a 1 antes de hacer scroll).

### Desviaciones registradas

- **Cambio de comportamiento:** un cambio de filtro ya no permuta secciones sin reconstruir el cuerpo; ahora reconstruye el cuerpo una vez dentro del mismo Shell (refresco regional `"ui"`, nunca `"full"`). Es necesario para re-empaquetar con el filtro activo. Smokes de TODO'S y SHOPPING actualizados.
- **Se descartó el reparto entre filas** de la primera iteración de esta fase: con una lista corta (3 tareas) metía ~266 px de hueco tras cada fila. El usuario pidió no tocar el espaciado entre ítems y, en su lugar, meter más ítems; de ahí el empaquetado por cursor.
- `ListFit.DASHBOARD_CAP` sustituye al `10` local de `ui/dashboard_body.lua` y al clamp del modelo; el crecimiento no se aplica a Top Stories.
- **Coste:** empaquetar mide ~2 veces por página (la anterior como estimación) y una comprobación inicial de página única. En 100 ítems son ~22 medidas, cacheadas por layout; el cache de filas evita reformatear el store en cada medida. Medir en PW5; si molesta, se puede cambiar la medición por suma de alturas de fila.

### Verificación (2026-11-29, Linux dev, `luac5.1` / `lua5.1` / `luajit`)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guard «list pages packed by real height»: `ListFit.paginate/page_at/ceiling` en ambos cuerpos, `model_window`, `task_offset`/`item_offset`, `rows_digest`, `_pagination`, sin `full_page`/`slot.container` en las tarjetas |
| `./scripts/smoke_ui.sh` | PASS | `list_fit.lua`: 20 filas de 48 dp → 10/página; 9 de 105 dp → 4/4/1; mixto 3×105+17×48 → 6/10; lista corta en una página; `nil` si una fila no cabe. `todos.lua`/`shopping.lua`: la página crece a 10/9 filas, los breaks son contiguos, el giro de página reutiliza el cache (`probes == 0`) y repinta solo la tarjeta, y `apply_fill` inserta un único bloque de 54 px. Ambos bajo `luajit` |
| Simulación con alturas reales (viewport 813 dp, 484 dp de lista) | PASS | 20 títulos de 1 línea: 10/página; 2 líneas: 4/página; mixto 3×105 + 17×48: 6 en la primera página y 10 en las siguientes (antes 5 en todas) |

Pendiente en PW5: comprobar con `#kindlehome` (9) y shopping (11) que entra la fila que falta; escalas 0.85/1.0/1.6 y apaisado; listas de 100+ ítems y coste del primer empaquetado; `crash.log` sin `Error when loading`.

## 19) Fase 51 — una acción por destino en las filas de TODO'S y SHOPPING (release 2.23.0)

### Motivo y causa raíz

En 2.22.0 cada fila ofrecía tres caminos para dos destinos:

1. **Tocar la fila** abría el editor completo (`rename_task` en TODO'S, `edit_item` en SHOPPING), es decir, un modal con teclado virtual.
2. **El lápiz** abría **exactamente el mismo** editor (`on_edit_details` → `edit_details` → `rename_task`; en SHOPPING `kh:shopping:edit`).
3. **El ojo** abría un `TextViewer` con **solo** el campo `details`; si la tarea no tenía nota, mostraba el aviso "No details for this task" y no abría nada.

La redundancia real era fila ↔ lápiz; el ojo era el único camino de lectura, pero estrecho (nunca mostraba título, tags, vencimiento, cantidad o precio) y con un callejón sin salida cuando no había nota. En e-ink el peor error posible era además el más probable: un roce en la fila (el control más grande) abría el modal de 4/5 campos con teclado, con su descarga de refresco.

### Decisiones

- **Un destino por control**: la fila completa es el camino de lectura y el lápiz el único camino de escritura. El checkbox y la papelera conservan su comportamiento (marcar y eliminar con confirmación).
- **Se elimina el ojo**: fuera `assets/icons/action/eye.svg`, el fallback `notice-info`, `on_details`/`on_edit_details`/`edit_details`, el URI `kh:todos:details`/`kh:shopping:details` (sin generadores externos) y los mensajes `todos_no_details`/`shopping_no_details`.
- **La fila abre una vista, no la nota**: `TodosView:view_task(row)` y `ShoppingView:view_item(row)` reciben la **fila ya formateada** por `lib/dashboard_model.lua` (título, `meta`, `details`, `group_label`, `done`/`purchased`), así que la vista reutiliza las mismas cadenas de la lista y no duplica formateadores de fecha/precio.
- **La vista siempre pinta algo**: el **título completo** en la primera línea (la barra de la ventana lo elide: `si tengo un filtro tag seleccionado, auto…`), `Status: Open|Done`, la línea `meta` de la fila (se omite el `—` de TODO'S), `Aisle: #<pasillo>` solo en ítems pendientes y la nota completa o `No notes.`. Abrir una tarea sin nota ya no es un aviso sin salida.
- **Título completo en el cuerpo**: el `TextViewer` sigue recibiendo el título para la barra, pero el cuerpo lo repite como primera línea (y una línea en blanco después) para que un título largo nunca quede sin salida. Cubierto en ambos smokes con `text:find(title) == 1`.
- **Ancho recuperado**: el slot del ojo ocupaba 48 dp (≈96 px en PW5) de cada fila; el texto gana ese ancho (≈13 %), lo que reduce los títulos de 2 líneas y, con el empaquetado por altura de la Fase 50, puede subir una fila por página.
- **Se mantiene el preview** de 2 líneas de la nota en la fila: patrón «preview recortado → expandir» y el título completo ya no queda truncado sin salida.

### Desviaciones registradas

- **Cambio de comportamiento:** tocar la fila ya no abre el editor. Editar cuesta 1 toque en el lápiz (48 dp) y 2 si se pasó primero por la vista; se acepta a cambio de no abrir el teclado por accidente. `on_rename` (TODO'S) desaparece porque su único consumidor era el `TapRow`.
- **Se descartó la expansión en línea** (acordeón) de la nota: rompe el empaquetado por altura, re-mide la página y provoca un salto de layout en e-ink.
- **La vista es de solo lectura**, sin botones propios (Editar/Marcar/Eliminar): `TextViewer` nativo da scroll, cierre por toque/back y cero widgets nuevos. Si en PW5 se echa en falta, la Fase 51b puede añadir un panel con acciones sin tocar las tarjetas.
- **Descubribilidad:** no se añade chevron `›`. El feedback de inversión de `PressFeedback` sobre la fila es la única pista; si en dispositivo no se lee, se puede añadir un glifo de ~8 dp sin recuperar el slot de 48 dp.
- El smoke de SHOPPING no re-verifica la vista tras una escritura porque `merge_payload` del stub devuelve siempre los ítems originales; el caso equivalente (la vista refleja la nota guardada) sí se cubre en `todos.lua`, cuyo stub sí fusiona la respuesta.

### Verificación (2026-11-29, Linux dev, `luac5.1` / `lua5.1` / `luajit`)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guard «row actions»: sin `eye.svg`, sin `"action", "eye"` en las tarjetas, sin `show_details`, `on_view` cableado en ambas, un único `on_edit` por fila, `view_task`/`view_item` presentes y `No notes.` en ambas vistas |
| `./scripts/smoke_ui.sh` | PASS | `todos.lua`: la fila abre el viewer (título como primera línea del cuerpo, `Status: Open`, `#casa`, nota completa) y **no** el editor; tarea sin nota → `No notes.`; la vista refleja la nota guardada; un lápiz por fila, ningún `eye.svg`; el lápiz conserva el prefill. `shopping.lua`: título al inicio del cuerpo, `Status: Pending`, `Aisle: #frescos`, `2 kg` y la nota; sin nota → `No notes.`; un lápiz por fila. Ambos bajo `luajit` |
| Sin referencias huérfanas | PASS | `grep` de `eye`, `show_details`, `on_details`, `on_rename`, `edit_details`, `no_details` en `kindlehome.koplugin/` y `scripts/` solo en este ledger |

Pendiente en PW5: abrir/cerrar la vista 5 veces sin ghosting (repintado de `PressFeedback` con el `TextViewer` encima); reempaquetado con `#kindlehome` (9) y shopping (11) tras recuperar 48 dp por fila; título de 40 caracteres y nota de 1000 bytes; escalas S–XL y apaisado; `crash.log` sin `Error when loading`.

## 20) Fase 52 — nuevo tag/pasillo precargado desde el filtro (release 2.24.0)

### Motivo y causa raíz

Crear una tarea mientras se mira un tag filtrado costaba volver a teclear el tag: con `#dev` activo, `TodosView:add_task` abría el modal con el campo *Tags* siempre vacío (`prompt_task(_("New task"), "", "", "", "", …)`), así que la tarea nacía sin tag, fuera de la lista que el usuario tenía delante. SHOPPING repetía el patrón exacto: `prompt_item` sembraba el campo Tags desde `item.tags`, y en creación `item` era `nil`.

### Decisiones

- **Una regla, un helper**: `DashboardModel.filter_tag_seed(filter, parse_tags)` (en `lib/dashboard_model.lua`, dueño del centinela) devuelve el tag canónico **sin `#`** —la misma forma que `tags_to_input` y que el editor de SHOPPING— o `""`. Con una implementación única ambas vistas no duplican la regla del centinela.
- **El centinela no es un tag**: `UNTAGGED_FILTER = "__untagged__"` empieza por `_` y no cumple `TAG_PATTERN = ^[a-z0-9][a-z0-9_%-]*$` (`lib/todos.lua`, `lib/shopping.lua`), así que sembrarlo haría que Save respondiera «invalid tags». Se excluye explícitamente y se valida de forma defensiva con el `parse_tags` de cada cliente: cualquier filtro que no produzca exactamente un tag (`"all"`, basura) también devuelve `""`.
- **TODO'S**: `TodosView:_new_task_tags()` pasa el seed como 3.er argumento de `prompt_task`; `add_task` ya no envía `""`. El lápiz (`rename_task`) sigue precargando los tags de la tarea: no se toca.
- **SHOPPING**: `prompt_item(title, item, on_save, initial_tags)` gana un 4.º argumento **opcional** (el campo Tags queda `initial_tags or table.concat(item.tags or {}, " ")`), y `add_item` pasa `self:_new_item_tags()`. `edit_item` no cambia y el modal conserva sus 5 campos.
- **El foco no se mueve**: solo se precarga el texto del campo Tags; el teclado sigue abriendo en *Task*/*Item*, que es lo que el usuario va a escribir.
- **Se ve el resultado**: la tarea/ítem nace con ese tag, así que `_apply_local` la deja visible en la lista filtrada al instante, sin esperar al refresco diferido.

### Desviaciones registradas

- **No se limpia el filtro al crear**: el usuario sigue donde estaba. Limpiarlo devolvería la lista completa y escondería entre el resto la fila recién creada.
- **El seed es texto editable**, no un tag fijo: se puede ampliar (`dev urgente`) o borrar, y no se re-aplica al editar una fila existente.
- **Sin indicación visual extra** dentro del modal: el propio valor del campo ya lo comunica y un chip adicional reduciría el ancho útil del formulario.
- **Guard nuevo barato**: `check_invariants.sh` exige `DashboardModel.filter_tag_seed` y su uso en ambas vistas (`_new_task_tags`/`_new_item_tags`), para que nadie vuelva a enviar el campo vacío.
- Los smokes abren el modal de creación dentro de un filtro (`#casa`, `#frescos`) y con `view.tag_filter = "__untagged__"`; los diálogos extra se registran antes de que los smokes existentes tomen `dialogs[#dialogs]`, así que no alteran sus aserciones.

### Verificación (2026-11-29, Linux dev, `luac5.1` / `lua5.1` / `luajit`)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guard «filter-seeded creates»: `filter_tag_seed` en el modelo y cableado en `ui/todos.lua`/`ui/shopping.lua` |
| `./scripts/smoke_ui.sh` | PASS | `todos.lua`: crear con `#casa` filtra → campo Tags `casa` y *Task* vacío; `__untagged__` → vacío; «No filter» → vacío. `shopping.lua`: con `#frescos` → `frescos` y nombre/cantidad/precio vacíos; `__untagged__` y «No filter» → vacío. Ambos bajo `luajit` |

Pendiente en PW5: crear tarea con `#dev` y comprobar que aparece en la lista filtrada sin teclear el tag; lo mismo en shopping con `#frescos`; escalas S–XL y `crash.log` sin `Error when loading`.

## 21) Fase 53 — sello de finalización en TODO'S y SHOPPING (release 2.25.0)

### Motivo y causa raíz

hnmd rellena `done_at` y `purchased_at` con la hora del servidor en todos los caminos de escritura (`internal/api/todo_write.go`, `internal/api/shopping_write.go`, `store.UpdateManyPurchased`), y el cliente ya normalizaba ambos campos (`lib/todos.lua`, `lib/shopping.lua`). La lista, sin embargo, no los pintaba: `todo_row` solo mostraba tags y vencimiento, y `item_row` reducía `purchased_at` al día (`shop_day` → `Bought 27 Nov`). La vista de solo lectura reutiliza `row.meta`, así que tampoco tenía la hora.

### Decisiones

- **Un único formateador** en `lib/dashboard_model.lua`: `format_completed_at(iso, opts, now)` → `27 Nov, 14:00` (o `27 Nov 2025, 14:00` si el año no es el actual). Usa `parse_time` para convertir el RFC3339 UTC a hora local, `MONTHS` para el mes (el locale C del Kindle puede no ser inglés) y `fmt_clock` para respetar `ui_clock_24h`.
- **El sello encabeza la meta** en filas completadas (`Done … · #tag · Due …`, `Bought … · 4 · $1.10`): `line_fit` recorta por la derecha y el dato nuevo no debe ser el primero que desaparece en pantallas estrechas o escalas grandes.
- **Hora absoluta**, no relativa: las vistas no tienen tick de reloj, así que «2 h ago» quedaría obsoleto hasta el siguiente refresco y obligaría a repintar la tarjeta cada minuto.
- **Sin tokens nuevos**: misma línea `label_md` en `muted`; sin icono, color ni segunda línea.
- **Sin dato, sin sello**: `done_at`/`purchased_at` nulos (filas anteriores a que el backend los rellenara) o un ISO inválido no inventan fecha; `updated_at` no se usa como sustituto porque no es la hora de finalización.
- Los caches de filas (`todo_rows_cache`, `shop_rows_cache`) añaden `use_24h` a la clave: sin eso, cambiar 12/24 h en Ajustes reutilizaría filas con la hora vieja.
- **La vista de solo lectura no cambia**: ya pinta `row.meta` completo, con el sello dentro.

### Desviaciones registradas

- Se descartó la edad relativa («Done 2 h ago») por el coste de refresco y porque quedaría congelada hasta el siguiente refresco.
- Se descartó una segunda línea `label_sm` solo para completadas: cambia la altura de fila y obliga a re-empaquetar las páginas de la Fase 50.
- Se mantiene el vencimiento en filas hechas (`Due …`): la vista de solo lectura lo reutiliza y no hay un campo aparte. Si en PW5 resulta ruidoso, una fase posterior puede omitirlo solo en la fila.
- El sello se pinta en hora local del dispositivo, igual que el reloj del hero y los presets de vencimiento; el plugin ya asume que el reloj del Kindle coincide con la zona configurada.
- `shop_day` desaparece: era el único consumidor de la fecha sin hora y quedaría como código muerto.

### Verificación (2026-11-29, Linux dev, `luac5.1` / `lua5.1` / `luajit`)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | `OK: all kindlehome.koplugin Lua files parse as Lua 5.1 (luac5.1)` |
| `./scripts/check_invariants.sh` | PASS | Guard «completion stamps»: `format_completed_at` en el modelo, `Done " .. completed`/`Bought " .. completed` en las filas, `use_24h` en los caches, y ausencia de `shop_day` o de iconos `done/completed/bought` |
| `./scripts/smoke_ui.sh` | PASS | 30 smokes. Nuevo `completion_time.lua`: 12 h (`15 Jun, 2:05 PM`) y 24 h (`15 Jun, 14:05`), año solo si difiere, offsets RFC3339 y valores vacíos o inválidos. `todos.lua`: la fila hecha empieza por `Done`, `done_at` llega a la fila, 12/24 h cambia el sello (clave de cache), la fila abierta no lleva sello, una tarea hecha sin `done_at` no inventa fecha y la vista lo muestra. `shopping.lua`: la fila comprada empieza por `Bought`, conserva el precio, 12/24 h cambia el sello, el pendiente no lo lleva y la vista lo muestra. `todos_client.lua`/`shopping_client.lua`: el merge conserva `done_at` y el toggle genera `purchased_at` |
| Simulación de zonas (UTC, America/Mexico_City, Europe/Madrid, Asia/Tokyo, Pacific/Kiritimati) | PASS | `Done 22 Nov, 3:00 PM` (UTC) → `9:00 AM` (México) → `4:00 PM` (Madrid) → `23 Nov, 12:00 AM` (Tokio); una finalización de 2024 conserva el año |

Pendiente en PW5: lista con hechas y compradas a escalas S–XL y apaisado; 12 h y 24 h; tarea antigua sin `done_at`; comprobar que el número de filas por página no cambia (el sello no altera la altura) y `crash.log` sin `Error when loading`.

## 22) Fase 54 — Device token en Kindle (release 2.26.0)

### Motivo

hnmd 1.10.0 introdujo login JWT y device tokens de 90 días. El plugin ya podía
usar el token como Bearer sin cambios de protocolo, pero la UI seguía hablando
de «API key» y no explicaba cómo generarlo, cuánto dura ni cómo revocarlo.

### Decisiones

- Mantener la clave de configuración `hnmd_api_key` para no romper
  `settings/kindlehome.lua`; solo cambia la presentación y la documentación.
- Renombrar la fila y el diálogo a **Device token**, con ayuda que apunta a
  **Kh → Settings → Devices** y a `POST /v1/auth/devices`.
- El mensaje `http_401` pasa a «Invalid or expired token» y los mensajes de
  escritura deshabilitada dejan de mencionar `API_KEYS`.
- No añadir login/refresh dentro del plugin: el device token de 90 días se
  genera desde la web/PWA y se pega una vez. Un 401 obliga a regenerarlo.
- Documentar la ventana `AUTH_MODE=dual`: la API key antigua sigue funcionando
  hasta que el backend pase a JWT-only.

### Deuda técnica A6

- Cuando hnmd pase a `AUTH_MODE=jwt` y elimine `API_KEYS`, renombrar
  `hnmd_api_key` a `hnmd_device_token` con migración de settings y retirar las
  menciones legacy de README, AGENTS y mensajes.
- El plugin no refresca tokens: a los 90 días el usuario debe generar otro
  desde **Kh → Settings → Devices**. Un diálogo de login dentro del plugin
  sigue fuera de alcance.
- A6 incluye eliminar el modo dual del backend, actualizar OpenAPI a 2.0.0 y
  retirar `PROTECT_HEALTH`.

### Verificación (2026-11-30, Linux dev)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | Todos los módulos parsean con `luac5.1` |
| `./scripts/check_invariants.sh` | PASS | Invariantes del plugin intactos |
| `./scripts/smoke_ui.sh` | PASS | 30 smokes; `menus.lua` exige «Device token» y el Clear sigue cerrando su diálogo |

Pendiente en PW5: abrir **Account & server**, comprobar la etiqueta *Device
token*, pegar un token generado desde Kh → Devices, verificar Top Stories,
TODO'S y SHOPPING, y confirmar que el `401` tras revocar muestra el mensaje
nuevo.

## Fase 29 — Migración TODO'S a hnmd 2.0.0 (2026-11-30)

Estado: implementada en repo; verificación en PW5 pendiente.

- `lib/todos.lua`: `API_VERSION=2`, `parent_id/position/children_*`, orden
  forestal, `create` con `parent_id`, `move` con `If-Match` y `JSON null`,
  `has_children` y árbol de payloads parciales.
- `lib/todos_state.lua`: descarta cacheados con `payload.schema_version != 2`
  antes de pintar TODO'S.
- `lib/dashboard_model.lua`: filas con profundidad/progreso, filtros como
  bosque y layout keys que incluyen la jerarquía.
- `ui/widget/todos_card.lua`: indentación con `Theme.space.gutter`, More de
  48dp y separación `Theme.space.sm`.
- `ui/todos.lua`: More, Add subtask, Move up/down, Make subtask, Change parent,
  Make top-level, borrado bloqueado y vista de lectura con subtareas.
- `ui/messages.lua`: mensajes de `has_children`, padre/posición, límite y
  contrato no soportado.
- `ui/todos.lua`: al crear una subtarea, el editor precarga las tags del
  padre primero y después el filtro activo si cabe (máx. 10). Es una copia
  editable, no herencia persistente; el backend sigue guardando solo los tags
  explícitos.

### Verificación (2026-11-30, Linux dev)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | Todos los módulos parsean con `luac5.1` |
| `./scripts/check_invariants.sh` | PASS | Invariantes del plugin intactos |
| `./scripts/smoke_ui.sh` | PASS | 30 smokes, incluidos árbol, More, move, progreso y caché schema 1 |

Pendiente en PW5: instalar 3.0.0 sobre 2.26.0, crear raíz/subtareas, comprobar
indentación/progreso, More, move/reparent, borrado bloqueado y que una caché
1.x se descarta sin pintar la lista plana.

## Fase 30 — Subtareas en el TODO'S existente (2026-11-30)

Estado: implementada en repo; verificación en PW5 pendiente.

- `ui/todos.lua`: `Open subtasks (n)…` en el More de una raíz con hijos.
- `open_subtasks`/`close_subtasks`: modo scoped en el mismo `TodosView`, con
  `scope_parent`, título dinámico y retorno a los filtros/página anteriores.
- `lib/dashboard_model.lua`: `opts.parent_id` filtra a los hijos, los pinta como
  raíces y calcula contadores de status solo sobre el scope. Las tags no se
  muestran dentro del scope.
- `ui/todos_body.lua`: oculta los chips de tag en scoped; conserva status chips
  y paginación por altura.
- `ui/widget/todos_card.lua`: botón Back en la cabecera de la tarjeta y título
  **SUBTASKS**.
- No hay `TouchMenu` para gestionar subtareas; se reutilizan las filas,
  checkbox, lápiz, More y papelera actuales. Editar/mover una subtarea hecha
  conserva `done`; solo el toggle lo cambia. El `+` de la tarjeta dentro del
  scope crea una hija del padre explorado, no una raíz.
- `lib/todos.lua`: `reindex_siblings` replica la renumeración del backend en
  create/delete/move. La respuesta de movimiento solo trae la tarea movida; sin
  este paso el orden optimista quedaba empatado hasta el refresco.
- `show_task_actions`: muestra Move up/down siempre que haya hermanos y
  deshabilita solo el borde; antes ocultaba una de las dos opciones.
- `dashboard_model.order_todo_rows`: en scoped ordena por `position` sin la
  partición Open/Done de las raíces. Sin esto, mover una subtarea hecha entre
  abiertas parecía un no-op aunque el backend y el merge ya hubieran cambiado
  `position`.
- No hay cambios de backend: el scope usa el payload actual y `move`.

### Verificación (2026-11-30, Linux dev)

| Gate | Resultado | Evidencia |
| --- | --- | --- |
| `./scripts/check_lua51.sh` | PASS | Todos los módulos parsean con `luac5.1` |
| `./scripts/check_invariants.sh` | PASS | Invariantes del plugin intactos |
| `./scripts/smoke_ui.sh` | PASS | Scope, subtarea hecha, status scoped, tags ocultos y Back |

Pendiente en PW5: abrir Open subtasks en una raíz, comprobar subtareas hechas,
editar/mover una hecha, usar Back y verificar paginación con muchos hijos.
