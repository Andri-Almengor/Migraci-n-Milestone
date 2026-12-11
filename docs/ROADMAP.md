# Hoja de ruta

| Fase | Alcance | Criterio de salida |
|---|---|---|
| 01 | CLI, inventario local, evidencia de instaladores, planificación bloqueada | Pruebas unitarias y prueba de inventario Windows |
| 02 | Inventario XProtect/SQL real, topología, configuración y compatibilidad | Comparación con Management Client y SQL en laboratorio |
| 03 | Respaldos SQL y configuración oficial, hashes, restauración de prueba | Restauración íntegra verificada y paquete portable seguro |
| 04 | Preparación B, adaptadores de instaladores, instalación versión original | Migración misma versión validada sin tocar origen |
| 05 | Motor persistente, intervenciones manuales, reanudación y rollback | Simular errores y reinicio |
| 06 | Actualización por rutas compatibles, dispositivos y otros grabadores | Matriz de pruebas por versión/build |
| 07 | Intercambio A/B y conservación del histórico | Grabación en vivo e histórico verificados antes de retiro |
| 08 | UI de escritorio, empaquetado, documentación de operador | Ensayo integral y aprobación técnica |

## Primer escenario de laboratorio
XProtect 2024 R2 a destino con la misma compilación y parches, luego actualización a una versión objetivo verificada. Comprobar edición, SQL, Windows, espacio, identidad, licencias y ruta de actualización antes de elegir instaladores. No afirmar soporte universal por el solo hecho de cargar archivos.

No implementar restauración con sobrescritura, eliminación de componentes o movimiento de medios sin gates y procedimientos oficiales.

## Avance fase 02
Implementados adaptadores SQL de metadatos y XProtect REST GET, integrados a perfiles. Pendientes: verificar endpoints y visibilidad con 2024 R2, automatizar detección de instancia vinculada, edición/build exactos, inventario completo de plugins, certificados, almacenamiento y retención, y matriz de compatibilidad. No habilitar ejecución.

## Avance fase 03
Implementados respaldo SQL full COPY_ONLY con checksum, encabezado, VERIFYONLY, pausa manual .cnf y paquete SHA-256. Pendientes: pruebas SQL reales, restauración aislada y DBCC CHECKDB, coherencia y dependencias entre bases, TDE/HA, exportación automatizada oficial si está soportada, controles de espacio y custodia/cifrado. No aprobar restauración en producción.

## Avance fase 04
Implementadas comparación de productos y configuración observada, preparación bloqueada de destino, y restauración SQL de ensayo en laboratorio dedicado. Pendientes: ejecutar pruebas Windows/SQL, validar instalación original 2024 R2 con build/edición reales, adaptadores de instalación por versión, restauración nativa XProtect, prueba funcional y corte. No habilitar producción.

## Avance fase 05
Implementado coordinador persistente de preparación y simulación, dependencias, historial por revisión, bloqueo de archivo, atestaciones manuales y recuperación explícita. Pendientes: pruebas Windows/CI, despacho de adaptadores certificados, reconciliación de acciones reales, rollback específico, coordinación entre hosts y autorización de producción. Las etapas de producción siguen bloqueadas.

## Avance fase 06
Implementado catálogo inicial Professional+ y motor de rutas explícitas, requisitos Windows/SQL/.NET, evaluación de instaladores y alertas de arquitectura. Catálogo sin transiciones confirmadas; otras ediciones desconocidas. Pendientes: fuentes por edición/build, confirmación de saltos, inventario automático en todos los hosts, adaptadores de instalación certificados y prueba integral de actualización. Producción sigue bloqueada.

## Avance fase 07
Implementada evaluación de intercambio A/B, validación estructural de topología, comparación antes/después por GUID y hoja de trabajo por cámara. Pendientes: validar API real, instalaciones y registro, traslado efectivo, control de video nuevo/histórico, Evidence Lock, estrategia de medios y retiro seguro. La fase no permite ejecutar movimientos ni retiro.

## Avance fase 08
Implementada interfaz WPF en español, selección de archivos, tareas en runspace, lanzamiento controlado de consolas, consulta de progreso y empaquetado ZIP por lista explícita. Añadida validación de carga XAML y construcción de ZIP en CI. Pendientes pruebas de interacción visual, empaquetado confirmado, firma y compatibilidad en Windows Server real.

