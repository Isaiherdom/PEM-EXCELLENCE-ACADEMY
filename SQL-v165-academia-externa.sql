-- v165 · Academia externa (portal de aliados). Pega TODO este archivo en Supabase > SQL Editor > Run.
-- Es seguro ejecutarlo más de una vez.

-- Portal de aliados (capacitación externa para clientes, proveedores y contratistas)
create table if not exists public.ext_cursos (
  slug text primary key,
  titulo text not null,
  area text not null,
  color text not null default '#A23B72',
  descripcion text,
  minutos int not null default 30,
  vigencia_meses int not null default 12,
  minimo int not null default 80,
  orden int not null default 0,
  activo boolean not null default true,
  secciones jsonb not null default '[]',
  preguntas jsonb not null default '[]'
);
create table if not exists public.ext_empresas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  tipo text not null default 'proveedor' check (tipo in ('cliente','proveedor','contratista')),
  codigo text not null unique,
  cursos text[] not null default '{}',
  activa boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.ext_personas (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.ext_empresas(id) on delete cascade,
  nombre text not null,
  correo text not null,
  puesto text,
  token uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default now(),
  ultimo_acceso timestamptz
);
create unique index if not exists ext_personas_correo_uq on public.ext_personas (empresa_id, lower(correo));
create table if not exists public.ext_avance (
  id uuid primary key default gen_random_uuid(),
  persona_id uuid not null references public.ext_personas(id) on delete cascade,
  curso_slug text not null references public.ext_cursos(slug) on delete cascade,
  calificacion int not null default 0,
  aprobado boolean not null default false,
  folio text unique,
  fecha timestamptz not null default now(),
  vence timestamptz,
  intentos int not null default 1,
  unique (persona_id, curso_slug)
);
alter table public.ext_cursos enable row level security;
alter table public.ext_empresas enable row level security;
alter table public.ext_personas enable row level security;
alter table public.ext_avance enable row level security;
revoke all on public.ext_cursos, public.ext_empresas, public.ext_personas, public.ext_avance from anon;
drop policy if exists ext_cursos_admin on public.ext_cursos;
create policy ext_cursos_admin on public.ext_cursos for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists ext_empresas_admin on public.ext_empresas;
create policy ext_empresas_admin on public.ext_empresas for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists ext_personas_admin on public.ext_personas;
create policy ext_personas_admin on public.ext_personas for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists ext_avance_admin on public.ext_avance;
create policy ext_avance_admin on public.ext_avance for all to authenticated using (public.is_admin()) with check (public.is_admin());

create or replace function public.ext_persona_de(p_token uuid) returns public.ext_personas
language sql security definer set search_path=public as $$
  select p.* from ext_personas p join ext_empresas e on e.id=p.empresa_id where p.token=p_token and e.activa limit 1 $$;
revoke all on function public.ext_persona_de(uuid) from public, anon, authenticated;

