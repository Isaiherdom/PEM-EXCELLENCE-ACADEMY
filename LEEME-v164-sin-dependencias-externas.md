# PEM Excellence Academy — v164 (sin dependencias externas de scripts)

Motivo: la plataforma no cargaba con datos móviles (Telcel, Movistar, AT&T…).
La plataforma descargaba la librería de Supabase desde cdn.jsdelivr.net en cada página; si una red bloquea o
no resuelve ese dominio, todo el sitio se queda sin funcionar.

Cambios:
- Supabase (`assets/supabase-js.umd.js`, v2.120.0) ahora se sirve desde la propia plataforma: 274 páginas actualizadas.
- Chart.js (`assets/chart.umd.min.js`) y SheetJS (`assets/xlsx.full.min.js`) también locales (Mi desarrollo y Dashboard).
- Ya no hay ninguna referencia a jsdelivr en el sitio.
- Lo único externo que sigue siendo necesario: la base de datos (hdvqxjgittoaloutxzma.supabase.co) y el inicio de sesión de Microsoft.