## Fase 09 — integración y certificación (pendiente)
Completar adaptadores reales de instalación/migración/actualización y movimiento según edición/build; integrar operaciones externas con el coordinador y reconciliación real, asegurar credenciales y dependencias, verificar API, SQL y recuperación en laboratorio, resolver fallos de CI, validar instalación y uso en Windows Server, y probar escenario completo 2024 R2 antes de autorizar producción. No equiparar la finalización de las ocho primeras implementaciones con una migración automatizada lista para clientes.

### Fase 09A — avance
Correlación de evidencias del paquete, destino, instaladores y ensayo SQL; generación de expediente y plan vinculado. Adaptador de laboratorio para solicitar Arguments.xml al EXE oficial firmado, con registro previo y resultado. Pendiente 09B: ejecutar y validar descubrimiento con instaladores reales, certificar configuración específica y ensayar instalación/restauración. No se ha certificado producción.

### Fase 09B — avance
Implementados comparación de XML generado y revisado sin exportar valores, ensayo de instalación nueva con EXE firmado y hashes, registro previo, consumo del descubrimiento y observación posterior al reinicio. Pendientes: validar binarios y formatos de 2024 R2, equivalencia de componentes, credenciales y cuentas de servicio, aislamiento de laboratorio, comprobación funcional y adaptación por versión. No se ha ejecutado una instalación real ni certificado producción.

### Fase 09C — avance
Adaptador de restauración de Surveillance sobre instalación nueva desechable, con validación de versión registrada, SQL local, servicios detenidos, respaldo previo y CHECKDB. Comparación de topología por GUID después del ensayo. Pendientes: ejecutar pruebas con SQL/XProtect reales, comprobar edición/build, contraseña, registro de servicios, permisos, reglas y alarmas, cutover A/B, pruebas funcionales y nuevo respaldo antes del upgrade. No se ha certificado producción.

### Fase 09D — avance
Adaptador de primer salto documentado con backup obligatorio, lanzamiento interactivo oficial condicionado a catálogo, registro y observación posterior. Evaluación de lotes de hardware y diferencias antes/después. Corregida duplicación del CLI de 09C detectada en CI. Pendientes: rutas reales, pruebas Windows/SQL/XProtect, múltiples saltos, registro automático, movimiento por API/SDK y reproducción/histórico. Producción bloqueada.

### Fase 09E — avance
Coordinador separado para ensayo de gestión en la misma versión, despacha cinco adaptadores reales bajo aprobación, enlaza evidencias y conserva diarios por etapa, permite consultar/reabrir y abandonar con evidencia sin reintentar. Pestaña Laboratorio con consulta de progreso y entrada al asistente. Pendientes: pruebas reales, recuperación/rollback efectivo, reconciliación de reinicios con continuación, integración de upgrade y traslado, operaciones productivas A/B, y certificación. No hay autorización de producción.

### Fase 09F — distribución preliminar
Código de distribución ZIP y EXE (Inno Setup 6), manifiesto de integridad, CI Windows para carga de entradas, instalación/desinstalación y conservación de workspace, checklist de validación. Ajustes de rutas y validaciones. Pendientes: resultado completo de CI, instalación visual y ensayos SQL/XProtect reales. Sin firma digital ni certificación de producción. Las fases iniciales tienen implementación, pero quedan adaptadores y operaciones reales A/B, actualización documentada, traslado de histórico y rollback por completar.

## Fase 10A — estabilización inicial
Separación de CI en unit, smoke y distribution; diagnósticos por fase, regresiones de inventario vacío, evidencias y rutas de actualización; persistencia reforzada. Pendiente confirmar resultados de Windows y resolver fallos observados. No se han ejecutado pruebas funcionales reales de Milestone.

### Fase 10A.2
CI 29/30: sintaxis y arranque aprobados, unitarias 01–04 aprobadas, timeout en fase 05. Corregida colisión de variable de acción del coordinador y añadidas regresiones, pendiente CI del nuevo commit. Distribución sigue condicionada a todas las pruebas.