create or replace function public.ext_registrar(p_codigo text, p_nombre text, p_correo text, p_puesto text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare e ext_empresas; p ext_personas;
begin
  if coalesce(trim(p_nombre),'')='' or p_correo !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return jsonb_build_object('error','datos'); end if;
  select * into e from ext_empresas where upper(codigo)=upper(trim(p_codigo)) and activa;
  if not found then return jsonb_build_object('error','codigo'); end if;
  select * into p from ext_personas where empresa_id=e.id and lower(correo)=lower(trim(p_correo));
  if found then
    update ext_personas set nombre=trim(p_nombre), puesto=nullif(trim(coalesce(p_puesto,'')),''), ultimo_acceso=now() where id=p.id returning * into p;
  else
    insert into ext_personas(empresa_id,nombre,correo,puesto,ultimo_acceso)
    values(e.id,trim(p_nombre),lower(trim(p_correo)),nullif(trim(coalesce(p_puesto,'')),''),now()) returning * into p;
  end if;
  return jsonb_build_object('token',p.token);
end $$;

create or replace function public.ext_portal(p_token uuid) returns jsonb
language plpgsql security definer set search_path=public as $$
declare p ext_personas; e ext_empresas; cs jsonb; n_ok int; n_tot int;
begin
  p := ext_persona_de(p_token);
  if p.id is null then return jsonb_build_object('error','sesion'); end if;
  select * into e from ext_empresas where id=p.empresa_id;
  update ext_personas set ultimo_acceso=now() where id=p.id;
  select coalesce(jsonb_agg(jsonb_build_object(
      'slug',c.slug,'titulo',c.titulo,'area',c.area,'color',c.color,'descripcion',c.descripcion,
      'minutos',c.minutos,'vigencia_meses',c.vigencia_meses,'n_preguntas',jsonb_array_length(c.preguntas),
      'estado', case when a.aprobado and a.vence>now() then 'aprobado' when a.aprobado then 'vencido' else 'pendiente' end,
      'calificacion',a.calificacion,'folio',case when a.aprobado then a.folio end,'vence',a.vence) order by c.orden),'[]')
    into cs
  from ext_cursos c left join ext_avance a on a.curso_slug=c.slug and a.persona_id=p.id
  where c.activo and c.slug = any(e.cursos);
  select count(*) filter (where x->>'estado'='aprobado'), count(*) into n_ok, n_tot from jsonb_array_elements(cs) x;
  return jsonb_build_object('persona',jsonb_build_object('nombre',p.nombre,'correo',p.correo),
    'empresa',jsonb_build_object('nombre',e.nombre,'tipo',e.tipo),'cursos',cs,
    'aprobados',n_ok,'total',n_tot,'habilitado',(n_tot>0 and n_ok=n_tot));
end $$;

create or replace function public.ext_curso(p_token uuid, p_slug text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare p ext_personas; e ext_empresas; c ext_cursos;
begin
  p := ext_persona_de(p_token);
  if p.id is null then return jsonb_build_object('error','sesion'); end if;
  select * into e from ext_empresas where id=p.empresa_id;
  select * into c from ext_cursos where slug=p_slug and activo and p_slug = any(e.cursos);
  if not found then return jsonb_build_object('error','curso'); end if;
  return jsonb_build_object('slug',c.slug,'titulo',c.titulo,'area',c.area,'color',c.color,'minutos',c.minutos,
    'minimo',c.minimo,'vigencia_meses',c.vigencia_meses,'secciones',c.secciones,
    'preguntas',(select coalesce(jsonb_agg(jsonb_build_object('q',q->'q','opciones',q->'opciones')),'[]') from jsonb_array_elements(c.preguntas) q));
end $$;

create or replace function public.ext_calificar(p_token uuid, p_slug text, p_resp jsonb) returns jsonb
language plpgsql security definer set search_path=public as $$
declare p ext_personas; e ext_empresas; c ext_cursos; n int; ok int:=0; i int; det jsonb:='[]'; cal int; apr boolean; fol text; a ext_avance; q jsonb; good boolean;
begin
  p := ext_persona_de(p_token);
  if p.id is null then return jsonb_build_object('error','sesion'); end if;
  select * into e from ext_empresas where id=p.empresa_id;
  select * into c from ext_cursos where slug=p_slug and activo and p_slug = any(e.cursos);
  if not found then return jsonb_build_object('error','curso'); end if;
  n := jsonb_array_length(c.preguntas);
  for i in 0..n-1 loop
    q := c.preguntas->i;
    good := (p_resp->>i) is not null and (p_resp->>i)::int = (q->>'correcta')::int;
    if good then ok:=ok+1; end if;
    det := det || jsonb_build_array(jsonb_build_object('ok',good,'explicacion',q->'explicacion'));
  end loop;
  cal := case when n=0 then 0 else round(100.0*ok/n) end;
  apr := cal >= c.minimo;
  select * into a from ext_avance where persona_id=p.id and curso_slug=p_slug;
  if apr then
    if a.id is not null and a.aprobado and a.vence>now() then
      return jsonb_build_object('calificacion',cal,'aprobado',true,'folio',a.folio,'minimo',c.minimo,'detalle',det,'ya',true);
    end if;
    fol := 'PEM-EXT-'||to_char(now(),'YYMM')||'-'||upper(substr(md5(random()::text||clock_timestamp()::text),1,6));
    insert into ext_avance(persona_id,curso_slug,calificacion,aprobado,folio,fecha,vence)
      values(p.id,p_slug,cal,true,fol,now(),now()+make_interval(months=>c.vigencia_meses))
      on conflict (persona_id,curso_slug) do update set calificacion=cal,aprobado=true,folio=fol,fecha=now(),
        vence=now()+make_interval(months=>c.vigencia_meses), intentos=ext_avance.intentos+1;
  else
    insert into ext_avance(persona_id,curso_slug,calificacion,aprobado) values(p.id,p_slug,cal,false)
      on conflict (persona_id,curso_slug) do update set intentos=ext_avance.intentos+1,
        calificacion=case when ext_avance.aprobado then ext_avance.calificacion else cal end;
  end if;
  return jsonb_build_object('calificacion',cal,'aprobado',apr,'folio',fol,'minimo',c.minimo,'detalle',det);
end $$;

create or replace function public.ext_constancia(p_token uuid, p_slug text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare p ext_personas; r record;
begin
  p := ext_persona_de(p_token);
  if p.id is null then return jsonb_build_object('error','sesion'); end if;
  select a.*, c.titulo, c.minutos, c.area, em.nombre as empresa into r
   from ext_avance a join ext_cursos c on c.slug=a.curso_slug join ext_empresas em on em.id=p.empresa_id
   where a.persona_id=p.id and a.curso_slug=p_slug and a.aprobado;
  if not found then return jsonb_build_object('error','curso'); end if;
  return jsonb_build_object('nombre',p.nombre,'empresa',r.empresa,'curso',r.titulo,'area',r.area,'minutos',r.minutos,
    'calificacion',r.calificacion,'folio',r.folio,'fecha',r.fecha,'vence',r.vence);
end $$;

create or replace function public.ext_verificar(p_folio text) returns jsonb
language plpgsql security definer set search_path=public as $$
declare r record;
begin
  select a.fecha,a.vence,a.calificacion,c.titulo,p.nombre,e.nombre as empresa into r
   from ext_avance a join ext_cursos c on c.slug=a.curso_slug join ext_personas p on p.id=a.persona_id join ext_empresas e on e.id=p.empresa_id
   where upper(a.folio)=upper(trim(p_folio)) and a.aprobado;
  if not found then return jsonb_build_object('valida',false); end if;
  return jsonb_build_object('valida',true,'nombre',r.nombre,'empresa',r.empresa,'curso',r.titulo,'fecha',r.fecha,'vence',r.vence,'vigente',r.vence>now());
end $$;

grant execute on function public.ext_registrar(text,text,text,text), public.ext_portal(uuid), public.ext_curso(uuid,text),
  public.ext_calificar(uuid,text,jsonb), public.ext_constancia(uuid,text), public.ext_verificar(text) to anon, authenticated;

-- Cursos iniciales (4)
insert into public.ext_cursos(slug,titulo,area,color,descripcion,minutos,vigencia_meses,minimo,orden,secciones,preguntas) values($q$ssa-induccion$q$,$q$Inducción de seguridad para contratistas$q$,$q$Seguridad · SSA$q$,$q$#C2670A$q$,$q$Reglas de acceso, EPP, permisos de trabajo y reporte de incidentes en instalaciones de PEM y de sus clientes.$q$,35,12,80,1,$q$[{"titulo": "Por qué existe esta inducción", "parrafos": ["En las instalaciones de oil & gas hay equipos a presión, atmósferas inflamables, trabajos en altura y maquinaria en movimiento. Todo el que entra, aunque sea por un día, debe conocer las mismas reglas básicas.", "Las reglas de seguridad no se negocian: protegen tu vida, la de tus compañeros y la de la instalación."]}, {"titulo": "Antes de entrar al sitio", "puntos": ["Presenta tu identificación y confirma que tu empresa está autorizada para ese trabajo.", "Asiste a la plataforma de inducción o charla de seguridad del sitio, y firma tu asistencia.", "Conoce las rutas de evacuación, puntos de reunión y la ubicación de extintores y botiquines.", "No ingreses bajo efectos de alcohol, drogas o medicamentos que afecten tu atención."]}, {"titulo": "Equipo de protección personal (EPP)", "parrafos": ["El EPP básico es obligatorio en todo momento dentro del área operativa. Revísalo antes de usarlo: un equipo dañado no protege."], "puntos": ["Casco, lentes de seguridad, calzado de seguridad y ropa de trabajo adecuada.", "Guantes y protección auditiva cuando la tarea o el área lo requieran.", "Equipo adicional (arnés, respirador, ropa retardante a la flama) según el análisis de riesgos del trabajo.", "Si tu EPP está roto o no es el adecuado, detén la tarea y solicita reposición."]}, {"titulo": "Permisos de trabajo y análisis de riesgos", "parrafos": ["Los trabajos de riesgo (en caliente, en altura, espacios confinados, excavaciones, energías peligrosas) requieren un permiso de trabajo autorizado antes de comenzar.", "Antes de cada tarea, revisa con tu cuadrilla qué puede salir mal y cómo se controla. Si las condiciones cambian, el permiso deja de ser válido y hay que revisarlo."], "puntos": ["Sin permiso autorizado, no se trabaja.", "Respeta el alcance, horario y condiciones escritas en el permiso.", "Bloqueo y etiquetado: nunca retires el candado o etiqueta de otra persona."]}, {"titulo": "Autoridad para detener el trabajo", "parrafos": ["Cualquier persona, sin importar su cargo o empresa, tiene la obligación y el derecho de detener un trabajo que considere inseguro. Nadie será sancionado por detener una tarea de buena fe."]}, {"titulo": "Reporte de incidentes y emergencias", "parrafos": ["Reporta de inmediato cualquier accidente, incidente, casi-accidente, condición insegura, derrame o fuga a tu supervisor y al responsable de seguridad del sitio. Los casi-accidentes son oportunidades para evitar uno real.", "En una emergencia: mantén la calma, da aviso, sigue las instrucciones, dirígete al punto de reunión y espera el conteo de personal. No regreses por pertenencias."], "puntos": ["Primero la seguridad de las personas, después el equipo y el ambiente.", "No muevas a un lesionado salvo peligro inmediato; da aviso y pide ayuda médica."]}]$q$::jsonb,$q$[{"q": "¿Qué debes tener autorizado antes de realizar un trabajo de riesgo, como un trabajo en caliente?", "opciones": ["Un permiso de trabajo", "La aprobación verbal de un compañero", "Solo tu credencial de acceso", "Nada, si ya tienes experiencia"], "correcta": 0, "explicacion": "Los trabajos de riesgo requieren permiso de trabajo autorizado antes de comenzar."}, {"q": "Si detectas que tu casco está dañado, ¿qué haces?", "opciones": ["Lo uso con cuidado hasta terminar", "Detengo la tarea y solicito reposición", "Lo reparo con cinta", "Lo cambio por el de un compañero sin avisar"], "correcta": 1, "explicacion": "Un EPP dañado no protege: se detiene la tarea y se solicita reposición."}, {"q": "Las condiciones del trabajo cambian a mitad de la tarea. ¿Qué corresponde?", "opciones": ["Continuar, el permiso ya estaba firmado", "Detener y revisar el permiso y los riesgos", "Terminar rápido para reducir el riesgo", "Avisar al terminar"], "correcta": 1, "explicacion": "Si cambian las condiciones el permiso deja de ser válido y se debe revisar."}, {"q": "¿Quién puede detener un trabajo que considere inseguro?", "opciones": ["Solo el supervisor", "Solo el responsable de seguridad", "Cualquier persona en el sitio", "Solo personal de PEM"], "correcta": 2, "explicacion": "Todos tienen la obligación y el derecho de detener un trabajo inseguro."}, {"q": "¿Qué debes hacer con un casi-accidente (nadie se lastimó)?", "opciones": ["Nada, no pasó nada", "Reportarlo de inmediato", "Reportarlo al final de la semana si me acuerdo", "Comentarlo solo con mis amigos"], "correcta": 1, "explicacion": "Los casi-accidentes se reportan: son oportunidades para evitar un accidente real."}, {"q": "Encuentras un candado de bloqueo de otra persona en un equipo y necesitas trabajar. ¿Qué haces?", "opciones": ["Lo retiro y lo pongo de vuelta al terminar", "Lo cambio por el mío", "No lo toco y contacto a su responsable", "Trabajo sin energizar el equipo"], "correcta": 2, "explicacion": "Nunca se retira el candado o etiqueta de otra persona."}, {"q": "Suena la alarma de emergencia. ¿Cuál es la acción correcta?", "opciones": ["Terminar lo que estoy haciendo", "Ir al punto de reunión y esperar el conteo", "Buscar a mi supervisor por todo el sitio", "Regresar por mis pertenencias"], "correcta": 1, "explicacion": "Se sigue la ruta de evacuación hacia el punto de reunión y se espera el conteo."}, {"q": "¿Cuándo es obligatorio el EPP básico dentro del área operativa?", "opciones": ["Solo en trabajos de riesgo", "Solo cuando hay supervisión", "Todo el tiempo", "Solo en horario nocturno"], "correcta": 2, "explicacion": "El EPP básico es obligatorio en todo momento dentro del área operativa."}]$q$::jsonb) on conflict (slug) do update set titulo=excluded.titulo,area=excluded.area,color=excluded.color,descripcion=excluded.descripcion,minutos=excluded.minutos,orden=excluded.orden,secciones=excluded.secciones,preguntas=excluded.preguntas;
insert into public.ext_cursos(slug,titulo,area,color,descripcion,minutos,vigencia_meses,minimo,orden,secciones,preguntas) values($q$etica-antisoborno$q$,$q$Código de ética y antisoborno$q$,$q$Ética · Antisoborno$q$,$q$#CF3F2E$q$,$q$Lo que PEM espera de sus proveedores y contratistas en integridad, regalos, conflictos de interés y denuncia.$q$,25,12,80,2,$q$[{"titulo": "Nuestro compromiso", "parrafos": ["PEM hace negocios con integridad y cero tolerancia al soborno y la corrupción. Esperamos lo mismo de clientes, proveedores y contratistas que trabajan con nosotros o en nuestro nombre.", "Esto aplica en México y en cualquier lugar donde operemos, y cumple con las leyes anticorrupción aplicables y con los principios de la norma ISO 37001."]}, {"titulo": "¿Qué es soborno?", "parrafos": ["Soborno es ofrecer, prometer, dar, pedir o aceptar cualquier cosa de valor para obtener o conservar un negocio o una ventaja indebida. No importa si se hace directamente o por medio de un tercero, ni el monto."], "puntos": ["Puede ser dinero, regalos, viajes, comidas, empleos, favores o descuentos fuera de lo normal.", "También incluye pagos para agilizar trámites con funcionarios públicos.", "Intentarlo ya es una falta, aunque no se logre."]}, {"titulo": "Regalos, atenciones y hospitalidad", "parrafos": ["Los detalles de cortesía son aceptables solo si son ocasionales, de valor razonable, transparentes y sin intención de influir en una decisión.", "Nunca se ofrecen ni se aceptan regalos durante una licitación, evaluación o negociación abierta, ni en efectivo o equivalentes (tarjetas de regalo)."], "puntos": ["Si dudas, consulta antes de dar o aceptar.", "Si ya lo recibiste y te generó duda, repórtalo y devuélvelo."]}, {"titulo": "Conflictos de interés", "parrafos": ["Hay conflicto de interés cuando un interés personal o familiar puede influir, o parecer que influye, en una decisión de negocio. Por ejemplo, contratar a un familiar de un empleado de PEM que participa en la selección.", "Los conflictos no siempre son una falta, pero deben declararse a tiempo."]}, {"titulo": "Terceros, intermediarios y documentación", "parrafos": ["Todo pago debe estar respaldado por un servicio real, una factura válida y un precio razonable. No usamos intermediarios para hacer lo que no podríamos hacer directamente.", "Los registros deben ser veraces. Facturas infladas, pagos fraccionados o sin soporte son señales de alerta."]}, {"titulo": "Cómo denunciar", "parrafos": ["Si ves o sospechas una conducta indebida, repórtala. Se puede hacer de forma confidencial y, si lo prefieres, anónima. PEM no permite represalias contra quien denuncia de buena fe.", "Solicita a tu contacto en PEM el medio de denuncia vigente, o pregunta por la Función Antisoborno."]}]$q$::jsonb,$q$[{"q": "¿Qué es soborno?", "opciones": ["Solo entregar dinero en efectivo", "Ofrecer, dar, pedir o aceptar algo de valor para obtener una ventaja indebida", "Pagar una comisión legal por un servicio", "Aceptar una comida de trabajo"], "correcta": 1, "explicacion": "El soborno abarca cualquier cosa de valor ofrecida, dada, pedida o aceptada para obtener una ventaja indebida."}, {"q": "¿El soborno es una falta si el monto es muy pequeño?", "opciones": ["No, solo importan montos grandes", "Sí, el monto no cambia la naturaleza de la falta", "Solo si lo descubren", "Depende del puesto de la persona"], "correcta": 1, "explicacion": "No existe un monto mínimo aceptable cuando hay intención de influir."}, {"q": "Estás participando en una licitación de PEM. Un empleado te invita a comer. ¿Qué haces?", "opciones": ["Acepto, es solo una comida", "Declino y, si hace falta, lo reporto", "Acepto si pago yo", "Acepto si invito a mi equipo"], "correcta": 1, "explicacion": "Durante una licitación o negociación abierta no se aceptan ni ofrecen atenciones."}, {"q": "¿Cuál de estos regalos NUNCA es aceptable?", "opciones": ["Una agenda de la empresa", "Una tarjeta de regalo o efectivo", "Un pastel por fin de año de valor modesto", "Un calendario"], "correcta": 1, "explicacion": "El efectivo y equivalentes (tarjetas de regalo) nunca se ofrecen ni se aceptan."}, {"q": "Un familiar tuyo trabaja en PEM y participa en elegir a tu empresa como proveedor. ¿Qué corresponde?", "opciones": ["No decir nada", "Declarar el conflicto de interés a tiempo", "Pedirle que apruebe más rápido", "Cambiar el nombre de la empresa"], "correcta": 1, "explicacion": "Los conflictos de interés se declaran a tiempo."}, {"q": "¿Qué debe respaldar cualquier pago?", "opciones": ["Un acuerdo verbal", "Un servicio real, una factura válida y un precio razonable", "Una recomendación", "Solo la autorización de un gerente"], "correcta": 1, "explicacion": "Todo pago debe estar respaldado por un servicio real, factura válida y precio razonable."}, {"q": "Si sospechas de una conducta indebida, ¿qué debes hacer?", "opciones": ["Ignorarla para evitar problemas", "Reportarla; puede ser confidencial o anónima", "Investigarla por mi cuenta", "Comentarla en redes sociales"], "correcta": 1, "explicacion": "Se reporta por el medio de denuncia; PEM no permite represalias contra quien denuncia de buena fe."}, {"q": "Un funcionario público pide un pago extra «para agilizar» un trámite. ¿Es correcto pagarlo?", "opciones": ["Sí, es práctica común", "No, es un pago indebido", "Sí, si es poco dinero", "Sí, si me dan recibo"], "correcta": 1, "explicacion": "Los pagos para agilizar trámites con funcionarios públicos son soborno."}]$q$::jsonb) on conflict (slug) do update set titulo=excluded.titulo,area=excluded.area,color=excluded.color,descripcion=excluded.descripcion,minutos=excluded.minutos,orden=excluded.orden,secciones=excluded.secciones,preguntas=excluded.preguntas;
insert into public.ext_cursos(slug,titulo,area,color,descripcion,minutos,vigencia_meses,minimo,orden,secciones,preguntas) values($q$calidad-proveedores$q$,$q$Requisitos de calidad para proveedores$q$,$q$Calidad$q$,$q$#087F5B$q$,$q$Etiquetado, hojas de datos de seguridad, trazabilidad de lotes y manejo de no conformidades.$q$,40,12,80,3,$q$[{"titulo": "Calidad es cumplir lo acordado", "parrafos": ["Calidad significa entregar exactamente lo que se pidió, en el tiempo acordado y con la documentación completa. Un producto bueno que llega sin etiquetas, sin certificados o sin trazabilidad puede ser rechazado.", "PEM trabaja con un sistema de gestión de calidad basado en ISO 9001 y espera que sus proveedores respeten los requisitos de cada pedido."]}, {"titulo": "Lee y confirma los requisitos del pedido", "parrafos": ["Antes de producir o enviar, revisa la orden de compra, la especificación y los documentos que la acompañan. Si algo no es claro o no es posible cumplirlo, avisa por escrito antes de entregar, no después."], "puntos": ["Confirma cantidades, materiales, normas aplicables y fechas.", "Cualquier cambio (material, proceso, subproveedor) debe ser aprobado por PEM antes de hacerlo.", "Guarda las confirmaciones por escrito."]}, {"titulo": "Etiquetado e identificación", "parrafos": ["Cada empaque, lote o pieza debe llegar identificado de forma clara y duradera, para que cualquiera en almacén o en campo sepa qué es, de quién es y qué precauciones requiere."], "puntos": ["Nombre del producto y código o referencia del pedido.", "Número de lote o de serie y fecha de fabricación o de caducidad, cuando aplique.", "Nombre del fabricante o proveedor.", "Pictogramas e indicaciones de riesgo para productos químicos."]}, {"titulo": "Hoja de datos de seguridad (HDS)", "parrafos": ["Todo producto químico (pinturas, solventes, recubrimientos, lubricantes) debe entregarse con su hoja de datos de seguridad vigente y en español. La HDS indica riesgos, manejo seguro, almacenamiento y qué hacer en caso de derrame o contacto.", "Sin HDS, el material no debería ingresar a la instalación."]}, {"titulo": "Trazabilidad de lotes", "parrafos": ["La trazabilidad permite saber de qué lote salió cada pieza o producto y rastrearlo hacia atrás o hacia adelante si aparece un problema. Entrega junto con el material los certificados de calidad o análisis que correspondan al lote enviado, no a uno anterior.", "Si se mezclan lotes o se pierde la identificación, el material queda en cuarentena hasta aclararse."]}, {"titulo": "No conformidades y acciones correctivas", "parrafos": ["Si PEM detecta un incumplimiento, se registra como no conformidad. Se espera que el proveedor responda a tiempo: contener el problema, investigar la causa raíz y aplicar acciones para que no se repita.", "Avisar de un problema a tiempo siempre es mejor que ocultarlo."], "puntos": ["Contención: separar y proteger el material afectado.", "Causa raíz: entender por qué ocurrió, no solo corregir el síntoma.", "Acción correctiva: cambio verificable que evita que se repita."]}]$q$::jsonb,$q$[{"q": "Antes de entregar, descubres que no puedes cumplir un requisito del pedido. ¿Qué haces?", "opciones": ["Entrego igual y espero que no lo noten", "Aviso por escrito a PEM antes de entregar", "Cambio el material sin avisar", "Entrego después de la fecha"], "correcta": 1, "explicacion": "Si algo no se puede cumplir, se avisa por escrito antes de entregar."}, {"q": "¿Cuándo puedes cambiar el material o el proceso definido en el pedido?", "opciones": ["Cuando me convenga", "Solo con aprobación previa de PEM", "Si el costo baja", "Si el cliente final no se entera"], "correcta": 1, "explicacion": "Cualquier cambio debe ser aprobado por PEM antes de hacerlo."}, {"q": "¿Cuál de estos datos NO es parte básica del etiquetado?", "opciones": ["Número de lote o serie", "Nombre del producto o referencia", "Nombre del chofer que entrega", "Nombre del fabricante o proveedor"], "correcta": 2, "explicacion": "El etiquetado identifica el producto, su lote y su fabricante; no al transportista."}, {"q": "Llega un lote de pintura sin hoja de datos de seguridad. ¿Qué corresponde?", "opciones": ["Recibirlo y pedir la HDS después", "El material no debería ingresar a la instalación sin HDS", "Aceptarlo si el precio es bueno", "Pegarle una HDS genérica"], "correcta": 1, "explicacion": "Sin HDS vigente, el material no debería ingresar."}, {"q": "La HDS de un producto químico debe entregarse...", "opciones": ["Solo si PEM la pide", "Vigente y en español", "Solo en inglés", "Una sola vez, para siempre"], "correcta": 1, "explicacion": "La HDS debe ser vigente y estar en español."}, {"q": "¿Para qué sirve la trazabilidad de lotes?", "opciones": ["Para pagar más rápido", "Para rastrear el origen de cada pieza si aparece un problema", "Para reducir el tamaño del empaque", "Para cambiar de proveedor"], "correcta": 1, "explicacion": "Permite saber de qué lote salió cada pieza y rastrearla si aparece un problema."}, {"q": "¿Qué certificados deben acompañar al material?", "opciones": ["Los del lote anterior que sí aprobó", "Los que corresponden al lote enviado", "Cualquiera de la misma línea", "Ninguno, se envían al mes siguiente"], "correcta": 1, "explicacion": "Los certificados deben corresponder al lote realmente enviado."}, {"q": "Ante una no conformidad, ¿qué se espera del proveedor?", "opciones": ["Que ignore el reporte", "Contener, investigar la causa raíz y aplicar acciones correctivas", "Que reembolse sin explicar", "Que cambie de nombre de empresa"], "correcta": 1, "explicacion": "Contención, causa raíz y acción correctiva verificable."}]$q$::jsonb) on conflict (slug) do update set titulo=excluded.titulo,area=excluded.area,color=excluded.color,descripcion=excluded.descripcion,minutos=excluded.minutos,orden=excluded.orden,secciones=excluded.secciones,preguntas=excluded.preguntas;
insert into public.ext_cursos(slug,titulo,area,color,descripcion,minutos,vigencia_meses,minimo,orden,secciones,preguntas) values($q$ambiental-sitio$q$,$q$Cuidado del medio ambiente en sitio$q$,$q$Ambiental$q$,$q$#2F6FD0$q$,$q$Manejo de residuos, prevención y respuesta ante derrames y cuidado de suelo y agua en instalaciones.$q$,30,12,80,4,$q$[{"titulo": "Nuestro compromiso ambiental", "parrafos": ["PEM opera bajo un sistema de gestión ambiental basado en ISO 14001. Quien trabaja en nuestras instalaciones, sea de PEM o no, ayuda a prevenir la contaminación y cumple la legislación ambiental aplicable."]}, {"titulo": "Residuos: separa y deposita donde corresponde", "parrafos": ["Cada residuo tiene un destino. Mezclar residuos peligrosos con residuos comunes los convierte a todos en peligrosos y multiplica el costo y el riesgo."], "puntos": ["Usa los contenedores identificados por color y etiqueta.", "Trapos, estopas, filtros, envases y suelo impregnados con aceite o solventes son residuos peligrosos.", "Nunca tires residuos al suelo, drenajes, arroyos ni los quemes.", "Mantén tu área limpia y ordenada al terminar."]}, {"titulo": "Almacenamiento y manejo de sustancias", "parrafos": ["Las sustancias químicas se guardan cerradas, identificadas, sobre charolas o áreas con contención y lejos de drenajes. Los trasvases se hacen con cuidado, con embudos y charolas, y nunca en áreas sin contención."]}, {"titulo": "Prevención de derrames", "parrafos": ["La mejor respuesta a un derrame es evitarlo. Revisa mangueras, conexiones y tanques antes de usarlos y no los dejes sin vigilancia durante una operación."], "puntos": ["Ten a la mano un kit antiderrames en tu área de trabajo.", "Coloca charolas bajo equipos y envases que puedan gotear.", "Reporta cualquier fuga, por pequeña que sea."]}, {"titulo": "Qué hacer si ocurre un derrame", "parrafos": ["Actúa con calma y en este orden: protege tu seguridad, detén la fuente si es seguro hacerlo, avisa de inmediato, contén el derrame con material absorbente o diques y no lo laves con agua hacia el drenaje.", "El material usado para la limpieza también se maneja como residuo peligroso."], "puntos": ["Primero tu seguridad: consulta la HDS del producto.", "Avisa a tu supervisor y al responsable ambiental o de seguridad del sitio.", "No dejes el derrame «para después»: en suelo, el daño crece cada hora."]}, {"titulo": "Cuidado de agua, suelo y fauna", "parrafos": ["Respeta las áreas delimitadas, los caminos autorizados y los límites de velocidad. No alimentes ni molestes a la fauna, no tales ni dañes vegetación y no uses agua más allá de lo necesario."]}]$q$::jsonb,$q$[{"q": "Una estopa con aceite usado, ¿en qué contenedor va?", "opciones": ["Basura común", "Contenedor de residuos peligrosos", "Drenaje", "Se quema"], "correcta": 1, "explicacion": "Los materiales impregnados con aceite o solventes son residuos peligrosos."}, {"q": "¿Por qué no se mezclan residuos peligrosos con residuos comunes?", "opciones": ["Por estética", "Porque todo se vuelve peligroso y aumenta el riesgo y el costo", "Porque pesa más", "No importa mezclarlos"], "correcta": 1, "explicacion": "Mezclarlos convierte todo en residuo peligroso."}, {"q": "¿Qué debe haber bajo un equipo que pueda gotear?", "opciones": ["Nada", "Una charola o contención", "Tierra", "Un trapo cualquiera"], "correcta": 1, "explicacion": "Las charolas o contenciones evitan que una gota llegue al suelo."}, {"q": "Ocurre un derrame pequeño de aceite. ¿Cuál es lo primero?", "opciones": ["Lavarlo con agua hacia el drenaje", "Proteger mi seguridad y, si es seguro, detener la fuente", "Taparlo con tierra", "Esperar al final del turno"], "correcta": 1, "explicacion": "Primero la seguridad, luego detener la fuente y avisar."}, {"q": "¿A quién se avisa de un derrame?", "opciones": ["A nadie si es pequeño", "A mi supervisor y al responsable ambiental o de seguridad del sitio", "Solo a mis compañeros", "Solo al cliente por correo"], "correcta": 1, "explicacion": "Todo derrame se reporta de inmediato."}, {"q": "El material absorbente usado para limpiar un derrame de aceite es...", "opciones": ["Basura común", "Residuo peligroso", "Material reutilizable", "Composta"], "correcta": 1, "explicacion": "El material de limpieza también se maneja como residuo peligroso."}, {"q": "¿Dónde se pueden quemar residuos en el sitio?", "opciones": ["En cualquier área abierta", "En ningún lugar; está prohibido", "Cerca del campamento", "Solo de noche"], "correcta": 1, "explicacion": "Nunca se queman residuos."}, {"q": "¿Qué haces con la fauna silvestre que encuentras en el sitio?", "opciones": ["La alimento", "La respeto y no la molesto", "Intento atraparla", "La espanto con ruido"], "correcta": 1, "explicacion": "No se alimenta ni se molesta a la fauna."}]$q$::jsonb) on conflict (slug) do update set titulo=excluded.titulo,area=excluded.area,color=excluded.color,descripcion=excluded.descripcion,minutos=excluded.minutos,orden=excluded.orden,secciones=excluded.secciones,preguntas=excluded.preguntas;
