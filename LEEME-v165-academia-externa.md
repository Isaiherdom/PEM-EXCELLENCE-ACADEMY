# v165 · Academia externa (portal de aliados)

Un portal **aparte** para capacitar a clientes, proveedores y contratistas. No usa el login de Microsoft ni muestra la academia interna.

## Antes de publicar (1 paso, 1 minuto)
1. Abre Supabase > **SQL Editor**.
2. Pega todo el archivo `SQL-v165-academia-externa.sql` y da **Run**. (Crea las tablas y carga 4 cursos. Se puede correr más de una vez.)
3. Copia esta versión sobre tu proyecto con GitHub Desktop, commit y push.

## Cómo se usa
- **Tú (administrador):** menú Administrador > **Academia externa**.
  1. «Invitar empresa»: nombre, tipo y cursos que debe completar. Se genera un código y se copia el **enlace de invitación**.
  2. Mándale ese enlace a tu contacto en la empresa.
  3. En el panel ves quién se registró, quién ya quedó habilitado y qué constancias están por vencer. Hay botón de descarga CSV.
- **El externo:** abre el enlace (`/aliados/`), escribe su nombre y correo, toma los cursos, presenta el examen (aprueba con 80%) y descarga su constancia con folio.
- **Verificación:** cualquiera puede comprobar un folio en `/aliados/verificar.html`.

## Cursos incluidos (se pueden cambiar o ampliar en la tabla `ext_cursos`)
1. Inducción de seguridad para contratistas (35 min)
2. Código de ética y antisoborno (25 min)
3. Requisitos de calidad para proveedores (40 min)
4. Cuidado del medio ambiente en sitio (30 min)

Cada uno: 5-6 partes de lectura y examen de 8 preguntas. Vigencia de 12 meses.

## Por revisar contigo
- El texto de los cursos es **genérico** (basado en buenas prácticas ISO 9001/14001/45001/37001). Revísalo y ajústalo a procedimientos y reglas de PEM.
- En el curso de ética, la sección «Cómo denunciar» pide el medio de denuncia a su contacto en PEM. Si tienes un correo o línea oficial, conviene ponerlo.

## Seguridad
- Los externos **no tienen cuenta**: todo pasa por funciones de la base de datos con su propio token. No pueden leer tablas ni ver respuestas correctas del examen.
- Las tablas solo las ve un administrador. La academia interna no cambia.
- Un código se puede invalidar con «Nuevo código» o «Desactivar».

## Otros cambios
- `assets/shell.js` (?v=6): nueva opción «Academia externa» en el menú de Administrador.
- Inicio, Mi perfil y las escuelas no se tocaron.

## Pendiente para después
- Envío automático del enlace por correo (queda ligado al proyecto de correos con Microsoft 365).
- Un dominio propio como `aliados.pemoilgas.com` (cuando se migre a Cloudflare Pages).
- Código QR en la constancia.