### 10C.1 — interfaz 0.9.2
Inventario HTTPS con token en memoria, seguimiento gráfico de preparación/simulación con acciones explícitas, validación local de rutas y comprobaciones de interacción WPF sintética. Aprobado CI completo de 0.9.1; arranque de 0.9.0 confirmado por el operador tras configurar la política permitida. 0.9.2 pendiente de CI y ensayo interactivo. No se integra todavía el coordinador real ni se habilita producción.

### 10C.2
CI 35/36: unitarias y carga inicial aprobadas; interacción WPF falla al mostrar validación de carpeta vacía. Se añade validación inmediata y resultado de error estructurado, conservando prueba original y ampliándola a carpeta inexistente. Evaluaciones gráficas de compatibilidad e intercambio por selección de grabadores, sin operaciones reales. Pendiente confirmar CI; 0.9.1 sigue siendo distribución aprobada.

### 10C.3
Corrección de tratamiento de colección de resultados y HadErrors; diagnósticos sintéticos. Laboratorio gráfico: creación, estado, preparación/validación, revisión y abandono con guardas; descubrimiento/instalación/restauración en consola. CI del nuevo commit pendiente. No certificar operaciones reales.

### 10C.4 — 0.9.3
CI 39 aprobó unitarias, interacción WPF y distribución 0.9.2. Añadidos formularios para descubrimiento e instalación de laboratorio y preflight SQL no mutante, guardas sintéticas de etapa, evidencia vinculada a A/B y espacio agregado por unidad. Restauración real sigue en consola; no se habilita producción. 0.9.3 pendiente de CI y ensayo real.

### 10C.5 — 0.9.4
Formulario de respaldo, enumeración SQL local, selección manual, revisión de CNF/perfil y hash, progreso por bases, verificación y enlace automático al paquete. Nuevos controles sintéticos. Restauración efectiva sigue en consola hasta ensayo real. CI 41 de 0.9.3 aprobó unitarias, WPF, compilación e instalación; comprobar publicación. 0.9.4 requiere CI propio.

### 10C.6 — seguridad de restauración
CI 43 de 0.9.4 aprobado. Se añade preflight obligatorio ligado a identidad de base, archivos e instalación; atestación separada con hash en CLI y coordinador. Comparación de estados desconocidos ya no se trata como coincidencia. Nuevas pruebas sintéticas y checklist 2024 R2. Pendiente CI de esta revisión y laboratorio real.

### 10C.6 — interfaz de restauración 0.9.5
El formulario gráfico de restore reutiliza los nuevos controles de preflight y atestación, solo LAB. Pruebas de bloqueo de acciones fuera de etapa; pendiente CI y ensayo real. 0.9.4 es la distribución aprobada anterior.

### 10D.1 — kit funcional 0.9.6
CI 47 de 0.9.5 aprobado, distribución publicada. Nuevo expediente funcional derivado de coordinador revisado, hashes y topología real observada; checklist por grabador/cámara y revisión de evidencias. Export/Assess por PowerShell, sin operaciones externas ni autorización de producción. Pruebas sintéticas añadidas; el ensayo XProtect real aún requiere VM, instalador y licencia autorizados.

### 10D.2 — 0.9.7
CI 49 de 0.9.6 aprobado y artefacto publicado. Registro funcional gráfico, adjuntos SHA-256, resultados pendientes/fallidos/aprobados por operador, guardado y reapertura con validación. Nuevas pruebas sintéticas. Pendiente CI de esta revisión y entorno XProtect real; no habilita cambios A/B.

### 10E.1 — 0.9.8
CI 64 de 0.9.7 aprobado y artefacto disponible. Diario de observación de intercambio por lotes: piloto de un hardware, comparación acumulativa, intención previa, evidencia por cámara, bloqueo por diferencias/pendientes/fallos y revalidación de hashes. Solo PowerShell, no ejecuta Move Hardware. Pendiente CI de 0.9.8, interfaz y ensayo real. No habilita producción ni retiro de B.

### 10E.2 — 0.9.9
CI de 0.9.8 (run 48340853231) aprobado. Pestaña gráfica de diario por lotes: Plan, Status, Begin, Template y Record mediante el mismo motor, confirmaciones explícitas, progreso, GUID del lote y bloqueo visual tras cambios de carpeta/hash o errores. Pruebas WPF negativas añadidas. Revisión JSON aún manual; CI propio y ensayo real pendientes. No ejecuta Move Hardware ni habilita producción/retiro.

### 10E.3 — 0.9.10
Editor gráfico de revisión del lote abierto, adjuntos SHA-256 y guardado/reapertura de borradores ligados a la intención vigente. Registro definitivo separado; cambiar carpeta/hash/evidencias invalida el editor. Pruebas sintéticas positivas, borrador obsoleto y bloqueo de aprobación sin evidencia. CI y ensayo real pendientes; no se ejecuta Move Hardware ni retiro.

### 10E.4.1 — 0.9.11
Integración oficial MIP VMS REST de solo lectura: ProbeApi comprueba topología viva, identidad de Gateway/sitio y anuncio MoveHardware del lote pendiente. Informe con hashes y referencia de parámetro documentado; no POST, no TaskCleanup, no aprobación. Pruebas sintéticas de contrato. Pendientes: verificar respuestas reales 2024 R2, compatibilidad/edición/build y almacenamiento, implementar y certificar adaptador de ejecución con diario de intención y recuperación. CI propio pendiente.

### 10E.4.2 — 0.9.12 (partial execution integration)
Candidate POST descriptor, durable synthetic intent/receipt, no replay after uncertainty, strict numeric task ID and task/site validation, live GET InspectApiTask in an open single-hardware batch. The operator-supplied receipt is not proof of hardware association. No real POST transport or cleanup, no certification. Exact version schema, storage/device pack/connectivity preflight, live execution gate and recovery still outstanding. CI pending.

### 10E.5 — 0.9.13 (reconciliación de observaciones)
Modo Reconcile y panel WPF para recuperar posición del lote según perfil Destination reciente, detectar origen/destino/parcial/movimiento sin intención/topología inesperada, conservar captura e informe ligados a hashes del diario. No altera intención ni resultados ni reintenta o revierte. Pruebas sintéticas de lote parcial y persistencia; CI pendiente. Integración de recuperación del POST real pendiente de certificación de 10E.4.2.

### 10F.1 — 0.9.14
Expediente de muestreo histórico tras revisar todos los lotes: HistoryTemplate y HistoryAssess, topología, comprobaciones por cámara incluso deshabilitada, Evidence Lock, retención y recuperación remota. Perfil/resultados e informe ligados al último resultado. No autoriza retiro ni certifica cobertura total. CI y ensayo real pendientes; editor gráfico y comprobación previa al corte quedan para 10F.2.

### 10F.2 — 0.9.15
Editor WPF compartido para histórico previo/posterior, borradores, referencia previa no sobrescribible registrada antes del primer intento, revalidación de evidencia y comparación por GUID/comprobación. Los diarios anteriores sin referencia siguen compatibles, pero se informa ausencia. No comprueba igualdad de intervalos ni contenido. CI y ensayo real pendientes.

### 11A — 0.9.16
Auditoría integral de evidencias existentes mediante Start-IntegrationReview.ps1: revalida coordinador de gestión y resultados funcionales, correlaciona sitio/host/GUID/estados con baseline de traslado, distingue nuevo grabador, reevalúa histórico si lotes completos y conserva expediente. No es ejecución integral real. CI sintético pendiente; prueba de extremo a extremo del coordinador real, GUI de auditoría y laboratorio aún pendientes.

### 11B — 0.9.17
Panel central en Inicio: accesos a módulos, selección de expedientes, consulta independiente de diarios y auditoría integral mediante worker, tabla de etapas y bloqueos con ruta y SHA-256. Cambios de campos invalidan resultados visibles. CI y ensayo real pendientes; no certifica producción.

### 11C — 0.9.18
CI independiente de integración sintética, ejecuta el punto de entrada de auditoría y worker con manifiesto, coordinador, resultados funcionales, referencia previa, lote y revisión posterior. Casos negativos: intención sin resultado, sitio diferente, topología obsoleta, hash incorrecto, evidencia y paquete alterados. Distribución depende de integration además de unit y smoke. Los fixtures no ejecutan adaptadores, no contienen backups válidos ni certifican laboratorio. CI propio pendiente.

### 11D.1 — 0.9.19
Adaptador experimental de POST MoveHardware para primer hardware de ensayo aislado: contrato de cadena corregido, checklist de preflight ligado a diario y coordinador, Gateway local HTTPS, histórico previo revalidado, topología viva y anuncio de tarea, intención exclusiva y recibo persistido, consulta GET y bloqueo de cierre hasta Success observado. Sin reintento, cleanup, retiro ni producción. No prueba compatibilidad real 2024 R2, aislamiento físico ni almacenamiento asignado; exige revisión humana. CI y laboratorio pendientes. Adaptadores de corte A/B, upgrade y rollback siguen pendientes.

### 11D.2 — 0.9.20
Panel piloto API en Traslado por lotes, editor común de ocho checks, archivo/hash separados, token seguro en memoria, confirmaciones explícitas, worker restringido a SubmitApiPilot/ObserveApiPilot, estado y task ID persistido, porcentaje consultado manualmente. Acciones deshabilitadas al cambiar diario o tras reconciliar; revalidación en motor. Sin ejecución real en CI. Compatibilidad y ensayo Milestone pendientes.

### 11D.3A — 0.9.21
Diario CLI de corte A/B manual con plan ligado a manifiesto, estados de servicios observados por nombre exacto, comparación de sitio/GUID antes de traslado, detección de doble gestión, evidencia y recuperación sin reintento. No ejecuta corte, reconfiguración, instalación ni rollback real. CI y prueba integral del diario pendientes; integración WPF y adaptadores certificados siguientes.

### 11D.3B — 0.9.22
Pestaña Corte A/B, navegación Inicio, selección de perfiles/paquete/hash, estados de servicios, reconciliación, editor de ocho comprobaciones con adjuntos y borradores, registro final. Revalida snapshots de intención y resultado. CI integral incorpora recorrido sintético de worker, rechazo de repetición y alteración de captura. Sin mutación de servicios, SQL, registro o rollback; laboratorio real y certificación pendientes.

### 11D.4A — 0.9.23
Revisión de actualización por componente y GUID, perfil Destination, build declarado frente a registro, identidad del instalador, catálogo y snapshot ligados por SHA-256, vista WPF. Distingue misma versión de upgrade; no agrega rutas no certificadas. Corrección propuesta para fallo de CI 0.9.22 en Begin de corte: parámetro GUID opcional explícito y omitido al iniciar; diagnóstico sintético ampliado. CI pendiente; ejecución de upgrade sigue bloqueada por catálogo sin aristas.

### 11D.4B — 0.9.24
Revisión posterior CLI/WPF ligada al informe previo por hash y perfil conservado, compara build registrado, sitio, GUID, estados, asignaciones y campos observados de almacenamiento. Plantilla funcional y evaluación por operador, sin reintento/downgrade/rollback automático. CI pendiente; ruta de actualización y laboratorio real siguen sin certificar.

### 11E.1 — 0.9.25
Kit CLI de aceptación real con plan hash, escenarios misma versión (17 checks) y con actualización (20), evidencias del operador, mediciones solicitadas de RTO/RPO, revisión independiente y expediente de fallos/pendientes. Incluido en distribución y pruebas sintéticas. No valida automáticamente contenido, medidas ni diarios integrados. 11E.2 ensayo real pendiente de infraestructura, licencia y operador; CI propio pendiente.

### 12A.1 — 0.9.26
Guía asistida A/B, registro de intenciones y resultados con hashes, bloqueo de saltos/repeticiones/fallos, navegación a módulos, copia local de paquete sin sobrescribir, diagnóstico RemoteSigned. No habilita adaptadores productivos. Pruebas sintéticas añadidas; CI y laboratorio real pendientes.

Revisión 12A.1: comprobación de recepción con hash independiente sin duplicar archivos grandes, resultado explícito obligatorio, pruebas de copia y alteración de paquetes.

### 12A.2 — 0.9.27
Reordenamiento WPF por pestañas numeradas, ayuda visible por campo, pasos internos y ejemplos, navegación por control estable en lugar de índices, separación de simulación/laboratorio. Confirmaciones de guía en su sección. Prueba sintética de orden y navegación. Próxima etapa: scripts auxiliares documentados y ZIP portable, sin contraseñas fijas ni cambios indiscriminados de políticas/permisos.
